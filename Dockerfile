FROM ubuntu:24.04

ENV container=docker \
    DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y \
        systemd systemd-sysv apt-utils \
        curl git sudo locales ca-certificates acl \
        python3 python3-pip python3-venv \
    && apt-get clean && rm -rf /var/lib/apt/lists/*

# Units that don't make sense in a container
RUN systemctl mask systemd-udevd.service systemd-udev-trigger.service \
        getty.target console-getty.service

# Users TLJH creates get IDs from 8481 up, clear of the host's own users and groups
# (1000+). 8480 is reserved for the netinv group and the jupyter-netinv admin.
RUN sed -i -E 's/^(UID_MIN|GID_MIN)[[:space:]]+.*/\1\t\t\t8481/' /etc/login.defs \
    && grep -E '^(UID_MIN|GID_MIN)[[:space:]]+8481$' /etc/login.defs | wc -l | grep -qx 2

# Every boot: rebuild the Linux accounts (netinv group, admin, users from /home)
COPY rootfs/tljh-users.sh /usr/local/sbin/tljh-users.sh
COPY rootfs/tljh-users.service /etc/systemd/system/tljh-users.service

# First boot of each new container: install TLJH over the persisted /opt/tljh,
# then the notebooks' Python packages
COPY requirements.txt /usr/local/share/tljh/requirements.txt
COPY rootfs/tljh-bootstrap.sh /usr/local/sbin/tljh-bootstrap.sh
COPY rootfs/tljh-bootstrap.service /etc/systemd/system/tljh-bootstrap.service

RUN chmod +x /usr/local/sbin/tljh-users.sh /usr/local/sbin/tljh-bootstrap.sh \
    && systemctl enable tljh-users.service tljh-bootstrap.service

EXPOSE 80
STOPSIGNAL SIGRTMIN+3
CMD ["/lib/systemd/systemd"]
