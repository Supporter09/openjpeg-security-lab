#!/usr/bin/env bash
set -euo pipefail

WORKSPACE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET_DIR="${WORKSPACE_ROOT}/target/openjpeg"
BUILD_DIR="${WORKSPACE_ROOT}/target/build-afl"
SEEDS_DIR="${WORKSPACE_ROOT}/corpus/afl_seeds"
FINDINGS_DIR="${WORKSPACE_ROOT}/corpus/afl_findings"
LOG_DIR="${WORKSPACE_ROOT}/evidence/logs"
METRICS_DIR="${WORKSPACE_ROOT}/evidence/metrics"

mkdir -p "${BUILD_DIR}" "${FINDINGS_DIR}" "${LOG_DIR}" "${METRICS_DIR}"

if [ ! -f "${TARGET_DIR}/CMakeLists.txt" ]; then
    echo "[!] Target source not found. Run 01_setup_and_fetch.sh first." >&2
    exit 1
fi

echo "[*] Step 1: Building OpenJPEG with AFL++ instrumentation..."
cd "${BUILD_DIR}"
export CC=afl-clang-fast
export CXX=afl-clang-fast++
export AFL_USE_ASAN=1

cmake "${TARGET_DIR}" \
    -DCMAKE_C_COMPILER=afl-clang-fast \
    -DCMAKE_CXX_COMPILER=afl-clang-fast++ \
    -DCMAKE_BUILD_TYPE=Release \
    -DBUILD_CODEC=ON \
    -DBUILD_TESTING=OFF \
    -DCMAKE_C_FLAGS="-O2 -fno-omit-frame-pointer" \
    2>&1 | tee "${LOG_DIR}/cmake_afl.log"

make -j"$(nproc)" 2>&1 | tee "${LOG_DIR}/build_afl.log"

AFL_BIN="${BUILD_DIR}/bin/opj_decompress"
echo "[+] AFL++ instrumented binary created at ${AFL_BIN}"

# Fuzzing runner mode
if [ "${1:-}" = "fuzz" ]; then
    DURATION="${2:-60}"
    MODE="${3:-clean}"
    DICT_FILE="${WORKSPACE_ROOT}/corpus/jp2.dict"
    DICT_ARG=""
    if [ -f "${DICT_FILE}" ]; then
        DICT_ARG="-x ${DICT_FILE}"
        echo "[*] Using JPEG 2000 dictionary at ${DICT_FILE}"
    fi

    export AFL_SKIP_CPUFREQ=1
    export AFL_I_DONT_CARE_ABOUT_MISSING_CRASHES=1
    export AFL_NO_AFFINITY=1
    export AFL_NO_UI=1

    INPUT_ARG="-i ${SEEDS_DIR}"
    if [ "${MODE}" = "resume" ] && [ -d "${FINDINGS_DIR}/default/queue" ]; then
        echo "[*] Resuming fuzzing session from ${FINDINGS_DIR}..."
        INPUT_ARG="-i -"
    else
        echo "[*] Starting clean fuzzing session on ${SEEDS_DIR}..."
        rm -rf "${FINDINGS_DIR:?}"/*
    fi

    echo "[*] Launching AFL++ fuzzer for ${DURATION} seconds..."
    timeout "${DURATION}" afl-fuzz ${INPUT_ARG} -o "${FINDINGS_DIR}" ${DICT_ARG} -m none -t 1000+ -- "${AFL_BIN}" -i @@ -o /tmp/afl_out.pgm > "${LOG_DIR}/afl_run.log" 2>&1 || true
    echo "[+] AFL++ campaign session ended. Findings in ${FINDINGS_DIR}"
    STATS_FILE="${FINDINGS_DIR}/default/fuzzer_stats"
    if [ -f "${STATS_FILE}" ]; then
        echo "[*] Processing AFL++ fuzzer stats..."
        cat "${STATS_FILE}"
        python3 -c "
import json
stats = {}
with open('${STATS_FILE}') as f:
    for line in f:
        if ':' in line:
            k, v = line.split(':', 1)
            stats[k.strip()] = v.strip()
with open('${METRICS_DIR}/afl_metrics.json', 'w') as out:
    json.dump(stats, out, indent=2)
print('[+] AFL++ metrics written to ${METRICS_DIR}/afl_metrics.json')
"
    else
        echo "[!] No fuzzer_stats file found at ${STATS_FILE}"
    fi
fi
