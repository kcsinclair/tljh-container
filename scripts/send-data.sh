#!/bin/bash
# Copy files or folders from this machine (e.g. the Mac) into the container's /data, over ssh.
#   scripts/send-data.sh <folder under /data> <file or folder>...
#   scripts/send-data.sh netinv/data/raw ~/Downloads/SolarWinds_Report.xlsx
#
# The server runs rootless Docker as TLJH_DOCKER_USER, so nothing is written to /srv/tljh from the
# host: files there would have host IDs outside the container's mapping and show up as nobody.
# The files are streamed as a tar into `docker cp`, which keeps the tar's (the Mac's) user IDs, so
# inside the container they are given to root and the netinv group (2770 folders, 660 files).
# Your ssh account needs passwordless sudo to TLJH_DOCKER_USER (docs/sudo-netinv.md).
#
# Settings (environment): TLJH_HOST (ssh alias, default netinv), TLJH_CONTAINER (default tljh),
# TLJH_DOCKER_USER (default netinv).
set -euo pipefail

[ $# -ge 2 ] || { sed -n '2,4p' "$0"; exit 1; }
HOST=${TLJH_HOST:-netinv}
CONTAINER=${TLJH_CONTAINER:-tljh}
DOCKER_USER=${TLJH_DOCKER_USER:-netinv}
DEST=/data/${1#/data}; DEST=${DEST%/}; DEST=${DEST//\/\///}
shift

# docker as DOCKER_USER, talking to its rootless daemon. Single-quoted parts expand on the server.
RDOCKER="sudo -n -H -u $DOCKER_USER env DOCKER_HOST=unix:///run/user/"'$(id -u '"$DOCKER_USER"')'"/docker.sock docker"

# One tar of every argument, each stored under its own name (-C its folder), and the copied names
# inside the container, for the permission fix
tar_args=(); copied=()
for p in "$@"; do
    [ -e "$p" ] || { echo "not found: $p" >&2; exit 1; }
    p=${p%/}
    tar_args+=(-C "$(cd "$(dirname "$p")" && pwd)" "$(basename "$p")")
    copied+=("$DEST/$(basename "$p")")
done
# bsdtar (macOS): leave out ._ files and extended attributes
tar_opts=(); tar --version 2>/dev/null | grep -q bsdtar && tar_opts=(--no-mac-metadata)

q() { printf '%q ' "$@"; }

echo "== $HOST: $CONTAINER:$DEST"
ssh "$HOST" "$RDOCKER exec $CONTAINER mkdir -p $(q "$DEST")"
COPYFILE_DISABLE=1 tar "${tar_opts[@]}" -cf - "${tar_args[@]}" \
    | ssh "$HOST" "$RDOCKER cp - $(q "$CONTAINER:$DEST")"

echo "== owner root, group netinv, folders 2770, files 660"
fix='chown -R root:netinv "$@" && chmod -R u+rwX,g+rwX,o-rwx "$@" && find "$@" -type d -exec chmod g+s {} +'
ssh "$HOST" "$RDOCKER exec $CONTAINER sh -c $(q "$fix") sh $(q "${copied[@]}")"
ssh "$HOST" "$RDOCKER exec $CONTAINER ls -ld $(q "${copied[@]}")"
