#!/usr/bin/env bash
set -euo pipefail

# Determine repository root
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

IMAGE_NAME="openjpeg-sec-env"

# Ensure docker daemon is responding
if ! docker info >/dev/null 2>&1; then
    echo "[!] Error: Docker daemon is not running. Please start Docker Desktop." >&2
    exit 1
fi

# Check if image exists; if not, build it
if ! docker image inspect "${IMAGE_NAME}" >/dev/null 2>&1; then
    echo "[*] Image '${IMAGE_NAME}' not found locally. Building from docker/Dockerfile..."
    docker build --platform linux/amd64 -t "${IMAGE_NAME}" -f "${SCRIPT_DIR}/Dockerfile" "${REPO_ROOT}"
fi

# Check for interactive terminal
INTERACTIVE_FLAG=""
if [ -t 0 ] && [ -t 1 ]; then
    INTERACTIVE_FLAG="-t"
fi

# Run command inside container
exec docker run --platform linux/amd64 --rm -i ${INTERACTIVE_FLAG} \
    -v "${REPO_ROOT}:/workspace" \
    -w /workspace \
    "${IMAGE_NAME}" "$@"
