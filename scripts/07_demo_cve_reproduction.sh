#!/usr/bin/env bash
# ==============================================================================
# HUST IT4508E - Software Security
# Script 07: Live Demo - Historical CVE-2020-15389 Reproduction & Patch Verification
# ==============================================================================
# Demonstrates:
#   1. OpenJPEG v2.3.1 (Vulnerable): Triggers Heap Use-After-Free / Double-Free
#      in opj_image_destroy() under AddressSanitizer when decoding a directory
#      with a mix of valid and corrupted JP2 files.
#   2. OpenJPEG v2.5.4 (Patched): Demonstrates safe, leak-free error handling
#      after upstream commit e8e258ab relocated variable scope inside loop body.
# ==============================================================================

set -uo pipefail

WORKSPACE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN_V231="${WORKSPACE_ROOT}/target/build-v231-asan/bin/opj_decompress"
BIN_V254="${WORKSPACE_ROOT}/target/build-asan/bin/opj_decompress"
TEST_DIR="${WORKSPACE_ROOT}/corpus/cve_test_dir"
VALID_SEED="${WORKSPACE_ROOT}/corpus/seeds/file9.jp2"
CORRUPT_SEED="${WORKSPACE_ROOT}/corpus/corrupted/corrupted_truncated_box.jp2"
LOG_DIR="${WORKSPACE_ROOT}/evidence/asan"

# Terminal formatting
BOLD="\033[1m"
GREEN="\033[0;32m"
RED="\033[0;31m"
BLUE="\033[0;34m"
YELLOW="\033[0;33m"
CYAN="\033[0;36m"
RESET="\033[0m"

echo -e "${BOLD}${BLUE}====================================================================${RESET}"
echo -e "${BOLD}${BLUE}  HUST IT4508E - Live CVE-2020-15389 Reproduction & Regression Demo  ${RESET}"
echo -e "${BOLD}${BLUE}====================================================================${RESET}"

# Pre-flight checks
if [ ! -f "${VALID_SEED}" ] || [ ! -f "${CORRUPT_SEED}" ]; then
    echo -e "${RED}[!] Missing test seeds in corpus/. Run 01_setup_and_fetch.sh first.${RESET}" >&2
    exit 1
fi

if [ ! -x "${BIN_V231}" ]; then
    echo -e "${RED}[!] OpenJPEG v2.3.1 binary not found at ${BIN_V231}.${RESET}" >&2
    echo -e "${YELLOW}[*] Building OpenJPEG v2.3.1 with AddressSanitizer...${RESET}"
    mkdir -p "${WORKSPACE_ROOT}/target/build-v231-asan"
    cd "${WORKSPACE_ROOT}/target/build-v231-asan"
    cmake "${WORKSPACE_ROOT}/target/openjpeg-v2.3.1" \
        -DCMAKE_C_COMPILER=clang \
        -DCMAKE_BUILD_TYPE=Debug \
        -DBUILD_CODEC=ON \
        -DBUILD_TESTING=OFF \
        -DCMAKE_C_FLAGS="-fsanitize=address,undefined -fno-omit-frame-pointer -g -O1" \
        -DCMAKE_EXE_LINKER_FLAGS="-fsanitize=address,undefined" >/dev/null 2>&1
    make -j"$(nproc)" >/dev/null 2>&1
fi

if [ ! -x "${BIN_V254}" ]; then
    echo -e "${RED}[!] OpenJPEG v2.5.4 binary not found at ${BIN_V254}. Run 02_build_asan.sh first.${RESET}" >&2
    exit 1
fi

