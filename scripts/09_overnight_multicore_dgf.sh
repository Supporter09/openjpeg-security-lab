#!/usr/bin/env bash
# ==============================================================================
# HUST IT4508E - Software Security
# Script 09: Overnight Multi-Core Static-Guided Directed Fuzzing (Plan B)
# ==============================================================================
# Launches 4 synchronized AFL++ persistent-mode workers sharing one corpus:
#   1. main   (-M main)          : ASan, Mode 1 (opj_set_decode_area), fast schedule
#   2. cmplog (-S cmplog -c ...) : ASan + CMPLOG, Mode auto, explore schedule
#   3. mopt   (-S mopt -L 0)     : ASan + MOpt mutator, Mode 1, rare schedule
#   4. ubsan  (-S ubsan)         : ASan + UBSan (abort on UB), Mode auto, coe schedule
#
# Usage:
#   ./docker/run_in_docker.sh bash scripts/09_overnight_multicore_dgf.sh [DURATION_SEC] [clean|resume]
#   Example (8 hours = 28800s on v2.3.1):
#     ./docker/run_in_docker.sh bash scripts/09_overnight_multicore_dgf.sh 28800 clean
#   Example (8 hours on v2.3.0):
#     ./docker/run_in_docker.sh env TARGET_TAG=v2.3.0 bash scripts/09_overnight_multicore_dgf.sh 28800 clean
# ==============================================================================

set -euo pipefail

WORKSPACE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET_TAG="${TARGET_TAG:-v2.3.1}"
DURATION="${1:-28800}"
RUN_MODE="${2:-clean}"

TARGET_DIR="${WORKSPACE_ROOT}/target/openjpeg-${TARGET_TAG}"
BUILD_BASE="${WORKSPACE_ROOT}/target/build-${TARGET_TAG}-overnight"
BUILD_ASAN="${BUILD_BASE}-asan"
BUILD_CMPLOG="${BUILD_BASE}-cmplog"
BUILD_UBSAN="${BUILD_BASE}-ubsan"
BUILD_TRIAGE="${BUILD_BASE}-triage"

HARNESS_SRC="${WORKSPACE_ROOT}/fuzz/directed_harness.c"
SEEDGEN_SRC="${WORKSPACE_ROOT}/fuzz/gen_tiny_seeds.c"
ALLOWLIST_FILE="${WORKSPACE_ROOT}/fuzz/afl_allowlist.txt"
DICT_FILE="${WORKSPACE_ROOT}/corpus/jp2.dict"

SEEDS_DIR="${WORKSPACE_ROOT}/corpus/overnight_seeds"
FINDINGS_DIR="${WORKSPACE_ROOT}/corpus/afl_overnight_${TARGET_TAG}_findings"
LOG_DIR="${WORKSPACE_ROOT}/evidence/logs/overnight_${TARGET_TAG}"
METRICS_DIR="${WORKSPACE_ROOT}/evidence/metrics"
ASAN_DIR="${WORKSPACE_ROOT}/evidence/asan"

mkdir -p "${WORKSPACE_ROOT}/target" "${BUILD_ASAN}" "${BUILD_CMPLOG}" "${BUILD_UBSAN}" \
         "${BUILD_TRIAGE}" "${SEEDS_DIR}" "${FINDINGS_DIR}" "${LOG_DIR}" "${METRICS_DIR}" "${ASAN_DIR}"

echo "======================================================================"
echo "  HUST IT4508E - Overnight Multi-Core Directed Fuzzing (Plan B)"
echo "  Target   : OpenJPEG ${TARGET_TAG}"
echo "  Duration : ${DURATION}s (~$((DURATION / 3600))h $(((DURATION % 3600) / 60))m)"
echo "  Mode     : ${RUN_MODE}"
echo "======================================================================"

echo "[*] Step 1: Ensuring OpenJPEG ${TARGET_TAG} source is present..."
if [ ! -d "${TARGET_DIR}/.git" ]; then
    git clone --depth 1 --branch "${TARGET_TAG}" https://github.com/uclouvain/openjpeg.git "${TARGET_DIR}"
else
    echo "[+] Source already exists at ${TARGET_DIR}"
