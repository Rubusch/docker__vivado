# AGENTS.md - Vivado 2022.2 container project

Repo-local agent instructions for this checkout
(branch `xilinx-2022.2`). They apply to
OpenCode, Claude Code and Copilot agents working here.

## What this repo is

The docker container definition for AMD Vivado/Vitis 2022.2 (and the kas/Yocto
EDF builds that run inside it):

- `setup.sh` - entry point: `shell` (exclusive interactive session),
  `run` (parallel throwaway containers), `build`, `pull`, `doctor`, `help`.
- `docker/Dockerfile` - image build; the installer `RUN` step is cache
  critical (hours). **Everything added must go below it**, including LABEL
  and COPY instructions.
- `docker/entrypoint.sh`, `docker/xilinx-env`, `docker/.dockerignore` -
  runtime plumbing (silent entrypoint, quiet env loader, build context).
- PetaLinux **is installed** in this image (`/tools/petalinux/2022.2`,
  from `petalinux-v2022.2-*-installer.run` in `download/`); the env
  loader sources its settings.sh, so `petalinux-config` is on PATH.
- `tests/selftest.sh` - `static|mock|image|all` checks;
  `tests/mock-installer/` - fake installer fixture (see its README).
- `.agents/skills/` - skills (`vivado-exec`, `vivado-linux-run`,
  `vivado-kas-build`); `.claude/skills/` are symlinks to them;
  `CLAUDE.md` = `@AGENTS.md`.

## Commands agents must use

- One-shot container commands:
  `.agents/skills/vivado-exec/scripts/vivado-exec '<cmd>'` - never call
  `docker` directly.
- Sessions: `./setup.sh` / `./setup.sh run -- <cmd>`.
- Health: `./setup.sh doctor` (read-only).
- Tests: `tests/selftest.sh static`, `... mock`, `... image`, `... all`.

## Git rules (strict)

- **No commits** - local or upstream - unless the user explicitly asked.
- **No push.** **No branch changes**: no switching, adding or removing
  branches, unless ordered.
- Everything stays uncommitted in this checkout for the user to review;
  read-only git (`status`, `diff`, `log`) is always fine.

## Host rules (strict)

- No installs on the host (no apt, no host pip) and no host configuration
  changes unless the user explicitly authorized them.
- Docker images are the only host-side footprint:
  `vivado-2022.2` (production tag, treat as read-only),
  `vivado-2022.2-mocktest` (selftest fixture image),
  `vivado-2022.2-dev` (candidate builds).
- Never remove or re-tag the production image; promotion of a rebuilt image
  (`-dev` → `vivado-2022.2`) and the merge into the production checkout
  on this host are the user's manual steps.
- Do not touch the production checkout's working tree (it has uncommitted
  license-server edits).

## Runtime constraints

- Only **one hw_server / JTAG user per host** (TCP port 3121). Several
  parallel `vivado-exec`/`run` containers are fine.
- Only one heavyweight job at a time (full Vivado/kas build vs.
  hardware-in-the-loop work); builds saturate CPU and I/O.
- The image is user-agnostic: the entrypoint provisions the calling
  account (`RUN_USER`/`RUN_UID`/`RUN_GID`, handed over with `setpriv`) and
  legacy `-u UID:GID` callers self-register; one image serves any host uid.
- Nothing builds implicitly: a missing image is exit 65 →
  `./setup.sh build` or `./setup.sh pull` (pull requires
  `VIVADO_PULL_IMAGE` and overwrites the local tag).

## Relation to the global skill

The host may provide a frozen global skill and exec wrapper (for the
production checkout) that declare the container definition stable. Inside
this dev checkout the local skills above supersede them: the definition
here is actively being reworked, and `vivado-exec` is the local counterpart
of the frozen wrapper. Updating the global skill and global agent
instructions after promotion remains the user's step.

## Style

- Keep scripts bash, `bash -n`-clean; `setup.sh` must keep working when
  invoked via `/bin/sh` (it re-execs itself under bash).
- No banner echoes on machine-parseable paths (entrypoint, vivado-exec).
- Redirect long build logs to files; tail on failure.
