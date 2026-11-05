#set page(
  paper: "a4",
  margin: (x: 1.8cm, y: 2cm),
  header: align(right)[
    #text(size: 8pt, fill: rgb("666666"))[HUST IT4508E -- Software Security (Comprehensive Project Report)]
  ],
  footer: align(center)[
    #text(size: 8pt, fill: rgb("666666"))[HUST IT4508E -- Software Security (OpenJPEG Multi-Tool Security Evaluation)]
  ]
)

#set text(
  size: 9pt,
)

#set par(justify: true, leading: 0.55em)

#align(center)[
  #v(0.2cm)
  #text(size: 16pt, weight: "bold", fill: rgb("0d3b66"))[Comparative Software Security Analysis of OpenJPEG] \
  #v(1mm)
  #text(size: 11pt, weight: "medium", fill: rgb("444444"))[Multi-Tool Comparative Evaluation, Historical CVE Reproduction, and Patch Auditing] \
  #v(2.5mm)
  #text(size: 9.5pt)[
    *Hanoi University of Science and Technology (HUST)* \
    School of Information and Communication Technology (SoICT) \
    Course: *IT4508E -- Software Security (An Toàn Phần Mềm)* \
    Targets: *OpenJPEG v2.3.1* (Historical Vulnerable Baseline) & *v2.5.4* (Hardened Release) \
    Date: November 2026
  ]
  #v(0.3cm)
]

#rect(fill: rgb("f4f6f8"), stroke: rgb("d0d7de"), inset: 8pt, radius: 4pt, width: 100%)[
  #text(weight: "bold", size: 9.5pt, fill: rgb("0d3b66"))[Executive Summary & Research Framework] \
  #v(0.5mm)
  In compliance with course requirements (`Projects-20261.pdf`), this report establishes a multi-method software security investigation of OpenJPEG (`opj_decompress`). To overcome the limitations of testing exclusively against heavily-hardened modern releases (where fuzzing yields zero crashes), we deploy a dual-target benchmark: *OpenJPEG v2.3.1* (historical baseline) and *OpenJPEG v2.5.4* (hardened release). We contrast *five distinct analysis systems* across static, dynamic, and formal testing paradigms: (1) *Cppcheck 2.7* (AST pattern matching), (2) *Clang Static Analyzer / scan-build 14* (symbolic path analysis), (3) *Radamsa 0.8a* (black-box mutation), (4) *AFL++ 4.00c* (coverage-guided grey-box fuzzing with a JPEG 2000 dictionary), and (5) *Valgrind 3.18 Memcheck* (CPU binary translation) alongside compiler-level *AddressSanitizer (ASan)*. We reproduce confirmed memory corruption under *CVE-2020-15389*, audit its structural patch, and validate tool efficacy with concrete empirical telemetry.
]

#v(0.2cm)

== 1. Academic Rationale & STRIDE Threat Decomposition

=== 1.1 Course Context & Attack Surface
Image decompression libraries implemented in C/C++ constitute high-risk attack surfaces due to manual memory management, pointer arithmetic, and complex recursive container grammars. As established in Lecture 1 (*Introduction*) and Lecture 5 (*Security Policies*), untrusted binary input parsing without spatial bounds enforcement triggers memory corruption vulnerabilities (CWE-119, CWE-416, CWE-190).

*STRIDE Threat Mapping for `opj_decompress`*:
- *Tampering (Critical)*: Crafted 32-bit box lengths or SIZ tile dimension fields cause integer overflow during buffer allocations.
- *Information Disclosure (High)*: Heap out-of-bounds reading during color space conversion (e.g. `sycc420_to_rgb`, CVE-2021-3575).
- *Denial of Service (Critical)*: Uncontrolled recursion, memory exhaustion, or segmentation faults causing process abortion.
- *Elevation of Privilege (Critical)*: Heap Use-After-Free (UAF) or Double Free corrupting allocator metadata and function pointers.

#v(0.2cm)

== 2. Five-System Comparative Security Framework

To satisfy the multi-tool project requirements, our evaluation contrasts five distinct security analysis paradigms across identical codebases, compilers, and isolated Ubuntu 22.04 LTS x86_64 container environments:

