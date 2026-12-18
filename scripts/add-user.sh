#!/bin/bash
# Add a hub user and put them in the shared netinv group. Usage: scripts/add-user.sh alice
# (the Linux account is jupyter-alice, created by TLJH at their first login)
set -euo pipefail
u=${1:?usage: add-user.sh <name>}
docker exec tljh tljh-config add-item users.allowed "$u"
docker exec tljh tljh-config add-item users.extra_user_groups.netinv "$u"
docker exec tljh tljh-config reload
