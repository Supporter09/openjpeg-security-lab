# Overnight Multi-Core Directed Fuzzing Report (OpenJPEG v2.3.1)

## Aggregate Totals
- **Target:** OpenJPEG `v2.3.1` (`fuzz/directed_harness.c` + `fuzz/afl_allowlist.txt`, 8 core modules)
- **Duration:** 28,800 s (8 hours, 4 parallel AFL++ workers)
- **Total executions:** 236,686,643
- **Combined throughput:** 8,218.87 exec/s
- **Peak directed edge coverage:** 5,518 / 9,192 (60.03%, `cmplog` worker)
- **Max cycles completed:** 53 (`main` worker)
- **Total saved crashes (raw):** 488 (all `sig:04` from `ubsan` worker; 0 ASan crashes across 161.4M ASan execs)
- **Total saved hangs (raw):** 125 (>1,000 ms)

## Per-Worker Breakdown
| Worker | Instrumentation & Schedule | Execs Done | Execs/s | Corpus | Edges Found | Coverage | Cycles | Crashes | Hangs |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `main` | ASan · `-p fast` | 36,309,406 | 1,260.83 | 7,282 | 5,467 / 9,192 | 59.48% | 53 | 0 | 36 |
| `cmplog` | ASan + CmpLog · `-p explore` | 84,418,617 | 2,931.41 | 7,515 | 5,518 / 9,192 | 60.03% | 6 | 0 | 29 |
| `mopt` | ASan + MOpt · `-L 0 -p rare` | 40,652,382 | 1,411.64 | 7,250 | 5,465 / 9,192 | 59.45% | 0 | 0 | 29 |
| `ubsan` | UBSan · `-p coe` | 75,306,238 | 2,614.99 | 6,793 | 5,027 / 20,453* | 24.58%* | 7 | 488 | 31 |

*\*The `ubsan` binary instruments additional sanitizer check branches (20,453 total edges vs. 9,192 on the ASan binaries).*

## Full Crash Triage (488 / 488 Crashes Replayed)
All 488 saved crash inputs (`sig:04`) were replayed against the standalone ASan+UBSan triage binary under both `FUZZ_MODE=1` and `FUZZ_MODE=auto` (raw log: `evidence/asan/overnight_v2.3.1_triage_full.log`).

- **ASan Memory Corruption:** `0`
- **UBSan Unique Locations:** `14` distinct sites across `dwt.c` and `tcd.c`

| Error Class (UBSan) | Source Location | Replay Hits | Notes |
| :--- | :--- | :---: | :--- |
| Signed integer overflow | `dwt.c:1713:66` | 199 | `opj_dwt_decode_partial_1_parallel` lifting step |
| Signed integer overflow | `dwt.c:1804:63` | 28 | Inverse DWT lifting arithmetic |
| Signed integer overflow | `dwt.c:1746:69` | 4 | Inverse DWT lifting arithmetic |
| Signed integer overflow | `dwt.c:1791:66` | 2 | Inverse DWT lifting arithmetic |
| Signed integer overflow | `dwt.c:1752:70` | 2 | Inverse DWT lifting arithmetic |
| Signed integer overflow | `dwt.c:468:34` | 1 | DWT 5-3 / 9-7 transform |
| Signed integer overflow | `dwt.c:1650:43` | 1 | DWT partial decode step |
| Applying zero offset to null pointer | `tcd.c:2227:31` | 403 | `opj_tcd_dc_level_shift_decode` (empty/partial tile) |
| Applying zero offset to null pointer | `tcd.c:2245:31` | 258 | `opj_tcd_dc_level_shift_decode` (empty/partial tile) |
| Applying zero offset to null pointer | `dwt.c:2219:11` | 23 | Null pointer + 0 offset in DWT tile decode |
| Applying zero offset to null pointer | `dwt.c:1493:35` | 13 | Null pointer + 0 offset in DWT decode |
| Applying zero offset to null pointer | `dwt.c:2264:7` | 8 | Null pointer + 0 offset in DWT decode |
| Applying zero offset to null pointer | `dwt.c:1438:35` | 6 | Null pointer + 0 offset in DWT decode |
| Applying zero offset to null pointer | `dwt.c:1490:35` | 1 | Null pointer + 0 offset in DWT decode |