fi

build_openjp2_static() {
    local bdir="$1"
    local compiler="$2"
    local cflags="$3"
    local label="$4"
    mkdir -p "${bdir}"
    cd "${bdir}"
    cmake "${TARGET_DIR}" \
        -DCMAKE_C_COMPILER="${compiler}" \
        -DCMAKE_BUILD_TYPE=RelWithDebInfo \
        -DBUILD_SHARED_LIBS=ON \
        -DBUILD_STATIC_LIBS=ON \
        -DBUILD_CODEC=OFF \
        -DBUILD_TESTING=OFF \
        -DCMAKE_C_FLAGS="${cflags}" \
        > "${LOG_DIR}/cmake_${label}.log" 2>&1
    make -j"$(nproc)" openjp2_static > "${LOG_DIR}/build_${label}.log" 2>&1 || \
        make -j"$(nproc)" openjp2 > "${LOG_DIR}/build_${label}.log" 2>&1
}

echo "[*] Step 2: Building 4 specialized harnesses (ASan, CMPLOG, ASan+UBSan, Standalone Triage)..."

# 2a. AFL++ ASan binary (for Main + MOpt)
(
    export CC=afl-clang-fast
    export AFL_USE_ASAN=1
    export AFL_LLVM_ALLOWLIST="${ALLOWLIST_FILE}"
    build_openjp2_static "${BUILD_ASAN}" "afl-clang-fast" "-O2 -g -fno-omit-frame-pointer" "afl_asan"
    afl-clang-fast -O2 -g -fno-omit-frame-pointer \
        -I"${TARGET_DIR}/src/lib/openjp2" -I"${BUILD_ASAN}/src/lib/openjp2" \
        "${HARNESS_SRC}" "${BUILD_ASAN}/bin/libopenjp2.a" -lm -lpthread \
        -o "${BUILD_ASAN}/directed_harness_asan"
)
echo "[+] Built ASan harness     : ${BUILD_ASAN}/directed_harness_asan"

# 2b. AFL++ CMPLOG binary (no ASan on CMPLOG binary per AFL++ best practice)
(
    export CC=afl-clang-fast
    export AFL_LLVM_CMPLOG=1
    export AFL_LLVM_ALLOWLIST="${ALLOWLIST_FILE}"
    build_openjp2_static "${BUILD_CMPLOG}" "afl-clang-fast" "-O2 -g -fno-omit-frame-pointer" "afl_cmplog"
    afl-clang-fast -O2 -g -fno-omit-frame-pointer \
        -I"${TARGET_DIR}/src/lib/openjp2" -I"${BUILD_CMPLOG}/src/lib/openjp2" \
        "${HARNESS_SRC}" "${BUILD_CMPLOG}/bin/libopenjp2.a" -lm -lpthread \
        -o "${BUILD_CMPLOG}/directed_harness_cmplog"
)
echo "[+] Built CMPLOG harness   : ${BUILD_CMPLOG}/directed_harness_cmplog"

# 2c. AFL++ ASan + UBSan binary (traps signed integer overflow, shift UB, etc.)
(
    export CC=afl-clang-fast
    export AFL_USE_ASAN=1
    export AFL_USE_UBSAN=1
    export AFL_LLVM_ALLOWLIST="${ALLOWLIST_FILE}"
    build_openjp2_static "${BUILD_UBSAN}" "afl-clang-fast" "-O2 -g -fno-omit-frame-pointer -fno-sanitize-recover=all" "afl_ubsan"
    afl-clang-fast -O2 -g -fno-omit-frame-pointer -fno-sanitize-recover=all \
        -I"${TARGET_DIR}/src/lib/openjp2" -I"${BUILD_UBSAN}/src/lib/openjp2" \
        "${HARNESS_SRC}" "${BUILD_UBSAN}/bin/libopenjp2.a" -lm -lpthread \
        -o "${BUILD_UBSAN}/directed_harness_ubsan"
)
echo "[+] Built ASan+UBSan binary: ${BUILD_UBSAN}/directed_harness_ubsan"

