#!/bin/bash
# Install the netinv TLJH server on an Oracle Linux (8/9) or Ubuntu host.
# Uses root Docker. Don't run it on a rootless server: see docs/rootless-docker-sysadmin.md
#   sudo scripts/install-root-docker.sh
# Installs Docker if missing, prepares /srv/tljh, creates the host's netinv group, builds the
# image and (re)starts the container. Safe to re-run: users, packages and data live on the
# /srv/tljh volumes, so only the container itself is replaced.
set -euo pipefail
cd "$(dirname "$0")/.."

BASE=/srv/tljh
NETINV_GID=8480          # must match rootfs/tljh-users.sh
NETINV_UID=8480          # host 'netinv' user = container's jupyter-netinv; must match rootfs/tljh-users.sh
FIRST_TLJH_ID=8481       # must match UID_MIN/GID_MIN in the Dockerfile

[ "$(id -u)" -eq 0 ] || { echo "Run with sudo: sudo $0" >&2; exit 1; }

# --- Docker ------------------------------------------------------------------------------
install_docker() {
    . /etc/os-release
    case "$ID" in
        ol|rhel|centos|rocky|almalinux)
            dnf install -y dnf-plugins-core
            dnf config-manager --add-repo https://download.docker.com/linux/centos/docker-ce.repo
            # --allowerasing replaces podman's runc/buildah if present
            dnf install -y --allowerasing docker-ce docker-ce-cli containerd.io docker-buildx-plugin acl
            ;;
        ubuntu)
            apt-get update
            apt-get install -y ca-certificates curl acl
            install -m 0755 -d /etc/apt/keyrings
            curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
            chmod a+r /etc/apt/keyrings/docker.asc
            echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc]" \
                 "https://download.docker.com/linux/ubuntu ${UBUNTU_CODENAME:-$VERSION_CODENAME} stable" \
                 > /etc/apt/sources.list.d/docker.list
            apt-get update
            apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin
            ;;
        *)
            echo "Unsupported OS '$ID' - install Docker by hand, then re-run." >&2; exit 1 ;;
    esac
    systemctl enable --now docker
}

if command -v docker >/dev/null && docker info >/dev/null 2>&1; then
    echo "Docker already installed: $(docker --version)"
else
    echo "Installing Docker..."
    install_docker
fi

# --- Host folders and group --------------------------------------------------------------
existing=$(getent group "$NETINV_GID" | cut -d: -f1 || true)
if [ -z "$existing" ]; then
    groupadd -g "$NETINV_GID" netinv
elif [ "$existing" != netinv ]; then
    echo "GID $NETINV_GID is already the host group '$existing' - pick another NETINV_GID." >&2
    exit 1
fi

# Host user matching the container's jupyter-netinv (same UID), so its files show as
# netinv on the host. No login shell: use 'sudo -u netinv ...' to act as it.
existing=$(getent passwd "$NETINV_UID" | cut -d: -f1 || true)
if [ -z "$existing" ]; then
    useradd -u "$NETINV_UID" -g netinv -M -d "$BASE/home/jupyter-netinv" -s /sbin/nologin netinv
elif [ "$existing" != netinv ]; then
    echo "UID $NETINV_UID is already the host user '$existing' - pick another NETINV_UID." >&2
    exit 1
fi

# The admin who ran sudo can use docker without sudo and read/write $BASE/data
# (docker group membership is root-equivalent). Takes effect at their next login.
if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != root ]; then
    usermod -aG docker,netinv "$SUDO_USER"
    echo "Added $SUDO_USER to the docker and netinv groups (log out and in to use them)"
fi

mkdir -p "$BASE/home" "$BASE/opt" "$BASE/data"
# home: standard root-owned parent; access is set per home folder (jupyter-netinv's is
# shared with the netinv group by tljh-users.sh in the container).
# opt: TLJH itself. Notebook users must be able to read and run it, but not write to it (the
# hub runs it as root), so it is set explicitly rather than left to root's umask.
# data: group netinv only, setgid so new entries inherit the group.
chown root:root "$BASE/home" "$BASE/opt"
chmod 755 "$BASE/home" "$BASE/opt"
chmod g-s "$BASE/home" "$BASE/opt"      # a numeric mode doesn't clear setgid on a folder
chgrp "$NETINV_GID" "$BASE/data"
chmod 2770 "$BASE/data"
setfacl -d -m "g:$NETINV_GID:rwX" "$BASE/data" 2>/dev/null || true

# Homes from before the fixed ID range may share IDs with host users
for d in "$BASE"/home/jupyter-*; do
    [ -d "$d" ] || continue
    uid=$(stat -c %u "$d")
    if [ "$uid" -ne "$NETINV_GID" ] && [ "$uid" -lt "$FIRST_TLJH_ID" ]; then
        echo "WARNING: $d is owned by UID $uid, below $FIRST_TLJH_ID (may clash with a host user)."
    fi
done

# --- Build and run -----------------------------------------------------------------------
docker build -t tljh .
if docker ps -a --format '{{.Names}}' | grep -qx tljh; then
    echo "Replacing the existing tljh container (volumes are kept)"
    docker rm -f tljh
fi
bash scripts/run.sh

cat <<EOF

Started. The first boot installs TLJH and the Python packages - a few minutes:
  docker exec -it tljh journalctl -fu tljh-bootstrap
Then browse to http://$(hostname -f):8480 and log in as 'netinv' (first login sets the password).
EOF
