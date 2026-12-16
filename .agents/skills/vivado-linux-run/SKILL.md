---
name: vivado-linux-run
description: Run interactive or long-lived Linux sessions in the Vivado
  2023.2 container (./setup.sh shell and ./setup.sh run) - exclusive
  shell session, parallel throwaway containers, tmux/screen for multi-hour
  GUI or console work, X11 and JTAG constraints. Use when one vivado-exec
  call is too short for the job.
---

## Two ways to get a shell

| Command | What you get |
|:--|:--|
| `./setup.sh` or `./setup.sh shell` | **exclusive** interactive session (fixed container name `vivado-<version>`); a second one fails with docker's "is already in use" (rc 75 in the global exec wrapper) |
| `./setup.sh run [opts] -- CMD` | fresh throwaway container, removed on exit; any number in parallel |

`./setup.sh run` options: `--label TEXT`, `--cidfile FILE`,
`--workdir DIR` (host paths under `docker/workspace/` map into the
container). The script never builds an image implicitly; a missing image is
exit 65.

## Choosing

- One command, machine-parseable output → `vivado-exec` (see that skill).
- Conversational debugging, Vivado GUI, `./setup.sh` menu flows → the
  exclusive `shell`.
- Multi-hour console work you want to detach from (synthesis, Vivado Tcl
  shell) → start `screen`/`tmux` inside the shell session.
- Anything an agent orchestrates → `vivado-exec` or `run`, never the
  exclusive shell (agents must not fight a human for the one session name).

## Constraints

- One hw_server / JTAG consumer per host (port 3121); `setup.sh doctor`
  warns when 3121 is busy.
- X11 GUI tools need `DISPLAY` + `~/.Xauthority` + `/tmp/.X11-unix` on the
  host (doctor reports them); `--net host` is baked into `setup.sh`
  (licensing) and `--privileged` too for USB/JTAG - drop the latter with
  `VIVADO_PRIVILEGED=0` for build-only work.
- Everything under `/home/<user>/workspace` is the bind-mounted host
  directory `docker/workspace/` - builds there persist; anything else dies
  with the run container.
- The image is user-agnostic: the entrypoint provisions the caller's
  `RUN_UID`/`RUN_GID` at start (any host uid, one shared image); legacy
  `-u UID:GID` callers self-register the uid instead.

## Housekeeping

- `./setup.sh doctor` - read-only environment report (image, labels, mock
  marker, tools on PATH, disk headroom, busy hw_server, live containers).
- Orphaned selftest/run containers: `docker ps --filter
  label=vivado` lists them; kill by id, never prune blindly.
