/*
 * Generates compact, structurally diverse, valid JPEG 2000 (.j2k / .jp2)
 * seed images (< 2 KB each) using libopenjp2's official encoder API.
 *
 * Covers: grayscale, sRGB, multi-tile, multi-layer/multi-res, 4:2:0 subsampling,
 * 16-bit signed irreversible 9-7 DWT, and RLCP progression with SOP/EPH markers.
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "openjpeg.h"

static void silent_msg(const char *msg, void *data) {
    (void)msg;
    (void)data;
}

static int encode_seed(const char *out_path,
                       OPJ_CODEC_FORMAT fmt,
                       OPJ_UINT32 w,
                       OPJ_UINT32 h,
                       OPJ_UINT32 numcomps,
                       OPJ_UINT32 tile_w,
                       OPJ_UINT32 tile_h,
                       int numres,
                       int numlayers,
                       OPJ_UINT32 prec,
                       OPJ_UINT32 sgnd,
                       int subsample_chroma,
                       int irrev,
                       OPJ_PROG_ORDER prog,
                       int sop_eph) {
    opj_cparameters_t params;
    opj_set_default_encoder_parameters(&params);
    params.numresolution = numres;
    params.tcp_numlayers = numlayers;
    params.irreversible = irrev;
    params.prog_order = prog;
    if (sop_eph) {
        params.csty |= 0x02; /* SOP */
        params.csty |= 0x04; /* EPH */
    }
    for (int i = 0; i < numlayers && i < 100; i++) {
        params.tcp_rates[i] = (i == numlayers - 1) ? 0.0f : (float)(10 * (numlayers - i));
    }
    params.cp_disto_alloc = 1;
    if (tile_w > 0 && tile_h > 0) {
        params.tile_size_on = OPJ_TRUE;
        params.cp_tdx = (int)tile_w;
        params.cp_tdy = (int)tile_h;
    }

    opj_image_cmptparm_t cmptparm[4];
    memset(cmptparm, 0, sizeof(cmptparm));
    for (OPJ_UINT32 c = 0; c < numcomps && c < 4; c++) {
        OPJ_UINT32 dx = (subsample_chroma && c > 0) ? 2 : 1;
        OPJ_UINT32 dy = (subsample_chroma && c > 0) ? 2 : 1;
        cmptparm[c].dx = dx;
        cmptparm[c].dy = dy;
        cmptparm[c].w = (w + dx - 1) / dx;
        cmptparm[c].h = (h + dy - 1) / dy;
        cmptparm[c].prec = prec;
        cmptparm[c].bpp = prec;
        cmptparm[c].sgnd = sgnd;
    }

    OPJ_COLOR_SPACE cs = (numcomps == 1) ? OPJ_CLRSPC_GRAY
                         : (subsample_chroma ? OPJ_CLRSPC_SYCC : OPJ_CLRSPC_SRGB);
    opj_image_t *image = opj_image_create(numcomps, cmptparm, cs);
    if (!image) return 1;

    image->x0 = 0;
    image->y0 = 0;
    image->x1 = w;
    image->y1 = h;

    for (OPJ_UINT32 c = 0; c < numcomps; c++) {
        OPJ_UINT32 cw = image->comps[c].w;
        OPJ_UINT32 ch = image->comps[c].h;
        for (OPJ_UINT32 y = 0; y < ch; y++) {
            for (OPJ_UINT32 x = 0; x < cw; x++) {
                int v = (int)((x * 17 + y * 31 + c * 53) & 0xFF);
                if (sgnd) v -= 128;
                image->comps[c].data[y * cw + x] = v;
            }
        }
    }

    opj_codec_t *codec = opj_create_compress(fmt);
    if (!codec) {
        opj_image_destroy(image);
        return 1;
    }
    opj_set_info_handler(codec, silent_msg, NULL);
    opj_set_warning_handler(codec, silent_msg, NULL);
    opj_set_error_handler(codec, silent_msg, NULL);

    if (!opj_setup_encoder(codec, &params, image)) {
        opj_destroy_codec(codec);
        opj_image_destroy(image);
        return 1;
    }

    opj_stream_t *stream = opj_stream_create_default_file_stream(out_path, OPJ_FALSE);
    if (!stream) {
        opj_destroy_codec(codec);
        opj_image_destroy(image);
        return 1;
    }

    int ok = opj_start_compress(codec, image, stream) &&
             opj_encode(codec, stream) &&
             opj_end_compress(codec, stream);

    opj_stream_destroy(stream);
    opj_destroy_codec(codec);
    opj_image_destroy(image);
    return ok ? 0 : 1;
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "Usage: %s <output_dir>\n", argv[0]);
        return 1;
    }
    const char *dir = argv[1];
    char path[1024];

    snprintf(path, sizeof(path), "%s/tiny_gray_8x8.j2k", dir);
    encode_seed(path, OPJ_CODEC_J2K, 8, 8, 1, 0, 0, 2, 1, 8, 0, 0, 0, OPJ_LRCP, 0);

    snprintf(path, sizeof(path), "%s/tiny_rgb_16x16.jp2", dir);
    encode_seed(path, OPJ_CODEC_JP2, 16, 16, 3, 0, 0, 3, 2, 8, 0, 0, 0, OPJ_LRCP, 0);

    snprintf(path, sizeof(path), "%s/tiny_multitile_16x16.j2k", dir);
    encode_seed(path, OPJ_CODEC_J2K, 16, 16, 3, 8, 8, 2, 2, 8, 0, 0, 0, OPJ_LRCP, 0);

    snprintf(path, sizeof(path), "%s/tiny_multilayer_16x16.jp2", dir);
    encode_seed(path, OPJ_CODEC_JP2, 16, 16, 3, 8, 8, 3, 3, 8, 0, 0, 0, OPJ_LRCP, 0);

    snprintf(path, sizeof(path), "%s/tiny_subsampled_16x16.j2k", dir);
    encode_seed(path, OPJ_CODEC_J2K, 16, 16, 3, 8, 8, 2, 1, 8, 0, 1, 0, OPJ_RPCL, 0);

    snprintf(path, sizeof(path), "%s/tiny_16bit_irrev_8x8.j2k", dir);
    encode_seed(path, OPJ_CODEC_J2K, 8, 8, 3, 0, 0, 2, 1, 16, 1, 0, 1, OPJ_PCRL, 0);

    snprintf(path, sizeof(path), "%s/tiny_rlcp_sop_16x16.jp2", dir);
    encode_seed(path, OPJ_CODEC_JP2, 16, 16, 3, 8, 8, 3, 2, 8, 0, 0, 1, OPJ_RLCP, 1);

    return 0;
}
