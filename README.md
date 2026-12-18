# TLJH container

Runs [The Littlest JupyterHub](https://tljh.jupyter.org) (TLJH) inside a Docker container, as a
shared Jupyter server for notebook projects such as netinv. The host can be Oracle Linux 8/9 or
Ubuntu.

## Docs

| Doc | Covers |
|---|---|
| [docs/rootless-docker-sysadmin.md](docs/rootless-docker-sysadmin.md) | For the Linux sysadmin: the `netinv` user, packages, `/srv/tljh` folders and firewall |
| [docs/rootless-docker-container.md](docs/rootless-docker-container.md) | For the TLJH admin: rootless Docker and the TLJH container, run as netinv |
| [docs/sudo-netinv.md](docs/sudo-netinv.md) | For the sysadmin: letting admins run commands as netinv with sudo |

**Rootless Docker replaces `scripts/install-root-docker.sh`.** For a new install, the sysadmin follows the first doc,
then the TLJH admin follows the second.
`scripts/install-root-docker.sh` and the rest of this README still describe the root-Docker setup.


# ** if you want to use "normal" Docker running as root ** 
## First install (root Docker)

1. Copy this folder to the server, for example `$HOME/tljh-container`.
2. Run the installer from that folder:
   ```bash
   sudo scripts/install-root-docker.sh
   ```
   It:
   - installs Docker if it is missing
   - creates the `netinv` group and user (both ID 8480) and the `/srv/tljh` folders
   - adds you to the `docker` and `netinv` groups (log out and back in to use them)
   - builds the image and starts the container
3. Watch the first boot. It installs TLJH and the Python packages, which takes a few minutes:
   ```bash
   docker exec -it tljh journalctl -fu tljh-bootstrap
   ```
4. Browse to `http://<server>:8480` and log in as **`netinv`**, the admin. Your first login sets
   the password.

Re-running `scripts/install-root-docker.sh` is safe. It rebuilds the image and replaces the container, and everything
that matters is kept on the volumes under `/srv/tljh`.

## Day-to-day

Run these from this folder on the server (`$HOME/tljh-container`).

| Task | Command |
|---|---|
| Add a hub user | `scripts/add-user.sh alice`, then they log in as `alice` and set a password |
| Shell in the container | `scripts/console.sh` |
| Container logs | `scripts/logs.sh` |
| Apply an edited `requirements.txt` | `scripts/install-python-libs.sh` |
| Rebuild from scratch | `scripts/build.sh --no-cache && scripts/remove.sh && scripts/run.sh` |

A **new** container installs `requirements.txt` on its first boot. An edited `requirements.txt` only
reaches the running container through `scripts/install-python-libs.sh`.

## Copying data to the server

Run `scripts/send-data.sh` from the Mac (or any machine with ssh to the server). It copies files or
folders into the container's `/data`:

```bash
scripts/send-data.sh <folder under /data> <file or folder>...
scripts/send-data.sh netinv/data/raw ~/Downloads/SolarWinds_Report_Node_Inventory-NetOps-2026-12-15.xlsx
```

It streams a tar over ssh into `docker cp`, run as netinv against its rootless Docker. Then, inside the
container, it gives the copied files to root and the `netinv` group (folders 2770, files 660), and
lists them.

Don't rsync or scp into `/srv/tljh/data` on the host. Under rootless Docker, host-owned files there have
IDs outside the container's mapping and show up as `nobody`, which the container can't fix.

Your ssh account needs passwordless sudo to netinv ([docs/sudo-netinv.md](docs/sudo-netinv.md)).
Settings: `TLJH_HOST` (ssh alias, default `netinv`), `TLJH_CONTAINER`, `TLJH_DOCKER_USER`.

## Paths

**Files in this folder**

| File | Purpose |
|---|---|
| `scripts/install-root-docker.sh` | Host installer: Docker, group and user, folders, build and run |
| `Dockerfile` | Ubuntu 24.04 with systemd; user and group IDs from 8481 up |
| `scripts/run.sh` | The `docker run` command, with port and volumes |
| `rootfs/tljh-users.sh` / `.service` | Every boot: rebuild the Linux accounts and set shared permissions |
| `rootfs/tljh-bootstrap.sh` / `.service` | First boot of a new container: install TLJH and the Python packages |
| `requirements.txt` | Python packages for the notebooks |
| `scripts/send-data.sh` | Run on the Mac: copy files into the container's `/data` |
| Other files in `scripts/` | Helper commands: see Day-to-day |
| `scripts/run-mac.sh` | Run the container on a Mac for testing (home volume only) |

**Host volumes**

| Host | Container | Contents | Permissions |
|---|---|---|---|
| `/srv/tljh/home` | `/home` | Users' home folders, `jupyter-<name>` | `root:root 755` |
| `/srv/tljh/home/jupyter-netinv` | `/home/jupyter-netinv` | The admin's notebooks, shared with the `netinv` group | `netinv:netinv 2770` + ACL |
| `/srv/tljh/opt` | `/opt/tljh` | The TLJH install (see below) | `root:root 755`; notebook users must be able to read and run it |
| `/srv/tljh/data` | `/data` | Shared data: source exports and outputs | `root:netinv 2770` + ACL |

**Inside the container**

| Path | Contents |
|---|---|
| `/opt/tljh/user` | Shared Python environment for every user (`bin/pip`, `bin/python`) |
| `/opt/tljh/config/config.yaml` | Hub settings: admins, allowed users, `netinv` group members |
| `/opt/tljh/state` | Hub database and first-login passwords |
| `/usr/local/share/tljh/requirements.txt` | The `requirements.txt` baked into the image |
| `/usr/local/sbin/tljh-users.sh`, `tljh-bootstrap.sh` | The boot scripts |
| `/var/lib/tljh-bootstrap/.installed` | First-boot marker. It is inside the container, so a new container installs again |

**Users and IDs**

| Name | ID | Notes |
|---|---|---|
| `netinv` group | 8480 | All hub users and the host admin; owns `/data` |
| `jupyter-netinv` (container) / `netinv` (host) | 8480 | Hub admin. The host user has no login shell |
| Other hub users, `jupyter-<name>` | 8481 and up | Created by TLJH at first login, clear of the host's own users |

Linux accounts inside the container don't survive the container being replaced, so `tljh-users.sh`
recreates them on every boot from the user and group IDs on their home folders.

**Shared links in each home**

JupyterLab can't browse above a user's home, so `tljh-users.sh` gives every hub user a link to each
shared project folder. The list is `SHARED_LINKS` at the top of the script, currently
`netinv:/data/netinv`.
- Users who already exist get any missing link on boot. A real file or folder with the same name is
  left alone.
- New users get the links through `/etc/skel`, which the script sets on every boot.

Projects install themselves under `/data/<project>`. netinv's release script also adds its own
settings to `/opt/tljh/config/jupyterhub_config.d/netinv.py`.

## License

MIT. See [LICENSE](LICENSE).