# Prepare test directory
mkdir -p "${TEST_DIR}" "${LOG_DIR}"
rm -f "${TEST_DIR}"/*
cp "${VALID_SEED}" "${TEST_DIR}/01_valid.jp2"
cp "${CORRUPT_SEED}" "${TEST_DIR}/02_bad.jp2"

echo -e "\n${BOLD}[+] Test Input Directory Prepared:${RESET} ${TEST_DIR}"
echo -e "    - File 0: 01_valid.jp2 (Conformance valid image, $(wc -c < "${VALID_SEED}" | tr -d ' ') bytes)"
echo -e "    - File 1: 02_bad.jp2   (Corrupted second box header, $(wc -c < "${CORRUPT_SEED}" | tr -d ' ') bytes)"

# ------------------------------------------------------------------------------
# Part 1: Vulnerable Execution on OpenJPEG v2.3.1
# ------------------------------------------------------------------------------
echo -e "\n${BOLD}${CYAN}--------------------------------------------------------------------${RESET}"
echo -e "${BOLD}${CYAN}  Part 1: Running on Vulnerable Target: OpenJPEG v2.3.1             ${RESET}"
echo -e "${BOLD}${CYAN}--------------------------------------------------------------------${RESET}"
echo -e "${YELLOW}[*] Command: ${BIN_V231} -ImgDir ${TEST_DIR} -OutFor pgm${RESET}"

V231_LOG="${LOG_DIR}/cve_2020_15389_reproduction.log"
EXIT_V231=0
"${BIN_V231}" -ImgDir "${TEST_DIR}" -OutFor pgm > "${V231_LOG}" 2>&1 || EXIT_V231=$?

if grep -q "ERROR: AddressSanitizer: heap-use-after-free" "${V231_LOG}"; then
    echo -e "\n${BOLD}${RED}[!] CRASH CONFIRMED: AddressSanitizer caught heap-use-after-free!${RESET}"
    echo -e "${RED}    Exit Code: ${EXIT_V231} (Interrupted by SIGABRT)${RESET}\n"
    
    echo -e "${BOLD}--- Captured AddressSanitizer Stack Trace (Excerpt) ---${RESET}"
    grep -E "(ERROR: AddressSanitizer|READ of size|opj_image_destroy|freed by thread|previously allocated by|SUMMARY: AddressSanitizer)" "${V231_LOG}" | head -n 15
    echo -e "${BOLD}-------------------------------------------------------${RESET}"
else
    echo -e "${YELLOW}[?] Note: Did not trigger expected ASan signature. Inspect log: ${V231_LOG}${RESET}"
fi

# ------------------------------------------------------------------------------
# Part 2: Patched Execution on OpenJPEG v2.5.4
# ------------------------------------------------------------------------------
echo -e "\n${BOLD}${CYAN}--------------------------------------------------------------------${RESET}"
echo -e "${BOLD}${CYAN}  Part 2: Running on Patched Target: OpenJPEG v2.5.4                ${RESET}"
echo -e "${BOLD}${CYAN}--------------------------------------------------------------------${RESET}"
echo -e "${YELLOW}[*] Command: ${BIN_V254} -ImgDir ${TEST_DIR} -OutFor pgm${RESET}"

V254_LOG="${LOG_DIR}/cve_2020_15389_v254_patched.log"
EXIT_V254=0
"${BIN_V254}" -ImgDir "${TEST_DIR}" -OutFor pgm > "${V254_LOG}" 2>&1 || EXIT_V254=$?

if ! grep -q "AddressSanitizer" "${V254_LOG}"; then
    echo -e "\n${BOLD}${GREEN}[+] SUCCESS: Zero AddressSanitizer errors detected on v2.5.4!${RESET}"
    echo -e "${GREEN}    Image 0 decoded cleanly; Image 1 safely rejected without double-free.${RESET}\n"
    
    echo -e "${BOLD}--- Captured Execution Log (Excerpt) ---${RESET}"
    cat "${V254_LOG}"
    echo -e "${BOLD}----------------------------------------${RESET}"
else
    echo -e "${RED}[!] Unexpected sanitizer failure on v2.5.4. Inspect: ${V254_LOG}${RESET}"
fi

# ------------------------------------------------------------------------------
# Part 3: Academic Takeaway & Root Cause Summary
# ------------------------------------------------------------------------------
echo -e "\n${BOLD}${BLUE}====================================================================${RESET}"
echo -e "${BOLD}${BLUE}  Academic Root Cause & Defense Summary for Presentation             ${RESET}"
echo -e "${BOLD}${BLUE}====================================================================${RESET}"
echo -e "  - ${BOLD}Vulnerability${RESET}: CVE-2020-15389 (CWE-416: Use-After-Free / CWE-415: Double Free)"
echo -e "  - ${BOLD}Bug Mechanism${RESET}: In v2.3.1 (opj_decompress.c), pointer 'image' was retained in"
echo -e "                   outer scope across directory loops. When image 0 was freed,"
echo -e "                   the pointer was not reset to NULL. When image 1 failed,"
echo -e "                   'goto fin;' called opj_image_destroy(image) a second time."
echo -e "  - ${BOLD}Upstream Fix${RESET} : Commit e8e258ab localized 'opj_image_t* image = NULL;' inside"
echo -e "                   the loop body, guaranteeing pointer initialization every cycle."
echo -e "  - ${BOLD}Sanitizer Value${RESET}: AddressSanitizer trapped the invalid heap read instantly"
echo -e "                   before exploitation or silent memory corruption could occur."
echo -e "${BOLD}${BLUE}====================================================================${RESET}\n"
