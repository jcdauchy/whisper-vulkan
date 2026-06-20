#!/usr/bin/env bash
set -e
mkdir -p /mnt/c/code/whisper-vulkan/output
CID=$(docker create whisper-vulkan-builder)
docker cp "${CID}:/output/." /mnt/c/code/whisper-vulkan/output/
docker rm "${CID}"
echo "Extracted:"
ls -lh /mnt/c/code/whisper-vulkan/output/*.exe 2>/dev/null
