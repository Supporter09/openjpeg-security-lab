/*
 * OpenJPEG Directed Fuzzing Harness (AFL++ Persistent Mode + Standalone Replay)
 * Target: libopenjp2 (v2.3.0 / v2.3.1 / v2.5.x)
 *
 * Directed Coverage Strategy:
 *   Instead of fuzzing the opj_decompress CLI with default full-image decode
 *   (~28 exec/s, blind to sub-region / tile / multi-resolution APIs), this
 *   harness feeds mutated bytes directly into libopenjp2 via an in-memory
 *   opj_stream_t and uses the trailing control bytes of each input to steer:
 *     - Mode 0: Full codestream/JP2 decode (j2k.c, jp2.c, t1.c, t2.c, pi.c, dwt.c, mct.c)
 *     - Mode 1: Sub-region ROI decode via opj_set_decode_area()
 *               -> Directly exercises CVE-2020-6851 & CVE-2020-8112 paths
 *                  (opj_j2k_update_image_dimensions / opj_t1_clbl_decode_processor)
 *     - Mode 2: Single-tile decode via opj_get_decoded_tile()
 *               -> Directly exercises tile-boundary & opj_tcd_decode_tile paths
 *     - Parameter steering: cp_reduce (resolution levels) & cp_layer (quality layers)
 *               -> Exercises packet iterator (pi.c) & multi-resolution DWT paths
 *
 * Existing .jp2 / .j2k seed files work out-of-the-box because magic-byte
 * detection inspects offset 0, while control knobs are read from the tail.
 */

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "openjpeg.h"

#ifdef __AFL_FUZZ_TESTCASE_LEN
__AFL_FUZZ_INIT();
#endif

/* ---- In-memory OpenJPEG stream ---- */

typedef struct {
    const uint8_t *data;
    size_t size;
    size_t offset;
} mem_stream_t;

static OPJ_SIZE_T mem_read(void *p_buffer, OPJ_SIZE_T p_nb_bytes, void *p_user_data) {
    mem_stream_t *s = (mem_stream_t *)p_user_data;
    if (!s || s->offset >= s->size) {
        return (OPJ_SIZE_T)-1;
    }
    size_t avail = s->size - s->offset;
    size_t to_read = (p_nb_bytes < avail) ? (size_t)p_nb_bytes : avail;
    if (to_read == 0) {
        return (OPJ_SIZE_T)-1;
    }
    memcpy(p_buffer, s->data + s->offset, to_read);
    s->offset += to_read;
    return (OPJ_SIZE_T)to_read;
}

static OPJ_OFF_T mem_skip(OPJ_OFF_T p_nb_bytes, void *p_user_data) {
    mem_stream_t *s = (mem_stream_t *)p_user_data;
    if (!s || p_nb_bytes < 0) {
        return -1;
    }
    size_t skip = (size_t)p_nb_bytes;
    if (s->offset >= s->size) {
        return -1;
    }
    size_t avail = s->size - s->offset;
    if (skip > avail) {
        skip = avail;
    }
    s->offset += skip;
    return (OPJ_OFF_T)skip;
}

static OPJ_BOOL mem_seek(OPJ_OFF_T p_nb_bytes, void *p_user_data) {
    mem_stream_t *s = (mem_stream_t *)p_user_data;
    if (!s || p_nb_bytes < 0 || (size_t)p_nb_bytes > s->size) {
        return OPJ_FALSE;
    }
    s->offset = (size_t)p_nb_bytes;
    return OPJ_TRUE;
}

/* Silent callbacks to keep fuzzing throughput high */
static void silent_callback(const char *msg, void *client_data) {
    (void)msg;
    (void)client_data;
}

/* Detect JP2 vs raw J2K codestream from magic bytes */
static OPJ_CODEC_FORMAT detect_format(const uint8_t *data, size_t size, uint8_t fallback_bit) {
    if (size >= 2 && data[0] == 0xFF && data[1] == 0x4F) {
        return OPJ_CODEC_J2K;
    }
    if (size >= 12 &&
        data[0] == 0x00 && data[1] == 0x00 && data[2] == 0x00 && data[3] == 0x0C &&
        data[4] == 0x6A && data[5] == 0x50 && data[6] == 0x20 && data[7] == 0x20) {
        return OPJ_CODEC_JP2;
    }
    return (fallback_bit & 1) ? OPJ_CODEC_J2K : OPJ_CODEC_JP2;
}