# 2d. Standalone Clang ASan+UBSan binary (for morning crash/hang triage & seed generation)
(
    build_openjp2_static "${BUILD_TRIAGE}" "clang" "-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer -g -O1" "triage"
    clang -fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer -g -O1 \
        -I"${TARGET_DIR}/src/lib/openjp2" -I"${BUILD_TRIAGE}/src/lib/openjp2" \
        "${HARNESS_SRC}" "${BUILD_TRIAGE}/bin/libopenjp2.a" -lm -lpthread \
        -o "${BUILD_TRIAGE}/directed_harness_triage"
    clang -fsanitize=address,undefined -O1 \
        -I"${TARGET_DIR}/src/lib/openjp2" -I"${BUILD_TRIAGE}/src/lib/openjp2" \
        "${SEEDGEN_SRC}" "${BUILD_TRIAGE}/bin/libopenjp2.a" -lm -lpthread \
        -o "${BUILD_TRIAGE}/gen_tiny_seeds"
)
echo "[+] Built Triage binary    : ${BUILD_TRIAGE}/directed_harness_triage"

echo "[*] Step 3: Generating compact, structurally diverse valid seeds (< 2 KB)..."
rm -f "${SEEDS_DIR}"/tiny_*.j2k "${SEEDS_DIR}"/tiny_*.jp2
"${BUILD_TRIAGE}/gen_tiny_seeds" "${SEEDS_DIR}"
echo "[+] Seed corpus ready in ${SEEDS_DIR}:"
ls -lh "${SEEDS_DIR}"

echo "[*] Step 4: Preparing synchronized 4-core AFL++ workspace..."
INPUT_ARG="-i ${SEEDS_DIR}"
if [ "${RUN_MODE}" = "resume" ] && [ -d "${FINDINGS_DIR}/main/queue" ]; then
    echo "[*] Resuming existing 4-core campaign in ${FINDINGS_DIR}..."
    INPUT_ARG="-i -"
