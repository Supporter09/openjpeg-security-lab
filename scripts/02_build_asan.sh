#!/usr/bin/env bash
set -euo pipefail

WORKSPACE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET_DIR="${WORKSPACE_ROOT}/target/openjpeg"
BUILD_DIR="${WORKSPACE_ROOT}/target/build-asan"
LOG_DIR="${WORKSPACE_ROOT}/evidence/logs"
rm -rf "${BUILD_DIR}"
mkdir -p "${BUILD_DIR}" "${LOG_DIR}"

if [ ! -f "${TARGET_DIR}/CMakeLists.txt" ]; then
    echo "[!] Target source not found at ${TARGET_DIR}. Please run 01_setup_and_fetch.sh first." >&2
    exit 1
fi

echo "[*] Configuring OpenJPEG with Clang + AddressSanitizer (ASan) + UndefinedBehaviorSanitizer (UBSan)..."
cd "${BUILD_DIR}"

cmake "${TARGET_DIR}" \
    -DCMAKE_C_COMPILER=clang \
    -DCMAKE_BUILD_TYPE=Debug \
    -DBUILD_CODEC=ON \
    -DBUILD_TESTING=OFF \
    -DCMAKE_C_FLAGS="-fsanitize=address,undefined -fno-omit-frame-pointer -g -O1" \
    -DCMAKE_EXE_LINKER_FLAGS="-fsanitize=address,undefined" \
    2>&1 | tee "${LOG_DIR}/cmake_asan.log"

echo "[*] Compiling opj_decompress, opj_compress, and opj_dump..."
make -j"$(nproc)" 2>&1 | tee "${LOG_DIR}/build_asan.log"

BIN="${BUILD_DIR}/bin/opj_decompress"
if [ -x "${BIN}" ]; then
    echo "[+] ASan-instrumented binary successfully created: ${BIN}"
    "${BIN}" -h >/dev/null 2>&1 || true
    echo "[+] Binary check passed."
else
    echo "[!] Build failed: binary not found at ${BIN}" >&2
    exit 1
fi
