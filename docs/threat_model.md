# Threat Model & Attack Surface Analysis: OpenJPEG Decoder

**Course Alignment**: SoftSec Lecture 1 (`1-Introduction.pdf`) & Lecture 2 (`2-basic_principles.pdf`)  
**Target Utility**: `opj_decompress` (OpenJPEG 2.5.4)  
**Input Domain**: Untrusted file stream parsed from CLI (`-i <filename.jp2>`)

---

## 1. System Decomposition & Attack Surface

The OpenJPEG decoder takes untrusted binary file streams and transforms them into raw or decompressed raster images (`.pgm`, `.bmp`, `.png`).

```
                    [ UNTRUSTED ATTACK SURFACE ]
                    Malicious / Crafted .jp2 file
                                 │
                                 ▼
                     opj_decompress (CLI Front-End)
               `src/bin/jp2/opj_decompress.c:1340`
                                 │
        ┌────────────────────────┴────────────────────────┐
        ▼                                                 ▼
[ JP2 Container Parser ]                         [ Color Management ]
 `src/lib/openjp2/jp2.c`                         `src/bin/jp2/color.c`
 - Box header parsing (length/type)               - ICC profiles
 - Palette mapping (`opj_jp2_apply_pclr`)         - SyCC to RGB
 - Channel definition (`opj_jp2_apply_cdef`)      - CMYK to RGB
        │
        ▼
[ J2K Codestream Decoder ]
 `src/lib/openjp2/j2k.c`
 - Marker dispatch table (`j2k_memory_marker_handler_tab`)
 - SIZ, COD, QCD, SOT, SOD marker extraction
 - Subband coordinate arithmetic (`opj_j2k_read_siz`)
        │
        ▼
[ Tile / Packet Decoder (tcd.c, t2.c) ]
 - Tier-2 packet parsing (`opj_t2_decode_packets`)
 - Tag tree resolution (`tgt.c`)
        │
        ▼
[ Entropy & Wavelet Reconstruction ]
 - Tier-1 codeblock decoding (`t1.c` / `ht_dec.c`)
 - Discrete Wavelet Transform (`dwt.c`)
 - Multi-Component Transform (`mct.c`)
```

---

## 2. Attacker Capabilities & Assumptions (Lecture 2: Threat Model)

Per Lecture 2 (`2-basic_principles.pdf`, pp. 3–5):
- **Attacker Capability**: The adversary can supply an arbitrarily crafted binary file to `opj_decompress` via local CLI execution, automated batch processing (e.g., thumbnail generator), or downstream embedded decoders (e.g., PDF viewer rendering an embedded JP2 image).
- **Attacker Goal**:
  1. *Denial of Service (Availability violation)*: Cause process abort, infinite loop, memory exhaustion, or segmentation fault.
  2. *Information Disclosure (Confidentiality violation)*: Trigger out-of-bounds heap/stack reads, leaking uninitialized memory contents or cryptographic data from adjacent heap chunks.
  3. *Remote Code Execution (Integrity violation)*: Corrupt heap chunk metadata, function pointers in `opj_codec_private_t`, or return addresses on the stack to hijack control flow.
- **Out of Scope**: Physical attacks, operating system root compromise, tampering with compiled binary on disk.

---

## 3. STRIDE Threat Assessment

| Threat Category | Applicability to OpenJPEG | Specific Vulnerability Mechanism & Root Cause |
|:---|:---|:---|
| **Spoofing** | Low | Spoofing image origin or MIME type to force decoder invocation. |
| **Tampering** | **CRITICAL** | Modifying box lengths in `jp2.c` or marker lengths in `j2k.c` to induce integer overflow or underflow during memory allocation. |
| **Repudiation** | Low | Not directly applicable to single-file image decoding. |
| **Information Disclosure** | **HIGH** | Out-of-bounds read (`heap-buffer-overflow-read`) when decoding malformed color palette columns (`pclr`) or ICC color profile data (`color.c`). |
| **Denial of Service** | **CRITICAL** | Allocating excessive memory based on oversized dimensions ($X_{siz} \times Y_{siz}$) causing Out-Of-Memory (OOM) or crashing via NULL-pointer dereference. |
| **Elevation of Privilege** | **CRITICAL** | Out-of-bounds heap write (`heap-buffer-overflow-write`) overwriting function pointers in decoder dispatch tables, bypassing ASLR/DEP via ROP chains. |

---

## 4. Academic Vulnerability Classification (Lecture 1)

1. **Spatial Memory Safety Violations**:
   - Out-of-bounds write in `tcd.c` when subband coefficients exceed tile allocated boundaries.
   - Array indexing without verifying upper bound against buffer length.
2. **Temporal Memory Safety Violations**:
   - Use-After-Free (UAF) or double-free in tile deconstruction (`opj_tcd_free_tile`) during error-abort unwinding.
3. **Integer Arithmetic Flaws**:
   - $W \times H \times C \times \text{bpp}$ overflow in 32-bit arithmetic leading to small memory allocation followed by large memory copy.

---

## 5. Security Objectives & Invariants

To satisfy defensive security principles:
- **Invariant 1 (Strict Bounds Checking)**: No loop or pointer arithmetic shall advance beyond the explicitly verified byte boundaries of the current box or marker.
- **Invariant 2 (Checked Arithmetic)**: All buffer sizing computations MUST use saturation or overflow-checked arithmetic (e.g. `opj_uint_adds`, `opj_uint_subs`).
- **Invariant 3 (Deterministic Error Handling)**: Any format violation must result in immediate termination with clean resource deallocation (`opj_destroy_codec`, `opj_stream_destroy`, `opj_image_destroy`) without leaving dangling pointers or leaking heap memory.
