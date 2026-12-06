# OpenJPEG Security Lab

[![DevSecOps CI](https://github.com/Supporter09/openjpeg-security-lab/actions/workflows/ci.yml/badge.svg)](https://github.com/Supporter09/openjpeg-security-lab/actions/workflows/ci.yml)

![OpenJPEG Security Lab workflow](docs/assets/security-lab.svg)

**Static analysis, fuzzing and sanitizer-based validation for [OpenJPEG](https://github.com/uclouvain/openjpeg).**

A software security project for HUST IT4508E. The lab targets the `opj_decompress`
CLI and keeps builds and experiments inside an **Ubuntu 22.04 / linux-amd64**
container. Scripts, recorded evidence and a concise research report live together.

[Read the report](report/main.pdf) · [Experiment scripts](scripts/) · [Evidence](evidence/) · [Threat model](docs/threat_model.md)

## What is inside

| Component | Purpose |
| --- | --- |
| **Cppcheck** | Source-level diagnostics and candidates for manual review |
| **Radamsa** | Mutation-based testing of valid JP2 seeds |
| **AFL++** | Coverage-guided fuzzing with a JPEG 2000 dictionary |
| **ASan / UBSan** | Runtime instrumentation for the baseline build |
| **Historical regression demo** | Separate OpenJPEG v2.3.1 versus v2.5.4 experiment |
| **LaTeX report** | Methods, observations and limitations using the Tidal report profile |

The container also includes Clang Static Analyzer and Valgrind. Additional
artifacts for the historical target are kept separate from the v2.5.4 baseline.

## Quick start

Requires **Docker** with Linux containers. Apple Silicon uses `linux/amd64`
emulation; timings depend on host resources and should not be compared across hosts.

```sh
git clone https://github.com/Supporter09/openjpeg-security-lab.git
cd openjpeg-security-lab

docker build --platform linux/amd64 -t openjpeg-sec-env -f docker/Dockerfile .

# Fetch OpenJPEG v2.5.4 and the upstream seed corpus.
./docker/run_in_docker.sh bash scripts/01_setup_and_fetch.sh

# Build with sanitizers, then check valid decoding and malformed-input rejection.
./docker/run_in_docker.sh bash scripts/02_build_asan.sh
./docker/run_in_docker.sh bash scripts/03_verify_milestone1.sh
```

Run analysis campaigns:

```sh
./docker/run_in_docker.sh bash scripts/04_run_static_cppcheck.sh
./docker/run_in_docker.sh bash scripts/05_run_radamsa_baseline.sh

# Prepare compact seeds before starting AFL++.
mkdir -p corpus/afl_seeds
cp corpus/seeds/file{3,4,8,9}.jp2 corpus/afl_seeds/
./docker/run_in_docker.sh bash scripts/06_build_and_run_afl.sh
```

The scripts write to `evidence/` and `corpus/`. A new run can replace saved
artifacts; keep a copy when retaining a particular campaign. See each script
for its default duration, iteration count and resume options.

## Recorded baseline

These are saved observations for **v2.5.4**, not a tool ranking:

| Experiment | Recorded observation |
| --- | --- |
| Valid JP2 | Exit 0; 272 ms; no reported sanitizer error |
| Malformed JP2 | Exit 1; second-box type rejected; no reported sanitizer error |
| Radamsa | 200 inputs / 92 s; 184 rejections and 16 decodes; 0 reported sanitizer violations |
| AFL++ | 10,353 executions / 369 s; 469 new queue inputs; 0 saved crashes or hangs |

Sources: [baseline](evidence/metrics/milestone1_summary.json),
[Radamsa](evidence/metrics/radamsa_metrics.json),
[AFL++](evidence/metrics/afl_metrics.json).

**Different budgets and seed configurations prevent a fair effectiveness ranking.**
No observed crash does not establish safety. Cppcheck diagnostics are candidates,
not confirmed vulnerabilities; its aggregate counts still need reconciliation.
See the [report review](report/EDITORIAL-REVIEW.md) for source limitations.

## Historical regression demo

The optional demo uses a separate **v2.3.1** checkout alongside the v2.5.4 build.
Prepare the baseline above first, then:

```sh
./docker/run_in_docker.sh bash -c 'git clone --depth 1 --branch v2.3.1 https://github.com/uclouvain/openjpeg.git target/openjpeg-v2.3.1'
./docker/run_in_docker.sh bash scripts/07_demo_cve_reproduction.sh
```

Recorded outputs are in [evidence/asan](evidence/asan/). This is a historical
regression exercise; it is not a claim of a new vulnerability in v2.5.4.

## Repository map

```text
.
├── docker/       Container image and execution wrapper
├── scripts/      Setup, build, verification and analysis campaigns
├── corpus/       Dictionary and seed preparation notes
├── evidence/     Saved outputs and structured metrics
├── docs/         Threat model, project conventions and diagram
└── report/       LaTeX source, PDF and editorial review
```

Downloaded targets, build products, generated fuzz queues and course reference
documents stay local and are excluded from Git. Seed assets come from
[openjpeg-data](https://github.com/uclouvain/openjpeg-data); their original terms apply.

## Build the report

```sh
cd report
make pdf
```

Use XeLaTeX with `latexmk`, or Tectonic. For Overleaf, upload `main.tex`,
`tidal-report.sty`, `tidal-code.sty` and `fonts/`, then select XeLaTeX.
The [report README](report/README.md) describes the reusable code components.

## Evidence and next work

Keep target versions, input hashes, commands, exit codes and raw logs with each
campaign. Validate static candidates and replay crashes before classifying them.
The next comparison should use matched seeds, budgets and resource limits,
repeat runs, and a common coverage measurement.

OpenJPEG, bundled fonts and third-party tools retain their respective licenses.
The font license is included in [report/fonts/OFL.txt](report/fonts/OFL.txt).
