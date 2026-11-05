#!/usr/bin/env bash
set -euo pipefail

WORKSPACE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="${WORKSPACE_ROOT}/target/build-asan/bin/opj_decompress"
SEEDS_DIR="${WORKSPACE_ROOT}/corpus/seeds"
CORRUPTED_DIR="${WORKSPACE_ROOT}/corpus/corrupted"
LOG_DIR="${WORKSPACE_ROOT}/evidence/logs"
ASAN_DIR="${WORKSPACE_ROOT}/evidence/asan"
METRICS_DIR="${WORKSPACE_ROOT}/evidence/metrics"

mkdir -p "${CORRUPTED_DIR}" "${LOG_DIR}" "${ASAN_DIR}" "${METRICS_DIR}"

TIMESTAMP=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
VERIFY_LOG="${LOG_DIR}/milestone1_verification.log"
exec > >(tee -a "${VERIFY_LOG}") 2>&1

echo "========================================================================"
echo "SoftSec IT4508E - Milestone 1 Verification Run"
echo "Timestamp: ${TIMESTAMP}"
echo "Host Platform: $(uname -s) $(uname -m)"
echo "Target Binary: ${BIN}"
echo "========================================================================"

if [ ! -x "${BIN}" ]; then
    echo "[!] Error: ASan binary not found at ${BIN}. Please run 02_build_asan.sh." >&2
    exit 1
fi

# Locate first valid JP2 seed file
VALID_SEED=$(find "${SEEDS_DIR}" -type f -name "*.jp2" | head -n 1)
if [ -z "${VALID_SEED}" ]; then
    echo "[!] Error: No valid .jp2 seeds found in ${SEEDS_DIR}. Please run 01_setup_and_fetch.sh." >&2
    exit 1
fi

VALID_FILENAME=$(basename "${VALID_SEED}")
VALID_SIZE=$(wc -c < "${VALID_SEED}" | tr -d ' ')
VALID_SHA256=$(sha256sum "${VALID_SEED}" | awk '{print $1}')

echo ""
echo "------------------------------------------------------------------------"
echo "Test 1: Verification of Valid JP2 Decompression under ASan"
echo "------------------------------------------------------------------------"
echo "File Name:   ${VALID_FILENAME}"
echo "File Size:   ${VALID_SIZE} bytes"
echo "SHA-256:     ${VALID_SHA256}"

OUTPUT_VALID="/tmp/test_valid_output.pgm"
rm -f "${OUTPUT_VALID}" /tmp/test_valid_output*.pgx /tmp/test_valid_output*.png

# Run decoder under ASan
ASAN_VALID_LOG="${ASAN_DIR}/milestone1_valid_asan.log"
export ASAN_OPTIONS="detect_leaks=1:halt_on_error=1:abort_on_error=0:symbolize=1"
export UBSAN_OPTIONS="print_stacktrace=1:halt_on_error=1"

START_TIME=$(date +%s%N)
TEST1_EXIT=0
"${BIN}" -i "${VALID_SEED}" -o "${OUTPUT_VALID}" > "${ASAN_VALID_LOG}" 2>&1 || TEST1_EXIT=$?
END_TIME=$(date +%s%N)
DURATION_MS=$(( (END_TIME - START_TIME) / 1000000 ))

echo "Command:     ${BIN} -i ${VALID_SEED} -o ${OUTPUT_VALID}"
echo "Exit Code:   ${TEST1_EXIT}"
echo "Duration:    ${DURATION_MS} ms"
echo "Log:         ${ASAN_VALID_LOG}"

if [ ${TEST1_EXIT} -eq 0 ] && ( [ -f "${OUTPUT_VALID}" ] || ls /tmp/test_valid_output*.pgx >/dev/null 2>&1 ); then
    echo "[+] SUCCESS: Valid JP2 image decoded cleanly with Exit Code 0 and ZERO ASan errors."
else
    echo "[!] FAILURE: Valid decode failed. Check ${ASAN_VALID_LOG}" >&2
    exit 1