/* Map selector byte to coordinate, allowing full canvas range + edge/overflow probes */
static OPJ_INT32 map_coord(OPJ_UINT32 base, OPJ_UINT32 span, uint8_t selector) {
    if (span == 0) {
        return (OPJ_INT32)base;
    }
    /* Probe boundary & beyond-canvas coordinates (selector >= 232) */
    if (selector >= 248) {
        uint64_t val = (uint64_t)base + (uint64_t)span + (uint64_t)(selector - 247) * 64ULL;
        return (val > 0x7FFFFFFFULL) ? 0x7FFFFFFF : (OPJ_INT32)val;
    }
    if (selector >= 240) {
        uint64_t val = (uint64_t)base + (uint64_t)span + (uint64_t)(selector - 239);
        return (val > 0x7FFFFFFFULL) ? 0x7FFFFFFF : (OPJ_INT32)val;
    }
    if (selector >= 232) {
        return (OPJ_INT32)base;
    }
    uint64_t offset = ((uint64_t)span * (uint64_t)selector) / 232ULL;
    uint64_t val = (uint64_t)base + offset;
    if (val > 0x7FFFFFFFULL) {
        val = 0x7FFFFFFFULL;
    }
    return (OPJ_INT32)val;
}

static void fuzz_one_input(const uint8_t *data, size_t size) {
    if (!data || size < 16) {
        return;
    }

    /*
     * Extract directed fuzzing knobs from the last 8 bytes of the input.
     * JPEG 2000 decoders ignore trailing bytes after EOC (0xFFD9), so valid
     * seeds still parse cleanly while AFL++ can mutate these knobs freely.
     */
    const uint8_t *tail = data + (size - 8);
    uint8_t mode_sel   = tail[0] % 3;        /* 0: full, 1: decode_area, 2: single_tile */
    uint8_t cp_reduce  = tail[1] & 0x03;     /* 0..3 resolution reduction */
    uint8_t cp_layer   = tail[2] & 0x03;     /* 0..3 quality layers (0 = all) */
    uint8_t fmt_bit    = tail[3] & 0x01;
    uint8_t area_x0_s  = tail[4];
    uint8_t area_y0_s  = tail[5];
    uint8_t area_x1_s  = tail[6];
    uint8_t area_y1_s  = tail[7];

    /* Optional env override to lock onto a single directed mode (e.g., FUZZ_MODE=1 for ROI CVEs) */
    const char *env_mode = getenv("FUZZ_MODE");
    if (env_mode && env_mode[0] >= '0' && env_mode[0] <= '2') {
        mode_sel = (uint8_t)(env_mode[0] - '0');
    }

    OPJ_CODEC_FORMAT format = detect_format(data, size, fmt_bit);

    mem_stream_t mem;
    mem.data = data;
    mem.size = size;
    mem.offset = 0;

    opj_stream_t *stream = opj_stream_create(OPJ_J2K_STREAM_CHUNK_SIZE, OPJ_TRUE);
    if (!stream) {
        return;
    }
    opj_stream_set_user_data(stream, &mem, NULL);
    opj_stream_set_user_data_length(stream, (OPJ_UINT64)size);
    opj_stream_set_read_function(stream, mem_read);
    opj_stream_set_skip_function(stream, mem_skip);
    opj_stream_set_seek_function(stream, mem_seek);

    opj_codec_t *codec = opj_create_decompress(format);
    if (!codec) {
        opj_stream_destroy(stream);
        return;
    }

    opj_set_info_handler(codec, silent_callback, NULL);
    opj_set_warning_handler(codec, silent_callback, NULL);
    opj_set_error_handler(codec, silent_callback, NULL);

    opj_dparameters_t params;
    opj_set_default_decoder_parameters(&params);
    params.cp_reduce = cp_reduce;
    params.cp_layer = cp_layer;
    if (tail[3] & 0x02) {
        params.flags |= OPJ_DPARAMETERS_IGNORE_PCLR_CMAP_CDEF_FLAG;
    }

    if (!opj_setup_decoder(codec, &params)) {
        opj_destroy_codec(codec);
        opj_stream_destroy(stream);
        return;
    }

    opj_image_t *image = NULL;
    if (!opj_read_header(stream, codec, &image) || !image) {
        if (image) {
            opj_image_destroy(image);
        }
        opj_destroy_codec(codec);
        opj_stream_destroy(stream);
        return;
    }

    /*
     * Guard against trivial OOMs from huge header dimensions so AFL++ focuses
     * on real memory-safety bugs (heap-buffer-overflow, UAF, OOB read/write).
     * Keep the cap generous enough to still trigger dimension-mismatch CVEs.
     */
    uint64_t width = (image->x1 > image->x0) ? (uint64_t)(image->x1 - image->x0) : 0;
    uint64_t height = (image->y1 > image->y0) ? (uint64_t)(image->y1 - image->y0) : 0;
    uint64_t numcomps = image->numcomps;
    if (width == 0 || height == 0 || numcomps == 0 || numcomps > 16 ||
        width > 16384 || height > 16384 || (width * height * numcomps) > (16ULL * 1024ULL * 1024ULL)) {
        /* Still allow Mode 1 (sub-region decode_area) on large canvases because
         * CVE-2020-6851 / CVE-2020-8112 specifically involve sub-region windows! */
        if (mode_sel != 1) {
            opj_image_destroy(image);
            opj_destroy_codec(codec);
            opj_stream_destroy(stream);
            return;
        }
    }

    if (mode_sel == 1) {
        /* Directed Mode 1: Sub-region decode via opj_set_decode_area()
         * Keep full canvas span (do not clamp to 4096) so dimension-mismatch
         * and large-coordinate edge checks in j2k.c / t1.c are reachable. */
        OPJ_UINT32 span_x = (image->x1 > image->x0) ? (image->x1 - image->x0) : 64;
        OPJ_UINT32 span_y = (image->y1 > image->y0) ? (image->y1 - image->y0) : 64;

        OPJ_INT32 da_x0 = map_coord(image->x0, span_x, area_x0_s);
        OPJ_INT32 da_y0 = map_coord(image->y0, span_y, area_y0_s);
        OPJ_INT32 da_x1 = map_coord(image->x0, span_x, area_x1_s);
        OPJ_INT32 da_y1 = map_coord(image->y0, span_y, area_y1_s);

        if (da_x1 <= da_x0) da_x1 = (da_x0 < 0x7FFFFFFF) ? (da_x0 + 1) : da_x0;
        if (da_y1 <= da_y0) da_y1 = (da_y0 < 0x7FFFFFFF) ? (da_y0 + 1) : da_y0;

        if (opj_set_decode_area(codec, image, da_x0, da_y0, da_x1, da_y1)) {
            if (opj_decode(codec, stream, image)) {
                opj_end_decompress(codec, stream);
            }
        }
    } else if (mode_sel == 2) {
        /* Directed Mode 2: Single-tile decode via opj_get_decoded_tile() */
        OPJ_UINT32 tile_idx = (OPJ_UINT32)(area_x0_s % 16);
        if (opj_get_decoded_tile(codec, stream, image, tile_idx)) {
            opj_end_decompress(codec, stream);
        }
    } else {
        /* Directed Mode 0: Full codestream/JP2 decode */
        if (opj_decode(codec, stream, image)) {
            opj_end_decompress(codec, stream);
        }
    }

    opj_image_destroy(image);
    opj_destroy_codec(codec);
    opj_stream_destroy(stream);
}

