#!/bin/bash
# Runs on every boot, before TLJH and the hub. /etc/passwd and /etc/group live inside the
# container and are lost when it is recreated, so they are rebuilt here: fixed IDs for the
# netinv group and admin, and every other user's IDs taken from their persisted home folder.
set -u

NETINV_GID=8480                 # shared group; owns /data
ADMIN_USER=jupyter-netinv       # TLJH admin 'netinv'
ADMIN_UID=8480

# Links put in every hub user's home, so JupyterLab (which can't browse above home) shows
# shared folders. name:target. Users created later get them from /etc/skel.
SHARED_LINKS=(netinv:/data/netinv)

# /etc/skel is inside the container, so it is set again on every boot
for link in "${SHARED_LINKS[@]}"; do
    ln -sfn "${link#*:}" "/etc/skel/${link%%:*}"
done

getent group netinv >/dev/null || groupadd -g "$NETINV_GID" netinv
id "$ADMIN_USER" &>/dev/null \
    || useradd -u "$ADMIN_UID" -g netinv -m -d "/home/$ADMIN_USER" -s /bin/bash "$ADMIN_USER"

for d in /home/jupyter-*; do
    [ -d "$d" ] || continue
    u=$(basename "$d"); uid=$(stat -c %u "$d"); gid=$(stat -c %g "$d")
    if ! id "$u" &>/dev/null; then
        getent group "$gid" >/dev/null || groupadd -g "$gid" "$u"
        useradd -u "$uid" -g "$gid" -d "$d" -s /bin/bash "$u"
    fi
    usermod -aG netinv "$u"

    # Existing users: add any missing link. A real file or folder of that name is left alone.
    for link in "${SHARED_LINKS[@]}"; do
        name=${link%%:*}
        if [ ! -e "$d/$name" ] && [ ! -L "$d/$name" ]; then
            ln -s "${link#*:}" "$d/$name"
            chown -h "$uid:$gid" "$d/$name"
        fi
    done
done

# Shared with the netinv group: jupyter-netinv's home and /data. New files inherit the
# group (setgid) and stay group-writable (default ACL). Other users have no access.
# Not recursive, so existing files keep their own permissions.
for d in "/home/$ADMIN_USER" /data; do
    [ -d "$d" ] || continue
    chgrp netinv "$d"
    chmod 2770 "$d"
    setfacl -m g:netinv:rwx -d -m g:netinv:rwX "$d"
done
