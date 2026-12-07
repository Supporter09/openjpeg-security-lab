#!/usr/bin/env bash
# ==============================================================================
# HUST IT4508E - Software Security
# Script 08: Directed Fuzzing Harness Build & Campaign (OpenJPEG v2.3.1 default)
# ==============================================================================
# Usage:
#   Build only:
#     ./docker/run_in_docker.sh bash scripts/08_build_and_run_directed_fuzz.sh
#   Build + Fuzz for 300s (clean):
#     ./docker/run_in_docker.sh bash scripts/08_build_and_run_directed_fuzz.sh fuzz 300 clean
#   Build + Fuzz targeting ONLY opj_set_decode_area() (CVE-2020-6851 / CVE-2020-8112):
#     ./docker/run_in_docker.sh env FUZZ_MODE=1 bash scripts/08_build_and_run_directed_fuzz.sh fuzz 300 clean
#   Target a different historical version (e.g., v2.3.0):
#     ./docker/run_in_docker.sh env TARGET_TAG=v2.3.0 bash scripts/08_build_and_run_directed_fuzz.sh fuzz 300 clean
# ==============================================================================

set -euo pipefail

WORKSPACE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET_TAG="${TARGET_TAG:-v2.3.1}"
TARGET_DIR="${WORKSPACE_ROOT}/target/openjpeg-${TARGET_TAG}"
BUILD_AFL_DIR="${WORKSPACE_ROOT}/target/build-${TARGET_TAG}-directed-afl"
BUILD_ASAN_DIR="${WORKSPACE_ROOT}/target/build-${TARGET_TAG}-directed-asan"
HARNESS_SRC="${WORKSPACE_ROOT}/fuzz/directed_harness.c"
SEEDGEN_SRC="${WORKSPACE_ROOT}/fuzz/gen_tiny_seeds.c"
ALLOWLIST_FILE="${WORKSPACE_ROOT}/fuzz/afl_allowlist.txt"
MODE_TAG="${FUZZ_MODE:-auto}"
SEEDS_DIR="${WORKSPACE_ROOT}/corpus/directed_seeds"
FINDINGS_DIR="${WORKSPACE_ROOT}/corpus/afl_directed_${TARGET_TAG}_mode_${MODE_TAG}_findings"
LOG_DIR="${WORKSPACE_ROOT}/evidence/logs"
METRICS_DIR="${WORKSPACE_ROOT}/evidence/metrics"

mkdir -p "${WORKSPACE_ROOT}/target" "${BUILD_AFL_DIR}" "${BUILD_ASAN_DIR}" \
         "${SEEDS_DIR}" "${FINDINGS_DIR}" "${LOG_DIR}" "${METRICS_DIR}"

echo "[*] Step 1: Ensuring OpenJPEG ${TARGET_TAG} source is present..."
if [ ! -d "${TARGET_DIR}/.git" ]; then
    git clone --depth 1 --branch "${TARGET_TAG}" https://github.com/uclouvain/openjpeg.git "${TARGET_DIR}"
else
    echo "[+] Source already exists at ${TARGET_DIR}"
fi

echo "[*] Step 2: Building static libopenjp2 (${TARGET_TAG}) with AFL++ Directed Instrumentation + ASan..."
cd "${BUILD_AFL_DIR}"
export CC=afl-clang-fast
export CXX=afl-clang-fast++
export AFL_USE_ASAN=1
export AFL_LLVM_ALLOWLIST="${ALLOWLIST_FILE}"

cmake "${TARGET_DIR}" \
    -DCMAKE_C_COMPILER=afl-clang-fast \
    -DCMAKE_BUILD_TYPE=RelWithDebInfo \
    -DBUILD_SHARED_LIBS=ON \
    -DBUILD_STATIC_LIBS=ON \
    -DBUILD_CODEC=OFF \
    -DBUILD_TESTING=OFF \
    -DCMAKE_C_FLAGS="-O2 -g -fno-omit-frame-pointer" \
    2>&1 | tee "${LOG_DIR}/cmake_directed_afl_${TARGET_TAG}.log"