int main(int argc, char **argv) {
#ifdef __AFL_FUZZ_TESTCASE_LEN
    /* AFL++ Persistent Mode + Shared-Memory Fuzzing */
    __AFL_INIT();
    unsigned char *buf = __AFL_FUZZ_TESTCASE_BUF;
    while (__AFL_LOOP(10000)) {
        int len = __AFL_FUZZ_TESTCASE_LEN;
        if (len > 0) {
            fuzz_one_input(buf, (size_t)len);
        }
    }
    return 0;
#else
    /* Standalone mode for ASan/UBSan crash reproduction & triage */
    if (argc < 2) {
        fprintf(stderr, "Usage: %s <input_file> [input_file2 ...]\n", argv[0]);
        return 1;
    }
    for (int i = 1; i < argc; i++) {
        FILE *f = fopen(argv[i], "rb");
        if (!f) {
            perror(argv[i]);
            continue;
        }
        fseek(f, 0, SEEK_END);
        long sz = ftell(f);
        fseek(f, 0, SEEK_SET);
        if (sz > 0 && sz <= (32L * 1024L * 1024L)) {
            uint8_t *buf = (uint8_t *)malloc((size_t)sz);
            if (buf) {
                if (fread(buf, 1, (size_t)sz, f) == (size_t)sz) {
                    fuzz_one_input(buf, (size_t)sz);
                }
                free(buf);
            }
        }
        fclose(f);
    }
    return 0;
#endif
}