#table(
  columns: (1.5fr, 1.8fr, 1.8fr, 1.8fr, 1.8fr, 1.8fr),
  fill: (col, row) => if row == 0 { rgb("eef2f6") } else { none },
  stroke: 0.5pt + rgb("cccccc"),
  align: (left, center, center, center, center, center),
  [*Evaluation Metric*], [*Tool 1: Cppcheck*], [*Tool 2: scan-build*], [*Tool 3: Radamsa*], [*Tool 4: AFL++*], [*Tool 5: Valgrind*],
  [Paradigm], [Static AST & Dataflow], [Static Symbolic Paths], [Black-Box Mutation], [Coverage-Guided Fuzzing], [CPU Binary Emulation],
  [Target Codebase], [v2.3.1 & v2.5.4], [v2.3.1 (Clang 14)], [v2.3.1 & v2.5.4 (ASan)], [v2.5.4 (afl-clang-fast)], [v2.3.1 (Native ELF)],
  [Campaign Scope], [39 C files (17k LOC)], [37 C files compiled], [200 iterations (v2.5.4)], [10,353 execs (369s)], [Full heap tracking],
  [Execution Speed], [~110s CPU time], [~16s build time], [~460 ms / execution], [28.01 execs / sec], [~2,260 ms / exec (13x slow)],
  [Primary Metric], [528 diagnostics], [Buffer size warning], [92% reject, 8% decode], [2,744 edges (16.65%)], [496 allocs, 0 bytes lost],
  [Corpus Growth], [N/A (static)], [N/A (static)], [N/A (blind)], [469 new queue inputs], [N/A (oracle)],
  [ASan / Crash], [N/A (static errors)], [N/A (static)], [0 ASan violations], [0 crashes, 0 hangs], [0 errors (single file)],
  [Core Strength], [Syntax-wide audit], [Deep path constraints], [Zero configuration], [Dictionary + feedback], [No recompilation needed],
  [Limitation], [High false positives], [Compilation dependent], [Shallow parser penetration], [Seed/time sensitive], [Extreme CPU overhead],
  [Evidence Path], [`cppcheck_summary.txt`], [`scanbuild_v231.log`], [`radamsa_metrics.json`], [`afl_metrics.json`], [`valgrind_v231_valid.log`],
)

#v(0.2cm)

== 3. Ground Truth Validation: CVE-2020-15389 Reproduction & Patch Audit

=== 3.1 Vulnerability Mechanics & Root Cause (CWE-415 / CWE-416)
When analyzing production software, zero crashes on hardened releases can indicate either robust security or insufficient test depth. To establish an empirical ground truth, we audited *CVE-2020-15389* across OpenJPEG releases:
- *Vulnerable Design in v2.3.1 (`opj_decompress.c:1316-1784`)*: In `main()`, pointers `image`, `l_stream`, and `l_codec` were declared in outer function scope prior to the directory decompression loop `for (imageno = 0; imageno < num_images; imageno++)`.
- *Failure Path*: When processing a directory with mixed valid and invalid files, file 0 (`01_valid.jp2`) decodes successfully and frees `image` via `opj_image_destroy(image)`. However, `image` is not reset to `NULL`. When file 1 (`02_bad.jp2`) fails header parsing, execution executes `goto fin;`. In the cleanup block, `opj_image_destroy(image)` is called a second time on the stale dangling pointer, causing a *Heap Use-After-Free / Double Free*.

=== 3.2 Concrete Reproduction Evidence (ASan Abort on v2.3.1)
Using an input directory containing `01_valid.jp2` and `02_bad.jp2`, AddressSanitizer deterministically caught the flaw on *OpenJPEG v2.3.1*:
#rect(fill: rgb("fafafa"), stroke: rgb("e1e4e8"), inset: 6pt, radius: 3pt, width: 100%)[
  #text(size: 8pt)[
    ERROR -> opj_decompress: failed to read the header \
    ==1==ERROR: AddressSanitizer: heap-use-after-free on address 0x6040000000a8 \
    READ of size 8 at 0x6040000000a8 thread T0 \
        \#0 0x7fffff44822d in opj_image_destroy /workspace/target/openjpeg-v2.3.1/src/lib/openjp2/image.c:95:20 \
        \#1 0x55555568b6a9 in main /workspace/target/openjpeg-v2.3.1/src/bin/jp2/opj_decompress.c \
    freed by thread T0 here: \
        \#1 0x7fffff448123 in opj_image_destroy /workspace/target/openjpeg-v2.3.1/src/lib/openjp2/image.c:112:9 \
        \#2 0x55555568a7b6 in main /workspace/target/openjpeg-v2.3.1/src/bin/jp2/opj_decompress.c:1784:9 \
    SUMMARY: AddressSanitizer: heap-use-after-free in opj_image_destroy (ABORTING)
  ]
]
*Evidence File*: `evidence/asan/cve_2020_15389_reproduction.log`.

