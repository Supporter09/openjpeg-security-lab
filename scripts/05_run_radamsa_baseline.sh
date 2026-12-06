#!/usr/bin/env bash
set -euo pipefail

WORKSPACE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="${WORKSPACE_ROOT}/target/build-asan/bin/opj_decompress"
SEEDS_DIR="${WORKSPACE_ROOT}/corpus/seeds"
CRASHES_DIR="${WORKSPACE_ROOT}/corpus/crashes/radamsa"
LOG_DIR="${WORKSPACE_ROOT}/evidence/logs"
METRICS_DIR="${WORKSPACE_ROOT}/evidence/metrics"

mkdir -p "${CRASHES_DIR}" "${LOG_DIR}" "${METRICS_DIR}"

NUM_ITERATIONS="${1:-100}"
echo "[*] Starting Radamsa black-box mutation baseline (${NUM_ITERATIONS} iterations)..."

SEEDS=("${SEEDS_DIR}"/*.jp2)
if [ ${#SEEDS[@]} -eq 0 ]; then
    echo "[!] No seeds found in ${SEEDS_DIR}" >&2
    exit 1
fi

export ASAN_OPTIONS="detect_leaks=1:halt_on_error=1:abort_on_error=0:symbolize=1"
export UBSAN_OPTIONS="print_stacktrace=1:halt_on_error=1"

CRASH_COUNT=0
CLEAN_REJECT_COUNT=0
CLEAN_SUCCESS_COUNT=0

START_TIME=$(date +%s)
for i in $(seq 1 "${NUM_ITERATIONS}"); do
    # Pick a random seed
    SEED="${SEEDS[$RANDOM % ${#SEEDS[@]}]}"
    MUTATED_INPUT="/tmp/radamsa_mutated_${i}.jp2"
    OUTPUT_FILE="/tmp/radamsa_out_${i}.pgm"

    # Mutate seed using radamsa
    radamsa "${SEED}" > "${MUTATED_INPUT}"

    RUN_LOG="/tmp/radamsa_run_${i}.log"
    EXIT_CODE=0
    "${BIN}" -i "${MUTATED_INPUT}" -o "${OUTPUT_FILE}" > "${RUN_LOG}" 2>&1 || EXIT_CODE=$?

    if grep -q "ERROR: AddressSanitizer" "${RUN_LOG}"; then
        CRASH_COUNT=$((CRASH_COUNT + 1))
        HASH=$(sha256sum "${MUTATED_INPUT}" | awk '{print $1}')
        echo "[!] CRASH DETECTED at iteration ${i}! Hash: ${HASH}"
        cp "${MUTATED_INPUT}" "${CRASHES_DIR}/crash_${HASH}.jp2"
        cp "${RUN_LOG}" "${WORKSPACE_ROOT}/evidence/asan/radamsa_crash_${HASH}.log"
    elif [ ${EXIT_CODE} -ne 0 ]; then
        CLEAN_REJECT_COUNT=$((CLEAN_REJECT_COUNT + 1))
    else
        CLEAN_SUCCESS_COUNT=$((CLEAN_SUCCESS_COUNT + 1))
    fi

    rm -f "${MUTATED_INPUT}" "${OUTPUT_FILE}" "${RUN_LOG}"

    if [ $((i % 25)) -eq 0 ]; then
        echo "    Progress: ${i}/${NUM_ITERATIONS} | Clean rejects: ${CLEAN_REJECT_COUNT} | Clean decodes: ${CLEAN_SUCCESS_COUNT} | ASan crashes: ${CRASH_COUNT}"
    fi
done
END_TIME=$(date +%s)
ELAPSED=$((END_TIME - START_TIME))

echo "[+] Radamsa baseline campaign completed in ${ELAPSED}s."
echo "    Total Iterations: ${NUM_ITERATIONS}"
echo "    Clean Rejections: ${CLEAN_REJECT_COUNT}"
echo "    Clean Decodes:    ${CLEAN_SUCCESS_COUNT}"
echo "    ASan Violations:  ${CRASH_COUNT}"

cat <<EOF > "${METRICS_DIR}/radamsa_metrics.json"
{
  "tool": "radamsa",
  "iterations": ${NUM_ITERATIONS},
  "elapsed_seconds": ${ELAPSED},
  "clean_rejections": ${CLEAN_REJECT_COUNT},
  "clean_decodes": ${CLEAN_SUCCESS_COUNT},
  "asan_violations": ${CRASH_COUNT}
}
EOF
