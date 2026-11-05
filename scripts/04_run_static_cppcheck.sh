#!/usr/bin/env bash
set -euo pipefail

WORKSPACE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET_DIR="${WORKSPACE_ROOT}/target/openjpeg"
OUT_DIR="${WORKSPACE_ROOT}/evidence/static_analysis"

mkdir -p "${OUT_DIR}"

if [ ! -d "${TARGET_DIR}/src" ]; then
    echo "[!] Target directory does not exist. Run 01_setup_and_fetch.sh first." >&2
    exit 1
fi

echo "[*] Running Cppcheck static analysis on OpenJPEG source..."
XML_REPORT="${OUT_DIR}/cppcheck_report.xml"
TXT_SUMMARY="${OUT_DIR}/cppcheck_summary.txt"

cppcheck \
    -j"$(nproc)" \
    --enable=warning,style,performance,portability \
    --inconclusive \
    --inline-suppr \
    -I "${TARGET_DIR}/src/lib/openjp2" \
    -I "${TARGET_DIR}/src/bin/jp2" \
    "${TARGET_DIR}/src/lib/openjp2" \
    "${TARGET_DIR}/src/bin/jp2" \
    --xml --xml-version=2 2> "${XML_REPORT}"

cppcheck \
    -j"$(nproc)" \
    --enable=warning,style,performance,portability \
    --inconclusive \
    --inline-suppr \
    -I "${TARGET_DIR}/src/lib/openjp2" \
    -I "${TARGET_DIR}/src/bin/jp2" \
    "${TARGET_DIR}/src/lib/openjp2" \
    "${TARGET_DIR}/src/bin/jp2" 2>&1 | tee "${TXT_SUMMARY}"

echo "[+] Cppcheck run complete."
echo "    XML report: ${XML_REPORT}"
echo "    Text summary: ${TXT_SUMMARY}"