# v2.3.0+ exposes openjp2_static when BUILD_STATIC_LIBS=ON; fallback to openjp2 if needed
make -j"$(nproc)" openjp2_static 2>&1 | tee "${LOG_DIR}/build_directed_afl_${TARGET_TAG}.log" || \
    make -j"$(nproc)" openjp2 2>&1 | tee "${LOG_DIR}/build_directed_afl_${TARGET_TAG}.log"

# Compile the AFL++ persistent-mode harness against static libopenjp2.a
AFL_HARNESS_BIN="${BUILD_AFL_DIR}/directed_harness_afl"
afl-clang-fast -O2 -g -fno-omit-frame-pointer \
    -I"${TARGET_DIR}/src/lib/openjp2" \
    -I"${BUILD_AFL_DIR}/src/lib/openjp2" \
    "${HARNESS_SRC}" \
    "${BUILD_AFL_DIR}/bin/libopenjp2.a" \
    -lm -lpthread \
    -o "${AFL_HARNESS_BIN}"

echo "[+] Built AFL++ directed harness: ${AFL_HARNESS_BIN}"

echo "[*] Step 3: Building standalone ASan+UBSan replay binary (for crash triage)..."
unset AFL_USE_ASAN AFL_LLVM_ALLOWLIST
cd "${BUILD_ASAN_DIR}"
cmake "${TARGET_DIR}" \
    -DCMAKE_C_COMPILER=clang \
    -DCMAKE_BUILD_TYPE=Debug \
    -DBUILD_SHARED_LIBS=ON \
    -DBUILD_STATIC_LIBS=ON \
    -DBUILD_CODEC=OFF \
    -DBUILD_TESTING=OFF \
    -DCMAKE_C_FLAGS="-fsanitize=address,undefined -fno-omit-frame-pointer -g -O1" \
    2>&1 | tee "${LOG_DIR}/cmake_directed_asan_${TARGET_TAG}.log"

make -j"$(nproc)" openjp2_static 2>&1 | tee "${LOG_DIR}/build_directed_asan_${TARGET_TAG}.log" || \
    make -j"$(nproc)" openjp2 2>&1 | tee "${LOG_DIR}/build_directed_asan_${TARGET_TAG}.log"

ASAN_HARNESS_BIN="${BUILD_ASAN_DIR}/directed_harness_asan"
clang -fsanitize=address,undefined -fno-omit-frame-pointer -g -O1 \
    -I"${TARGET_DIR}/src/lib/openjp2" \
    -I"${BUILD_ASAN_DIR}/src/lib/openjp2" \
    "${HARNESS_SRC}" \
    "${BUILD_ASAN_DIR}/bin/libopenjp2.a" \
    -lm -lpthread \
    -o "${ASAN_HARNESS_BIN}"

echo "[+] Built standalone ASan/UBSan replay harness: ${ASAN_HARNESS_BIN}"

echo "[*] Step 4: Preparing compact valid JP2 + J2K seed corpus (< 1 KB synthetic + small conformance)..."
SEEDGEN_BIN="${BUILD_ASAN_DIR}/gen_tiny_seeds"
clang -O1 -I"${TARGET_DIR}/src/lib/openjp2" -I"${BUILD_ASAN_DIR}/src/lib/openjp2" \
    "${SEEDGEN_SRC}" "${BUILD_ASAN_DIR}/bin/libopenjp2.a" -fsanitize=address,undefined -lm -lpthread \
    -o "${SEEDGEN_BIN}"
"${SEEDGEN_BIN}" "${SEEDS_DIR}"

# Keep only compact seeds (remove oversized >150KB files if synthetic tiny seeds were generated)
if [ -f "${SEEDS_DIR}/tiny_gray_8x8.j2k" ]; then
    find "${SEEDS_DIR}" -maxdepth 1 -name "file*.jp2" -size +200k -delete || true
fi
if [ -d "${WORKSPACE_ROOT}/corpus/seeds" ] && [ -f "${WORKSPACE_ROOT}/corpus/seeds/file8.jp2" ]; then
    cp -n "${WORKSPACE_ROOT}/corpus/seeds/file8.jp2" "${SEEDS_DIR}/" || true
