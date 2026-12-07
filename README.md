# OpenJPEG Security Lab

[![DevSecOps CI](https://github.com/Supporter09/openjpeg-security-lab/actions/workflows/ci.yml/badge.svg)](https://github.com/Supporter09/openjpeg-security-lab/actions/workflows/ci.yml)
[![Docker](https://img.shields.io/badge/Docker-Ubuntu%2022.04%20amd64-2496ED?style=flat-square&logo=docker&logoColor=white)](docker/Dockerfile)
[![Target](https://img.shields.io/badge/OpenJPEG-v2.5.4%20%7C%20v2.3.1-1B4D7E?style=flat-square&logo=c&logoColor=white)](https://github.com/uclouvain/openjpeg)
[![AFL++](https://img.shields.io/badge/Fuzzing-AFL%2B%2B%204.00c-0F766E?style=flat-square&logo=gnu-bash&logoColor=white)](scripts/09_overnight_multicore_dgf.sh)
[![Sanitizers](https://img.shields.io/badge/Sanitizers-ASan%20%2B%20UBSan-B91C1C?style=flat-square&logo=llvm&logoColor=white)](evidence/asan/)
[![Report](https://img.shields.io/badge/Report-XeLaTeX%20PDF-475569?style=flat-square&logo=latex&logoColor=white)](report/main.pdf)

**Static analysis, directed multi-core fuzzing, and sanitizer-based validation for [OpenJPEG](https://github.com/uclouvain/openjpeg).**

A software security project for HUST IT4508E. All builds and experiments run inside a reproducible **Ubuntu 22.04 / `linux/amd64`** container, combining baseline verification on **OpenJPEG v2.5.4**, historical **CVE-2020-15389** regression on **v2.3.1**, and an **8-hour 4-core directed fuzzing campaign** (236.7M executions).

[Read the report](report/main.pdf) · [Experiment scripts](scripts/) · [Evidence](evidence/) · [Threat model](docs/threat_model.md)

## Architecture

![OpenJPEG Security Lab Architecture](docs/assets/lab-architecture.svg)

*Editable diagram source: [`docs/assets/lab-architecture.drawio`](docs/assets/lab-architecture.drawio)*

## What is inside

| Component | Purpose |
| :--- | :--- |
| **Cppcheck 2.7** | Static AST dataflow diagnostics and candidates for manual audit |
| **Radamsa 0.8a** | Black-box mutation baseline against valid JP2 seeds |
| **AFL++ 4.00c (DGF)** | Persistent-mode directed fuzzing (LLVM allowlist, CmpLog, MOpt, UBSan) |
| **ASan / UBSan** | Runtime instrumentation and automated crash replay triage |
| **CVE-2020-15389 demo** | Historical Heap-Use-After-Free reproduction on v2.3.1 vs. v2.5.4 |
| **LaTeX report** | Full methodology, evidence tables, diagrams and limitations (`report/main.pdf`) |

## Fuzzing Progression & Overnight Results (v2.3.1)

![Overnight 4-Core Directed Fuzzing Topology](docs/assets/overnight-fuzzing-architecture.svg)

*Editable diagram source: [`docs/assets/overnight-fuzzing-architecture.drawio`](docs/assets/overnight-fuzzing-architecture.drawio)*

![Fuzzing Progression and Overnight Worker Breakdown](docs/assets/fuzzing-progression.svg)

### Campaign comparison

| Campaign | Target | Duration | Executions | Speed | Peak Coverage | Crashes / Hangs |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: |
| **Radamsa baseline** | `v2.5.4` CLI | 92 s | 200 | 2.17 /s | — | 0 / 0 |
| **AFL++ CLI baseline** | `v2.5.4` CLI | 369 s | 10,353 | 28.0 /s | 16.65% (2,744) | 0 / 0 |
| **Directed DGF (short)** | `v2.3.1` harness | 299 s | 257,514 | 860.5 /s | 41.52% (3,807) | 0 / 0 |
| **Directed DGF (mode 1)** | `v2.3.1` harness | 1,746 s | 6,223,547 | 3,563.0 /s | 50.91% (4,668) | 0 / 8 |
| **Overnight 4-Core DGF** | `v2.3.1` harness | **28,800 s (8h)** | **236,686,643** | **8,218.9 /s** | **60.03% (5,518 / 9,192)** | **488 / 125** |

### Full crash triage (488 / 488 replayed)

All 488 raw crashes (`sig:04`, all from the `ubsan` worker; `0` ASan crashes across 161.4M ASan executions) were replayed against the standalone ASan+UBSan triage binary ([full triage log](evidence/asan/overnight_v2.3.1_triage_full.log), [overnight report](evidence/metrics/overnight_v2.3.1_report.md)):

| Error Class | Unique Sites | Replay Hits | Modules & Key Findings |
| :--- | :---: | :---: | :--- |
| **ASan Memory Corruption** | **0** | 0 | No Heap/Stack OOB, UAF, or SEGV observed in 8h |
| **UBSan Signed Integer Overflow** | **7** | 237 | `dwt.c` (`:1713`, `:1804`, `:1746`, `:1791`, `:1752`, `:468`, `:1650`) — real UB in inverse DWT lifting |
| **UBSan Null-Pointer Zero-Offset** | **7** | 712 | `tcd.c` (`:2227`, `:2245`) & `dwt.c` (`:2219`, `:1493`, `:2264`, `:1438`, `:1490`) — non-exploitable UB on empty tiles |
| **Timeouts / Hangs (>1s)** | — | 125 | Slow-decode / algorithmic complexity candidates across all 4 workers |

## Recorded v2.5.4 Baseline & CVE-2020-15389 Demo

| Experiment | Target | Recorded Observation | Evidence |
| :--- | :--- | :--- | :--- |
| Valid JP2 (`file9.jp2`) | `v2.5.4` | Exit `0`; 272 ms; 0 sanitizer errors | [milestone1_summary.json](evidence/metrics/milestone1_summary.json) |
| Malformed JP2 (truncated) | `v2.5.4` | Exit `1`; second-box type rejected; 0 sanitizer errors | [milestone1_corrupted_asan.log](evidence/asan/milestone1_corrupted_asan.log) |
| **CVE-2020-15389** | `v2.3.1` | **Heap-Use-After-Free** in `opj_image_destroy` (`image.c:95`) | [cve_2020_15389_reproduction.log](evidence/asan/cve_2020_15389_reproduction.log) |
| **CVE-2020-15389 (patched)** | `v2.5.4` | Clean rejection; 0 ASan errors | [cve_2020_15389_v254_patched.log](evidence/asan/cve_2020_15389_v254_patched.log) |

## Quick start

Requires **Docker** with Linux containers (`linux/amd64`).

```sh
git clone https://github.com/Supporter09/openjpeg-security-lab.git
cd openjpeg-security-lab

docker build --platform linux/amd64 -t openjpeg-sec-env -f docker/Dockerfile .

# 1. Fetch OpenJPEG v2.5.4, build with ASan/UBSan, and run baseline verification
./docker/run_in_docker.sh bash scripts/01_setup_and_fetch.sh
./docker/run_in_docker.sh bash scripts/02_build_asan.sh
./docker/run_in_docker.sh bash scripts/03_verify_milestone1.sh

# 2. Run static analysis, Radamsa, and CLI AFL++ baseline
./docker/run_in_docker.sh bash scripts/04_run_static_cppcheck.sh
./docker/run_in_docker.sh bash scripts/05_run_radamsa_baseline.sh
./docker/run_in_docker.sh bash scripts/06_build_and_run_afl.sh

# 3. Historical CVE-2020-15389 reproduction & 4-core directed fuzzing on v2.3.1
./docker/run_in_docker.sh bash -c 'git clone --depth 1 --branch v2.3.1 https://github.com/uclouvain/openjpeg.git target/openjpeg-v2.3.1'
./docker/run_in_docker.sh bash scripts/07_demo_cve_reproduction.sh
./docker/run_in_docker.sh bash scripts/09_overnight_multicore_dgf.sh v2.3.1 28800
```

## Repository map

```text
.
├── docker/       Container image (Ubuntu 22.04 amd64) and wrapper script
├── scripts/      Setup, build, CVE reproduction, and directed fuzzing campaigns (01–09)
├── fuzz/         Persistent-mode directed harness, LLVM allowlist, tiny seed generator
├── corpus/       JPEG 2000 dictionary (jp2.dict) and seed preparation notes
├── evidence/     Saved ASan/UBSan triage logs, static reports, and JSON/MD metrics
├── docs/         Threat model, conventions, and editable Draw.io diagrams + exports
└── report/       LaTeX source (main.tex), Tidal report style, and compiled main.pdf
```

## Build the report

```sh
cd report
make pdf
```

Uses XeLaTeX via `latexmk` (or Tectonic). Bundled font licenses are in [report/fonts/OFL.txt](report/fonts/OFL.txt).
