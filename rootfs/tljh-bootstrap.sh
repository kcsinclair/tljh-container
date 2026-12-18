#!/bin/bash
# First boot of a new container. Installs TLJH (re-running over a persisted /opt/tljh is
# safe: it keeps config, state and the user environment, and recreates the hub's systemd
# units), then the Python packages the netinv notebooks need.
set -euo pipefail

curl -fsSL https://tljh.jupyter.org/bootstrap.py | python3 - --version 2.0.0 --admin netinv

/opt/tljh/user/bin/pip install --root-user-action=ignore \
    -r /usr/local/share/tljh/requirements.txt

# The marker lives in the container, not on a volume, so a new container installs again
mkdir -p /var/lib/tljh-bootstrap
touch /var/lib/tljh-bootstrap/.installed