else
    echo "[*] Starting clean 4-core campaign in ${FINDINGS_DIR}..."
    rm -rf "${FINDINGS_DIR:?}"/*
fi

DICT_ARG=""
if [ -f "${DICT_FILE}" ]; then
    DICT_ARG="-x ${DICT_FILE}"
fi

export AFL_SKIP_CPUFREQ=1
export AFL_I_DONT_CARE_ABOUT_MISSING_CRASHES=1
export AFL_NO_AFFINITY=1
export AFL_NO_UI=1
export AFL_FINAL_SYNC=1
export ASAN_OPTIONS="abort_on_error=1:symbolize=0:detect_leaks=0:allocator_may_return_null=1"
export UBSAN_OPTIONS="abort_on_error=1:print_stacktrace=1:halt_on_error=1"

PIDS=()
cleanup() {
    echo ""
    echo "[*] Stopping AFL++ workers gracefully..."
    for pid in "${PIDS[@]:-}"; do
        kill -INT "${pid}" 2>/dev/null || true
    done
    sleep 2
    for pid in "${PIDS[@]:-}"; do
        kill -TERM "${pid}" 2>/dev/null || true
    done
    wait 2>/dev/null || true
}
trap cleanup INT TERM

echo "[*] Launching 4 synchronized AFL++ workers for ${DURATION}s..."

# Core 1: Main (ASan, Mode 1 ROI opj_set_decode_area, fast schedule)
FUZZ_MODE=1 timeout -s INT "${DURATION}" afl-fuzz \
    ${INPUT_ARG} -o "${FINDINGS_DIR}" -M main ${DICT_ARG} -p fast -m none -t 1000+ \
    -- "${BUILD_ASAN}/directed_harness_asan" \
    > "${LOG_DIR}/worker_main.log" 2>&1 &
PIDS+=($!)

sleep 2

# Core 2: CMPLOG (ASan + CMPLOG binary, Mode auto, explore schedule)
FUZZ_MODE=auto timeout -s INT "${DURATION}" afl-fuzz \
    ${INPUT_ARG} -o "${FINDINGS_DIR}" -S cmplog ${DICT_ARG} -p explore -m none -t 1000+ \
    -c "${BUILD_CMPLOG}/directed_harness_cmplog" \
    -- "${BUILD_ASAN}/directed_harness_asan" \
    > "${LOG_DIR}/worker_cmplog.log" 2>&1 &
PIDS+=($!)

# Core 3: MOpt (ASan + MOpt mutator, Mode 1 ROI, rare schedule)
FUZZ_MODE=1 timeout -s INT "${DURATION}" afl-fuzz \
    ${INPUT_ARG} -o "${FINDINGS_DIR}" -S mopt ${DICT_ARG} -L 0 -p rare -m none -t 1000+ \
    -- "${BUILD_ASAN}/directed_harness_asan" \
    > "${LOG_DIR}/worker_mopt.log" 2>&1 &
PIDS+=($!)

# Core 4: UBSan + ASan (Mode auto, coe schedule, traps integer/shift UB)
FUZZ_MODE=auto timeout -s INT "${DURATION}" afl-fuzz \
    ${INPUT_ARG} -o "${FINDINGS_DIR}" -S ubsan ${DICT_ARG} -p coe -m none -t 1000+ \
    -- "${BUILD_UBSAN}/directed_harness_ubsan" \
    > "${LOG_DIR}/worker_ubsan.log" 2>&1 &
PIDS+=($!)

echo "[+] 4 AFL++ workers launched (PIDs: ${PIDS[*]})."
echo "[*] Monitoring progress every 5 minutes until completion (${DURATION}s)..."

START_TS=$(date +%s)
LAST_REPORT_TS=${START_TS}
while true; do
    ALIVE=0
    for pid in "${PIDS[@]}"; do
        if kill -0 "${pid}" 2>/dev/null; then
            ALIVE=$((ALIVE + 1))
        fi
    done
    if [ "${ALIVE}" -eq 0 ]; then
        break
    fi
    sleep 15 &
    SLEEP_PID=$!
    wait "${SLEEP_PID}" 2>/dev/null || break
    NOW_TS=$(date +%s)
    if [ $((NOW_TS - LAST_REPORT_TS)) -ge 300 ]; then
        LAST_REPORT_TS=${NOW_TS}
        ELAPSED=$((NOW_TS - START_TS))
        echo "---- Progress @ ${ELAPSED}s / ${DURATION}s (Active workers: ${ALIVE}) ----"
        afl-whatsup -s "${FINDINGS_DIR}" 2>/dev/null || true
    fi
done

wait 2>/dev/null || true
echo ""
echo "[*] Step 5: Generating Morning Evidence Summary & Crash/Hang Triage..."

SUMMARY_JSON="${METRICS_DIR}/overnight_${TARGET_TAG}_summary.json"
SUMMARY_MD="${METRICS_DIR}/overnight_${TARGET_TAG}_report.md"
TRIAGE_LOG="${ASAN_DIR}/overnight_${TARGET_TAG}_triage.log"

python3 - "${FINDINGS_DIR}" "${TARGET_TAG}" "${SUMMARY_JSON}" "${SUMMARY_MD}" <<'PYEOF'
import json, os, sys
from pathlib import Path

findings = Path(sys.argv[1])
tag = sys.argv[2]
out_json = Path(sys.argv[3])
out_md = Path(sys.argv[4])

workers = ["main", "cmplog", "mopt", "ubsan"]
data = {"target_tag": tag, "workers": {}, "totals": {
    "execs_done": 0, "execs_per_sec": 0.0, "saved_crashes": 0, "saved_hangs": 0,
    "max_bitmap_cvg": 0.0, "max_edges_found": 0, "total_edges": 0, "max_cycles_done": 0
}}

for w in workers:
    sf = findings / w / "fuzzer_stats"
    if not sf.exists():
        continue
    st = {}
    for line in sf.read_text().splitlines():
        if ":" in line:
            k, v = line.split(":", 1)
            st[k.strip()] = v.strip()
    data["workers"][w] = st
    data["totals"]["execs_done"] += int(st.get("execs_done", 0))
    data["totals"]["execs_per_sec"] += float(st.get("execs_per_sec", 0.0))
    data["totals"]["saved_crashes"] += int(st.get("saved_crashes", 0))
    data["totals"]["saved_hangs"] += int(st.get("saved_hangs", 0))
    cvg = float(st.get("bitmap_cvg", "0").rstrip("%") or 0)
    data["totals"]["max_bitmap_cvg"] = max(data["totals"]["max_bitmap_cvg"], cvg)
    data["totals"]["max_edges_found"] = max(data["totals"]["max_edges_found"], int(st.get("edges_found", 0)))
    data["totals"]["total_edges"] = max(data["totals"]["total_edges"], int(st.get("total_edges", 0)))
    data["totals"]["max_cycles_done"] = max(data["totals"]["max_cycles_done"], int(st.get("cycles_done", 0)))

out_json.write_text(json.dumps(data, indent=2))

lines = [
    f"# Overnight Multi-Core Directed Fuzzing Report (OpenJPEG {tag})",
    "",
    "## Aggregate Totals",
    f"- **Total executions:** {data['totals']['execs_done']:,}",
    f"- **Combined throughput:** {data['totals']['execs_per_sec']:,.2f} exec/s",
    f"- **Peak edge coverage:** {data['totals']['max_edges_found']} / {data['totals']['total_edges']} ({data['totals']['max_bitmap_cvg']:.2f}%)",
    f"- **Max cycles completed:** {data['totals']['max_cycles_done']}",
    f"- **Total saved crashes (raw):** {data['totals']['saved_crashes']}",
    f"- **Total saved hangs (raw):** {data['totals']['saved_hangs']}",
    "",
    "## Per-Worker Breakdown",
    "| Worker | Execs Done | Execs/s | Corpus | Edges Found | Coverage | Cycles | Crashes | Hangs |",
    "| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |",
]
for w, st in data["workers"].items():
    lines.append(
        f"| `{w}` | {int(st.get('execs_done', 0)):,} | {st.get('execs_per_sec', '0')} | "
        f"{st.get('corpus_count', '0')} | {st.get('edges_found', '0')} | {st.get('bitmap_cvg', '0%')} | "
        f"{st.get('cycles_done', '0')} | {st.get('saved_crashes', '0')} | {st.get('saved_hangs', '0')} |"
    )

out_md.write_text("\n".join(lines) + "\n")
print("\n".join(lines))
PYEOF

# Automated triage of unique crashes across all 4 workers
: > "${TRIAGE_LOG}"
export ASAN_OPTIONS="symbolize=1:detect_leaks=0:allocator_may_return_null=1"
export UBSAN_OPTIONS="print_stacktrace=1:halt_on_error=1"

CRASH_FILES=$(find "${FINDINGS_DIR}" -path "*/crashes/id:*" -type f 2>/dev/null | head -n 40 || true)
if [ -n "${CRASH_FILES}" ]; then
    echo "[*] Triaging saved crashes with standalone ASan+UBSan binary -> ${TRIAGE_LOG}"
    while IFS= read -r cfile; do
        [ -z "${cfile}" ] && continue
        echo "======================================================================" >> "${TRIAGE_LOG}"
        echo "CRASH FILE: ${cfile}" >> "${TRIAGE_LOG}"
        echo "======================================================================" >> "${TRIAGE_LOG}"
        # Test under both Mode 1 and Mode auto to capture exact trigger stack trace
        FUZZ_MODE=1 timeout 5 "${BUILD_TRIAGE}/directed_harness_triage" "${cfile}" >> "${TRIAGE_LOG}" 2>&1 || true
        FUZZ_MODE=auto timeout 5 "${BUILD_TRIAGE}/directed_harness_triage" "${cfile}" >> "${TRIAGE_LOG}" 2>&1 || true
    done <<< "${CRASH_FILES}"
    echo "[+] Crash triage summary (deduplicated signatures):"
    grep -E "(SUMMARY: AddressSanitizer:|runtime error:)" "${TRIAGE_LOG}" | sort | uniq -c | sort -rn | head -n 20 || true
else
    echo "[*] No crash files found to triage."
fi

echo ""
echo "[+] Evidence saved:"
echo "    - JSON metrics : ${SUMMARY_JSON}"
echo "    - MD report    : ${SUMMARY_MD}"
echo "    - Triage log   : ${TRIAGE_LOG}"
echo "    - Worker logs  : ${LOG_DIR}/"
