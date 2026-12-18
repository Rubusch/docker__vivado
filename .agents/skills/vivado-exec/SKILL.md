---
name: vivado-exec
description: Run commands inside the AMD Vivado/Vitis 2023.2 container
  with the repo-local vivado-exec script. Use for any one-shot Vivado, Vitis,
  SDT (sdtgen/lopper), bootgen or kas/bitbake command in this checkout;
  each call is a fresh container, parallel-safe, with the Xilinx
  environment preloaded.
---

## Container access

- `vivado-exec '<shell command>'` (script:
  `.agents/skills/vivado-exec/scripts/vivado-exec`).
  One payload argument, or the payload on stdin. Quoting deep? Use
  `bash -c "..."` inside the payload.
- Each call starts a **fresh throwaway container** (`./setup.sh run`) and
  removes it on exit. Only files persist; `cd` and exported variables do not
  survive between calls - chain dependent steps with `&&` in one invocation.
- Only `~/workspace` (= `docker/workspace/` in this checkout) and the dotdirs
  under home are bind-mounted: writes to the container's `/tmp` (or anywhere
  else outside those mounts) are lost when the call ends. Stage scratch files
  under `~/workspace`, not `/tmp`.
- Parallel calls are safe: every run container gets its own name. The
  interactive session (`./setup.sh`, exclusive container name) never collides
  with them and refuses to start twice.
- stdout/stderr are merged and passed through; the payload's exit code is the
  wrapper's exit code. On timeout the exit code is **124**.
- The Xilinx environment (`settings64.sh` semantics: `XILINX_VIVADO`,
  `XILINX_VITIS`, `PATH`, `PYTHONPATH`) is sourced **by default**, exactly
  like an interactive shell. Use `--no-env` only for raw probes.

## Common invocations

```sh
vivado-exec 'vivado -version'
vivado-exec 'xsdb -e "puts [lindex [jtag targets] 0]"'   # needs hw_server
echo 'sdtgen --help' | vivado-exec
vivado-exec --timeout 3600 'cd <dir> && kas build <cfg>'
vivado-exec --workdir docker/workspace/mybuild 'ls -la'   # host path translation
vivado-exec --dry-run 'echo hi'                            # show the command
```

## Options

| Option | Effect |
|:--|:--|
| `--image NAME` | override image (env `VIVADO_IMAGE` also works) |
| `--timeout SECS` | SIGINT → TERM → KILL the container, then exit 124; `0` or omitted = no timeout |
| `--label TEXT` | label the run container (visible in `docker ps`, `doctor`) |
| `--workdir DIR` | `-w`; default is the container home (`/home/$USER`); relative DIRs resolve against the caller's directory, host paths under `docker/workspace/` map to the container |
| `--no-env` | skip sourcing the Xilinx environment |
| `--dry-run` | print the constructed command, start nothing |

Exit codes: payload rc; `2` usage, `64` missing option value, `65` image
missing (run `./setup.sh build`/`pull`), `124` timeout, `125` wrapper error.

## Hard rules

- Never call `docker` directly from an agent here; go through `vivado-exec`
  or `./setup.sh`. The image name may be overridden with `VIVADO_IMAGE`
  (e.g. `vivado-2023.2-mocktest` for test builds).
- **Only one hw_server / JTAG user per host** (TCP port 3121). Several
  `vivado-exec` synthesis runs in parallel are fine; two hardware-server
  users are not.
- Long builds (kas/bitbake, synth) belong in the background with generous or
  no `--timeout`; the container, not the tools, is what the timeout kills.
- Heavyweight jobs are exclusive: do not run a full Vivado build in parallel
  with hardware-in-the-loop (HIL) flashing on this host.
- `setup.sh`/this script never build the image implicitly. A missing image is
  an error (rc 65), never a surprise hours-long rebuild.

See `references/container-layout.md` for the install layout and environment
details.
