# SoftSec Project Rules & Operational Guidelines

## 1. Experimental Rules (The Golden Rules)

1. **Strict Container Isolation**:
   - Never run fuzzing, ASan builds, or benchmark experiments directly on the host OS.
   - All executions must occur inside the `openjpeg-sec-env` container (`linux/amd64` Ubuntu 22.04 LTS).
   - This ensures absolute parity across all team members' laptops regardless of whether they run macOS (Intel/M-series), Windows (WSL2), or native Linux.

2. **The "Single Variable" Comparison Principle**:
   - When evaluating **Cppcheck vs. Radamsa vs. AFL++**, keep all other parameters constant:
     - Target Git Commit / Version: Fixed to `v2.5.4` (`8314119b`).
     - Initial Seed Corpus: Identical 5–10 valid seed files from `corpus/seeds/`.
     - Host Resources: Fixed number of CPU cores and RAM allocation in Docker.
     - Testing Time Budget: Identical wall-clock or execution-count thresholds.
     - Detection Instrumentation: AddressSanitizer (ASan) + UBSan enabled.

3. **Evidence Archival Protocol**:
   - Any observed crash, sanitization error, or benchmark milestone must immediately produce an artifact in `evidence/`.
   - Never delete old logs; append timestamps: `evidence/logs/radamsa_run_YYYYMMDD_HHMM.log`.
   - Record SHA-256 digests for any file that caused an error.

---

## 2. Evidence Naming & Organization

- `evidence/logs/`:
  - `milestone1_verify.log` - Full output of Milestone 1 verification script.
  - `build_asan.log` - CMake and Clang compilation log.
- `evidence/asan/`:
  - `<crashtype>_<hash>.log` - Full AddressSanitizer crash trace with stack frames.
- `evidence/static_analysis/`:
  - `cppcheck_report.xml` - Machine-readable Cppcheck finding output.
  - `cppcheck_summary.txt` - Human-readable classified findings.
- `evidence/metrics/`:
  - `fuzzing_comparison.csv` - Side-by-side metrics: execs/sec, paths explored, unique crashes, triage status.

---

## 3. Team Presentation & Reporting Criteria

Per `Projects-20261.pdf` and course requirements:
1. **Report**: Rigorous academic write-up in LaTeX explaining:
   - Target selection & architectural attack surface.
   - Comparative methodology (Static vs. Mutation vs. Coverage-guided).
   - Detailed experimental findings with root-cause code analysis.
   - Discussion of pros/cons, false-positive rates, and mitigation recommendations.
2. **Slides**: Concise presentation for the final checkpoint (Nov 30) and final defense (Dec 14/21). Each member must present their assigned area.
3. **Source Code**: Fully reproducible repository with scripts allowing anyone to run `docker build` and replicate all reported results.
