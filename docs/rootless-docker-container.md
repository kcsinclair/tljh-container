# TLJH on rootless Docker: container setup

What the TLJH admin does to install and run the TLJH container as the `netinv` user. Nothing here needs sudo,
apart from becoming netinv. The sysadmin prepares the server first:
see [rootless-docker-sysadmin.md](rootless-docker-sysadmin.md).

Don't use `scripts/install-root-docker.sh`. It installs and starts root Docker, and adds the admin who ran it to the `docker`
group. These steps replace it.

## 1. Become netinv and check the server

```bash
sudo -iu netinv                 # or ssh in as netinv
id                              # uid=8480(netinv) gid=8480(netinv), no docker group
grep netinv /etc/subuid /etc/subgid                # a range in both
loginctl show-user netinv -p Linger                # Linger=yes
stat -fc %T /sys/fs/cgroup                         # cgroup2fs
cat /sys/fs/cgroup/user.slice/user-8480.slice/user@8480.service/cgroup.controllers   # includes cpu, memory, pids
ls -ln /srv/tljh                # home and opt drwxr-xr-x, data drwxrws---, all 8480 8480 before first boot
```

If any of these is wrong, ask the sysadmin to fix it before you go on.

Run all the commands below as netinv. `$HOME` is `/home/netinv`.

## 2. Install rootless Docker

Add the environment to netinv's `~/.bashrc`, so every shell finds the rootless daemon:

```bash
cat >> ~/.bashrc <<'EOF'
export XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}
export DOCKER_HOST=unix://$XDG_RUNTIME_DIR/docker.sock
EOF
source ~/.bashrc
```

`XDG_RUNTIME_DIR` is only missing when you come in with `sudo -iu netinv` or `su - netinv`, because neither
starts a systemd user session. A real login (`ssh`, `sudo machinectl shell netinv@`) sets it, and these
lines keep that value. The shell needs both variables for `systemctl --user` and for `docker` to find the
socket. The daemon itself doesn't.

Install Docker, then start it now and at boot:

```bash
dockerd-rootless-setuptool.sh install
systemctl --user enable --now docker
```

- If the installer stops because root Docker is running, ask the sysadmin to turn it off. If it has to keep
  running, add `--force`.
- If it prints commands to run as root, pass them to the sysadmin.

Check:

```bash
docker info --format '{{.SecurityOptions}}'     # includes name=rootless
docker run --rm hello-world
systemctl --user status docker
```

## 3. Build and run TLJH

Copy this project's folder to `$HOME/tljh-container` on the server, then:

```bash
docker build -t tljh "$HOME/tljh-container"
bash "$HOME/tljh-container/scripts/run.sh"
docker exec -it tljh journalctl -fu tljh-bootstrap     # first boot: a few minutes; Ctrl+C to leave
```

When the install finishes, browse to `http://<server>:8480` and log in as `netinv`. The first login sets the
password, so do it straight away.

`--restart unless-stopped` in `scripts/run.sh` brings the container back at boot, because netinv's Docker starts at
boot too.

## 4. Check

```bash
# In the container: /opt/tljh and /home are drwxr-xr-x root root;
# /data and jupyter-netinv's home are drwxrws--- with group netinv
docker exec tljh ls -ld /opt/tljh /home /data /home/jupyter-netinv
docker exec tljh getfacl /data            # group:netinv:rwx and default:group:netinv:rwx

# The hub user can run the notebook server: prints a version number
docker exec tljh runuser -u jupyter-netinv -- /opt/tljh/user/bin/jupyterhub-singleuser --version

# The hub is listening: 200 inside the container, then through the rootless port forward
docker exec tljh curl -s -o /dev/null -w '%{http_code}\n' http://localhost/hub/login
curl -s -o /dev/null -w '%{http_code}\n' http://localhost:8480/hub/login
```

Use a GET, as above. `curl -I` sends a HEAD request, which the login page answers with 405.

## Updating the container

After changing the build files, copy them to `$HOME/tljh-container` and replace the container. This disconnects anyone
using the hub. Homes, data and the TLJH install are kept in `/srv/tljh`.

```bash
docker build -t tljh "$HOME/tljh-container" && docker rm -f tljh && bash "$HOME/tljh-container/scripts/run.sh"
```

For adding users and other everyday tasks, see [Day-to-day](../README.md#day-to-day) in the README.

## Folders and IDs

| Host | Container | Holds |
|---|---|---|
| `/srv/tljh/home` | `/home` | The hub users' homes |
| `/srv/tljh/opt` | `/opt/tljh` | TLJH itself and the users' Python environment |
| `/srv/tljh/data` | `/data` | Shared data, group netinv |

On first boot, `tljh-bootstrap` installs TLJH into `/opt/tljh`. On every boot, `tljh-users.sh` recreates the
hub users, and sets `/data` and `jupyter-netinv`'s home to group netinv, 2770, with a default ACL.

In rootless mode, container IDs are mapped into netinv's subordinate range (`grep netinv /etc/subuid`). With
a range that starts at 100000:

| In the container | On the host |
|---|---|
| root (0) | netinv (8480) |
| `jupyter-netinv` (8480) | 108479 |
| First other hub user (8481) | 108480 |
| Any ID *n* ≥ 1 | range start + *n* − 1 |

So the host's `netinv` and the container's `jupyter-netinv` are different IDs, although both are 8480 on
their own side.

- On the host, check ownership with `ls -ln`, not `ls -l`. Any names `ls -l` prints for mapped IDs are the
  host's and mean nothing.
- Don't have anyone `chown` the folders from the host. IDs outside the map show as `nobody` (65534) in the
  container, and the container can't change them.

## Troubleshooting

- **"Spawn failed" in the hub:** check the user's server log with
  `docker exec tljh journalctl -u jupyter-<name> -n 50 --no-pager`. `Permission denied` with
  `status=203/EXEC` means hub users can't reach `/opt/tljh`. `/srv/tljh/opt` must be owned by netinv, mode 755.
- **`curl` gives 200 on the server but browsers can't connect:** port 8480 isn't open in the firewall. Ask the
  sysadmin.
- **The container won't start:** check cgroup delegation first, with the `cgroup.controllers` command in
  step 1. `--memory` and `--cpus` limits need it too.
- **`systemctl --user` says "Failed to connect to bus":** `XDG_RUNTIME_DIR` isn't set, or linger is off. Run
  `source ~/.bashrc`, or use `sudo machinectl shell netinv@` for a full user session.
- **Images are missing after switching from root Docker:** rootless Docker has its own store in
  `~/.local/share/docker`. Build or pull them again.

## Uninstall

This removes rootless Docker with all its images and volumes. `/srv/tljh` is left alone.

```bash
systemctl --user disable --now docker
dockerd-rootless-setuptool.sh uninstall
rootlesskit rm -rf ~/.local/share/docker
```