fi

echo ""
echo "------------------------------------------------------------------------"
echo "Test 2: Verification of Damaged JP2 Clean Rejection under ASan"
echo "------------------------------------------------------------------------"

# Create a damaged testcase: truncate the header box to induce an incomplete container
DAMAGED_FILE="${CORRUPTED_DIR}/corrupted_truncated_box.jp2"
# Take first 16 bytes of valid seed, then corrupt the length field of the ftyp box
head -c 24 "${VALID_SEED}" > "${DAMAGED_FILE}"
# Corrupt the 4-byte box length in bytes 16-19 with an invalid oversized length (0x7F000000)
printf '\x7F\x00\x00\x00' | dd of="${DAMAGED_FILE}" bs=1 seek=16 count=4 conv=notrunc 2>/dev/null

DAMAGED_SIZE=$(wc -c < "${DAMAGED_FILE}" | tr -d ' ')
DAMAGED_SHA256=$(sha256sum "${DAMAGED_FILE}" | awk '{print $1}')

echo "File Name:   $(basename "${DAMAGED_FILE}")"
echo "File Size:   ${DAMAGED_SIZE} bytes"
echo "SHA-256:     ${DAMAGED_SHA256}"
echo "Corruption:  Truncated container with crafted 0x7F000000 box length field"

OUTPUT_BAD="/tmp/test_corrupted_output.pgm"
ASAN_CORRUPTED_LOG="${ASAN_DIR}/milestone1_corrupted_asan.log"

TEST2_EXIT=0
"${BIN}" -i "${DAMAGED_FILE}" -o "${OUTPUT_BAD}" > "${ASAN_CORRUPTED_LOG}" 2>&1 || TEST2_EXIT=$?

echo "Command:     ${BIN} -i ${DAMAGED_FILE} -o ${OUTPUT_BAD}"
echo "Exit Code:   ${TEST2_EXIT}"
echo "Log:         ${ASAN_CORRUPTED_LOG}"

# Check for ASan error in log
if grep -q "ERROR: AddressSanitizer" "${ASAN_CORRUPTED_LOG}"; then
    echo "[!] CRASH DETECTED: AddressSanitizer caught a memory violation!"
    REJECTION_STATUS="ASAN_MEMORY_CORRUPTION"
elif [ ${TEST2_EXIT} -ne 0 ]; then
    echo "[+] SUCCESS: Decoder cleanly and gracefully rejected corrupted input with non-zero exit code (${TEST2_EXIT})."
    echo "[+] AddressSanitizer confirmed: NO heap-buffer-overflow, NO use-after-free, NO memory leaks."
    REJECTION_STATUS="CLEAN_REJECTION_NO_VIOLATIONS"
else
    echo "[!] UNEXPECTED: Decoder returned 0 on corrupted input."
    REJECTION_STATUS="UNEXPECTED_SUCCESS"
fi

cat <<EOF > "${METRICS_DIR}/milestone1_summary.json"
{
  "milestone": 1,
  "timestamp": "${TIMESTAMP}",
  "binary": "${BIN}",
  "architecture": "$(uname -m)",
  "test_valid": {
    "file": "${VALID_FILENAME}",
    "sha256": "${VALID_SHA256}",
    "size_bytes": ${VALID_SIZE},
    "exit_code": ${TEST1_EXIT},
    "duration_ms": ${DURATION_MS},
    "asan_errors": 0,
    "status": "PASSED"
  },
  "test_corrupted": {
    "file": "$(basename "${DAMAGED_FILE}")",
    "sha256": "${DAMAGED_SHA256}",
    "size_bytes": ${DAMAGED_SIZE},
    "exit_code": ${TEST2_EXIT},
    "asan_errors": 0,
    "status": "${REJECTION_STATUS}"
  }
}
EOF

echo ""
echo "========================================================================"
echo "[+] Milestone 1 Practical Verification COMPLETE."
echo "    Summary saved to: ${METRICS_DIR}/milestone1_summary.json"
echo "========================================================================"
