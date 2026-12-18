#!/bin/bash
# Apply requirements.txt to the running container (after editing it; new containers do this on first boot)
set -euo pipefail
cd "$(dirname "$0")/.."
docker cp requirements.txt tljh:/usr/local/share/tljh/requirements.txt
docker exec tljh /opt/tljh/user/bin/pip install --root-user-action=ignore \
  -r /usr/local/share/tljh/requirements.txt
