#!/usr/bin/env bash
set -euo pipefail

WORKSPACE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET_DIR="${WORKSPACE_ROOT}/target/openjpeg"
CORPUS_SEEDS="${WORKSPACE_ROOT}/corpus/seeds"
OPENJPEG_REPO="https://github.com/uclouvain/openjpeg.git"
PINNED_TAG="v2.5.4"
DATA_REPO="https://github.com/uclouvain/openjpeg-data.git"

mkdir -p "${WORKSPACE_ROOT}/target" "${CORPUS_SEEDS}" "${WORKSPACE_ROOT}/corpus/corrupted"

echo "[*] Step 1: Checking OpenJPEG repository checkout..."
if [ ! -d "${TARGET_DIR}/.git" ]; then
    echo "[*] Cloning OpenJPEG (${PINNED_TAG}) into ${TARGET_DIR}..."
    git clone --depth 1 --branch "${PINNED_TAG}" "${OPENJPEG_REPO}" "${TARGET_DIR}"
else
    echo "[+] Target repository already exists at ${TARGET_DIR}"
fi

# Print repository status and commit hash for evidence
cd "${TARGET_DIR}"
HEAD_COMMIT=$(git rev-parse HEAD)
echo "[+] Active OpenJPEG Commit: ${HEAD_COMMIT} (${PINNED_TAG})"

echo "[*] Step 2: Fetching sample seed images for JP2 format..."
TMP_DATA_DIR="/tmp/openjpeg-data"
if [ ! -d "${TMP_DATA_DIR}" ]; then
    echo "[*] Cloning lightweight openjpeg-data sample subset..."
    git clone --depth 1 "${DATA_REPO}" "${TMP_DATA_DIR}"
fi

# Copy representative conformance & test JP2 files
find "${TMP_DATA_DIR}/input/conformance" -maxdepth 1 -name "*.jp2" -exec cp {} "${CORPUS_SEEDS}/" \;
if [ ! "$(ls -A "${CORPUS_SEEDS}")" ]; then
    # Fallback to any jp2 files in openjpeg-data
    find "${TMP_DATA_DIR}" -name "*.jp2" | head -n 10 | xargs -I {} cp {} "${CORPUS_SEEDS}/"
fi

echo "[+] Seed corpus initialized with $(ls -1 "${CORPUS_SEEDS}" | wc -l) seed files in ${CORPUS_SEEDS}"
ls -lh "${CORPUS_SEEDS}"
