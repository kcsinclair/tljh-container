# Running commands as the netinv user

How to let people run commands as the `netinv` service account with `sudo -u netinv <command>`,
without a password and without giving them root.

This is standard Linux sudo. It works the same on Ubuntu, Debian, RHEL, Rocky and Alma.

## The sudoers file

```
# /etc/sudoers.d/netinv
# Let members of netinv-ops run anything as the netinv service account, without a password. Not as root.
%netinv-ops ALL=(netinv) NOPASSWD: ALL
```

What matters is the RunAs list: `(netinv)`, not `(ALL)`. Members can act as netinv and nothing else.

## Setup

```bash
sudo groupadd netinv-ops
sudo usermod -aG netinv-ops <user>       # the change applies at their next login
sudo visudo -f /etc/sudoers.d/netinv     # paste the line above; visudo writes it as mode 0440
sudo visudo -c                           # check the whole sudoers config
chmod 0440 /etc/sudoers.d/netinv         # make sure it is 0440
sudo -l -U <user>                        # should show: (netinv) NOPASSWD: ALL
```

- Always edit with `visudo`. A syntax error in a hand-edited file can break sudo for everyone.
- Name the file without a `.` or `~`. sudo skips files in sudoers.d whose names contain either.
- `/etc/sudoers` already reads sudoers.d on all these distros. Older files say `#includedir /etc/sudoers.d`;
  the `#` there is part of the syntax, not a comment.
- Using a group means access is granted or removed with `usermod` / `gpasswd -d`, with no sudoers edits.

## How granular does it need to be?

Usually not more granular than `ALL`.

- **`(netinv) NOPASSWD: ALL`**: the user can do anything netinv can, and nothing as root. That is fine as
  long as netinv is an ordinary service account with no sudo rights of its own.
- **The real exposure is netinv's secrets.** The user can read netinv's `.env`, which holds the ServiceNow
  credentials and the CiscoIQ token. Only grant this to people who may see those.
- **Restricting to certain commands only helps if none of them can run arbitrary code.** Allowing `uv`,
  `python`, `papermill`, `jupyter`, `bash`, `vim` or `less` is effectively the same as `ALL`, because each
  can start a shell or run code. Wildcards in arguments are easy to get around too.

For a real limit, allow only fixed wrapper scripts. They should be owned by root and not writable by netinv:

```
%netinv-ops ALL=(netinv) NOPASSWD: /usr/local/bin/netinv-pull "", /usr/local/bin/netinv-status ""
```

The `""` means no arguments are allowed.

## Using it

```bash
sudo -u netinv <command>        # one command
sudo -u netinv -H <command>     # one command, with HOME set to netinv's
sudo -iu netinv                 # login shell as netinv: its HOME and profile, so uv and .env resolve
```

- **HOME:** Ubuntu 19.10 and later, and RHEL, set HOME to netinv's for `sudo -u netinv`. Older Debian and
  Ubuntu keep the caller's HOME, so use `-H` or `-i` when the command depends on `~`.
- **Login shell:** `sudo -iu netinv` fails if netinv's shell is `/usr/sbin/nologin`. Run single commands
  instead, or force a shell with `sudo -u netinv -H bash -l`.

## Audit

Every command run through sudo is logged:

- Debian and Ubuntu: `/var/log/auth.log`
- RHEL, Rocky and Alma: `/var/log/secure`
- Either: `journalctl _COMM=sudo`

## The TLJH container

The container runs on netinv's rootless Docker, so anyone who can become netinv also controls the container.
No `docker` group membership is needed, and nobody should be given it.

```bash
sudo -iu netinv                 # its ~/.bashrc points docker at the rootless daemon
docker exec -it tljh bash       # root inside the container
```

- **What this gives them:** root inside the container, so they can read and change every hub user's files,
  the shared data and the hub's settings. On the host, they still only have netinv's rights, not root's.
- **Who to add to `netinv-ops`:** only people you trust with all of that, as well as with netinv's secrets.
  People who just use notebooks need a hub login, not sudo.
- **To allow only certain container tasks,** use fixed wrapper scripts, as described above, in place of
  `ALL`. Don't allow `docker` itself, because it gives full control of the container. A wrapper has to set
  `DOCKER_HOST=unix:///run/user/8480/docker.sock`, because sudo doesn't load netinv's `~/.bashrc` for it.

For the setup, see [rootless-docker-container.md](rootless-docker-container.md).
