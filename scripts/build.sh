#!/bin/bash
# Build the image. Extra options go to docker build, e.g. scripts/build.sh --no-cache
set -euo pipefail
docker build -t tljh "$@" "$(dirname "$0")/.."
