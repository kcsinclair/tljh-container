# TLJH on rootless Docker: sysadmin setup

What the Linux sysadmin does, once, to prepare a server for the TLJH (JupyterHub) container. Everything here
needs sudo. The TLJH admin then installs and runs the container as the `netinv` user, without root:
see [rootless-docker-container.md](rootless-docker-container.md).

The server runs Oracle Linux 8 or 9.

**What you're setting up**

- A `netinv` service account, UID and GID 8480, with no sudo rights and no `docker` group membership
- The packages and kernel settings for rootless Docker
- Three folders under `/srv/tljh` for the container's data
- TCP port 8480 open in the firewall

**Why rootless:** putting a user in the `docker` group lets it control the root-owned daemon, which is
effectively root on the host (`docker run -v /:/host ...`). In rootless mode, the daemon runs as netinv, so a
container breakout gets netinv's rights, not root's.

Reference: [Docker docs: Rootless mode](https://docs.docker.com/engine/security/rootless/)

## 1. Create the netinv user

Check that ID 8480 is free:

```bash
getent group 8480      # must print nothing
getent passwd 8480     # must print nothing
```

Create the group and user:

```bash
sudo groupadd -g 8480 netinv
sudo useradd -u 8480 -g netinv -m -s /bin/bash -c "netinv service account" netinv
```

- `-m` creates `/home/netinv`, which holds the build files and Docker's images. `-s /bin/bash` gives it a
  login shell, so `sudo -iu netinv` works.
- No password is set, so the account is locked for password login. People reach it with sudo or an SSH key.

Check:

```bash
id netinv                       # uid=8480(netinv) gid=8480(netinv) groups=8480(netinv), no docker
getent passwd netinv            # ends with :/home/netinv:/bin/bash
sudo passwd -S netinv           # shows the password as locked (L or LK)
```

If netinv is in the `docker` group, remove it: `sudo gpasswd -d netinv docker`.

To let the TLJH admin become netinv with sudo, see [sudo-netinv.md](sudo-netinv.md).

## 2. Install the packages

```bash
sudo dnf install -y dnf-plugins-core
sudo dnf config-manager --add-repo https://download.docker.com/linux/centos/docker-ce.repo
# --allowerasing replaces podman's runc/buildah if present
sudo dnf install -y --allowerasing docker-ce docker-ce-cli containerd.io docker-buildx-plugin \
    docker-ce-rootless-extras shadow-utils fuse-overlayfs slirp4netns
```

netinv needs a range of subordinate UIDs and GIDs. `useradd` normally adds them:

```bash
grep netinv /etc/subuid /etc/subgid     # e.g. netinv:100000:65536 in both
```

If they're missing, add them. Pick a range that no other user in those files has:

```bash
sudo usermod --add-subuids 100000-165535 --add-subgids 100000-165535 netinv
```

## 3. Turn off root Docker

This stops every container running under root Docker, so check first with `sudo docker ps`.

```bash
sudo systemctl disable --now docker.service docker.socket containerd.service
sudo systemctl is-active docker docker.socket containerd   # all: inactive
sudo rm -f /var/run/docker.sock                            # stale socket left behind
```

Disable `docker.socket` as well as `docker.service`. Otherwise the socket unit restarts the daemon as soon as
anything touches `/var/run/docker.sock`.

If root Docker must keep running alongside, skip this step and tell the TLJH admin, who then needs `--force`
when installing rootless Docker.

## 4. Set up cgroups and linger

TLJH runs systemd inside its container. That needs cgroup v2, delegated to user sessions:

```bash
stat -fc %T /sys/fs/cgroup      # must print cgroup2fs (Oracle Linux 9 default)
```

On Oracle Linux 8, this prints `tmpfs` (cgroup v1). Switch to v2, then reboot:

```bash
sudo grubby --update-kernel=ALL --args=systemd.unified_cgroup_hierarchy=1
```

Turn on delegation, then linger, which keeps netinv's services running without a login and starts them at boot:

```bash
sudo mkdir -p /etc/systemd/system/user@.service.d
printf '[Service]\nDelegate=cpu cpuset io memory pids\n' | sudo tee /etc/systemd/system/user@.service.d/delegate.conf
sudo systemctl daemon-reload
sudo loginctl enable-linger netinv
sudo systemctl restart user@8480      # applies the delegation; stops anything netinv is already running
```

Check:

```bash
loginctl show-user netinv -p Linger   # Linger=yes
cat /sys/fs/cgroup/user.slice/user-8480.slice/user@8480.service/cgroup.controllers   # cpuset cpu io memory pids
```

## 5. Create the TLJH folders

```bash
sudo install -d -o root   -g netinv -m 750  /srv/tljh
sudo install -d -o netinv -g netinv -m 755  /srv/tljh/home /srv/tljh/opt
sudo install -d -o netinv -g netinv -m 2770 /srv/tljh/data
sudo ls -ln /srv/tljh            # home, opt and data: 8480 8480
```

| Folder | Holds | Mode |
|---|---|---|
| `/srv/tljh` | The three folders below | `root:netinv 750`, so netinv's Docker can reach them |
| `/srv/tljh/home` | The hub users' homes | `755` |
| `/srv/tljh/opt` | TLJH and the users' Python environment | `755` |
| `/srv/tljh/data` | Shared data | `2770`, no access for other users |

- **Keep `home` and `opt` at 755.** Hub users are "other" on both, and need to reach their home folder and
  run TLJH. With 2770 on `opt`, notebook servers fail with "Spawn failed".
- **Leave the folders empty, and don't `chown` anything in them later.** The container fills them using
  netinv's subordinate IDs, so `ls -ln` shows owners such as `108479`. That is expected. Anything owned by
  another host user, root included, shows as `nobody` in the container, and the container can't change it.

## 6. Open the port in the firewall

**Required.** Rootless Docker can't write firewall rules the way root Docker does, so firewalld blocks the
hub until its port is open. Use one of these.

Open to every network:

```bash
sudo firewall-cmd --permanent --add-port=8480/tcp
sudo firewall-cmd --reload
sudo firewall-cmd --list-ports         # 8480/tcp
```

Or only to some networks:

```bash
sudo firewall-cmd --permanent --add-rich-rule='rule family="ipv4" source address="10.0.0.0/8" port port="8480" protocol="tcp" accept'
sudo firewall-cmd --reload
sudo firewall-cmd --list-rich-rules
```

## 7. Hand over to the TLJH admin

Tell them the server is ready, how to become netinv (`sudo -iu netinv` or SSH), and whether root Docker is
still running. They continue with [rootless-docker-container.md](rootless-docker-container.md).

They may come back to you for:

- **A command printed by the Docker rootless installer** that needs root, if something is missing.
- **Another port.** Every port a container publishes has to be opened with `firewall-cmd`. Rootless Docker
  also can't bind ports below 1024 by default. To allow it, run
  `sudo sysctl -w net.ipv4.ip_unprivileged_port_start=80`, and put the setting in `/etc/sysctl.d/` to keep it.
- **Disk space.** Images live in `/home/netinv/.local/share/docker`, not `/var/lib/docker`, so `/home` needs
  the room.