fi

SEED_COUNT=$(ls -1 "${SEEDS_DIR}" 2>/dev/null | wc -l || echo 0)
if [ "${SEED_COUNT}" -eq 0 ]; then
    echo "[!] No seeds found in ${SEEDS_DIR}." >&2
    exit 1
fi
echo "[+] Directed seed corpus ready (${SEED_COUNT} compact files in ${SEEDS_DIR}):"
ls -lh "${SEEDS_DIR}"

# Fuzzing runner mode
if [ "${1:-}" = "fuzz" ]; then
    DURATION="${2:-300}"
    MODE="${3:-clean}"
    DICT_FILE="${WORKSPACE_ROOT}/corpus/jp2.dict"
    DICT_ARG=""
    if [ -f "${DICT_FILE}" ]; then
        DICT_ARG="-x ${DICT_FILE}"
    fi

    export AFL_SKIP_CPUFREQ=1
    export AFL_I_DONT_CARE_ABOUT_MISSING_CRASHES=1
    export AFL_NO_AFFINITY=1
    export AFL_NO_UI=1
    export ASAN_OPTIONS="abort_on_error=1:symbolize=0:detect_leaks=0:allocator_may_return_null=1"

    INPUT_ARG="-i ${SEEDS_DIR}"
    if [ "${MODE}" = "resume" ] && [ -d "${FINDINGS_DIR}/default/queue" ]; then
        echo "[*] Resuming directed fuzzing session from ${FINDINGS_DIR}..."
        INPUT_ARG="-i -"
    else
        echo "[*] Starting clean directed fuzzing session on OpenJPEG ${TARGET_TAG}..."
        rm -rf "${FINDINGS_DIR:?}"/*
    fi

    echo "[*] Launching AFL++ persistent-mode directed fuzzer for ${DURATION}s (TARGET=${TARGET_TAG}, FUZZ_MODE=${MODE_TAG})..."
    timeout "${DURATION}" afl-fuzz ${INPUT_ARG} -o "${FINDINGS_DIR}" ${DICT_ARG} \
        -m none -t 1000+ -- "${AFL_HARNESS_BIN}" \
        > "${LOG_DIR}/afl_directed_${TARGET_TAG}_mode_${MODE_TAG}.log" 2>&1 || true

    STATS_FILE="${FINDINGS_DIR}/default/fuzzer_stats"
    METRICS_OUT="${METRICS_DIR}/afl_directed_${TARGET_TAG}_mode_${MODE_TAG}_metrics.json"
    if [ -f "${STATS_FILE}" ]; then
        echo "[+] AFL++ directed campaign finished. Summary:"
        cat "${STATS_FILE}"
        python3 -c "
import json
stats = {}
with open('${STATS_FILE}') as f:
    for line in f:
        if ':' in line:
            k, v = line.split(':', 1)
            stats[k.strip()] = v.strip()
with open('${METRICS_OUT}', 'w') as out:
    json.dump(stats, out, indent=2)
print('[+] Metrics saved to ${METRICS_OUT}')
"
    else
        echo "[!] No fuzzer_stats found. Inspect ${LOG_DIR}/afl_directed_${TARGET_TAG}_mode_${MODE_TAG}.log"
    fi

    CRASH_DIR="${FINDINGS_DIR}/default/crashes"
    if [ -d "${CRASH_DIR}" ]; then
        CRASH_COUNT=$(find "${CRASH_DIR}" -maxdepth 1 -type f ! -name "README.txt" | wc -l)
        echo "[*] Saved unique crashes: ${CRASH_COUNT}"
        if [ "${CRASH_COUNT}" -gt 0 ]; then
            echo "[*] Replaying first 3 crashes with ASan+UBSan for stack trace triage..."
            find "${CRASH_DIR}" -maxdepth 1 -type f ! -name "README.txt" | head -n 3 | while read -r cfile; do
                echo "--- Crash: $(basename "${cfile}") ---"
                "${ASAN_HARNESS_BIN}" "${cfile}" 2>&1 | head -n 35 || true
            done
        fi
    fi
fi