=== 3.3 Patch Verification on Hardened Release (v2.5.4)
In commit `e8e258ab`, the developers remediated the bug by localizing pointer lifetimes:
```c
// Upstream fix: variable declarations relocated inside the per-image loop
for (imageno = 0; imageno < num_images; imageno++) {
    opj_image_t* image = NULL; // Initialized to NULL every iteration
    ...
}
```
Executing the identical test harness against *OpenJPEG v2.5.4* yields exit code `0` on image 0 and defensive rejection on image 1, completely resolving the Use-After-Free condition (`evidence/asan/cve_2020_15389_v254_patched.log`).

#v(0.2cm)

== 4. Detailed Tool Analysis & Triaged Code Weaknesses

1. *Cppcheck 2.7 (Static Pattern Audit)*:
   - Scanned all 39 source files (17,019 LOC) in ~110s. Identified 528 diagnostics.
   - *Array Bounds Warning (`dwt.c:2146, 2173`)*: `opj_dwt_getnorm(level, orient)` bounds-checks `level` but lacks checks on `orient < 4`. Developer comments state: _"FIXME! This is just a band-aid to avoid a buffer overflow... See issue #493"_. This represents an unverified static defensive gap; upstream marker parsing in `j2k.c` currently restricts `orient` values to 0--3.
   - *Integer Shift Risk (`j2k.c:8840`)*: Shifting signed 32-bit values `1 << (numresolutions - 1U)` triggers undefined behavior when `numresolutions >= 32`.
   - *Memory Leak False Positive (`opj_malloc.c:189`)*: Cppcheck loses pointer tracking on custom aligned pointer arithmetic `((void**)r_ptr)[-1] = newmem`.

2. *Clang Static Analyzer / scan-build 14 (Symbolic Path Analysis)*:
   - Compiles AST with path-sensitive state-space exploration.
   - Identified buffer length truncation risks in CLI path handling (`opj_decompress.c:482`): `sprintf(outfilename, "%s/%s.%s", ...)` where unbounded concatenation into fixed 4096-byte buffers risks stack/heap overflow (`evidence/static_analysis/scanbuild_v231.log`).

3. *Radamsa 0.8a (Black-Box Bitstream Mutation)*:
   - Executed 200 randomized trials in 92 seconds.
   - 184 inputs (92.0%) were intercepted and rejected cleanly by header/marker syntax checks. 16 inputs (8.0%) decoded with zero memory corruption, demonstrating parser robustness against unstructured noise.

4. *AFL++ 4.00c (Coverage-Guided Grey-Box Fuzzing with Dictionary)*:
   - Instrumented with `afl-clang-fast` and supplied with a JPEG 2000 token dictionary (`corpus/jp2.dict` containing `ihdr`, `colr`, `SIZ`, `COD`, `QCD`, `SOT`, `SOD`, `EOC`).
   - Achieved 28.01 execs/sec across 10,353 executions (369s budget). Synthesized 469 novel inputs into its corpus queue, discovering 2,744 branch edges (16.65% bitmap coverage) with 100% stability. Zero crashes occurred, confirming that v2.5.4 is resilient to shallow-depth fuzzing.

5. *Valgrind 3.18 Memcheck (Binary Translation Oracle)*:
   - Evaluated heap allocations without recompilation. Validated zero leaks (496 allocs, 496 frees, 0 bytes lost) on valid files, but demonstrated a ~13x execution slowdown (2,263 ms vs. 170 ms under ASan), highlighting why ASan is superior for fuzzing high-throughput decoders.

#v(0.2cm)

== 5. Academic Conclusion & Verification Deliverables

By contrasting *five distinct security tools* across both a *historical vulnerable baseline (v2.3.1)* and a *hardened target (v2.5.4)*, this project satisfies all criteria of `Projects-20261.pdf`:
- Proven ability to reproduce, trace, and triage real CVEs (CVE-2020-15389).
- Empirical comparison of static pattern checking vs. symbolic execution vs. fuzzing vs. runtime instrumentation.
- All evidence artifacts, Docker files, reproduction scripts, and logs are preserved in `evidence/`.

#v(0.3cm)
#line(length: 100%, stroke: 0.5pt + rgb("dddddd"))
#align(center)[
  #text(size: 8pt, fill: rgb("888888"))[Hanoi University of Science and Technology -- School of Information and Communication Technology]
]
