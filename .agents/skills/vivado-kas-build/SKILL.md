---
name: vivado-kas-build
description: Run kas/Yocto (AMD EDF) builds inside the Vivado
  2025.2 container with vivado-exec or ./setup.sh run - where the Yocto
  trees live, how to launch long builds, and which environment the
  container provides for bitbake. Use for kas build/checkout/shell calls
  that must run in the container, not on the host.
---

## Ground rules

- Yocto/kas work happens **inside** the container, in the bind-mounted
  `docker/workspace/` tree (host: `<repo>/docker/workspace/`); builds there
  persist across containers. Don't run kas on the host of this machine.
- `kas` is pip-installed in the image (`/usr/local/bin/kas`); bitbake comes
  from the checked-out kas layers, not from the image.
- `vivado-exec` sources the Xilinx environment by default - this is what
  historically made containerized EDF builds work through the interactive
  shell's `.bashrc`, and it is now explicit. Do not add `--no-env` to kas
  builds.
- `kas shell` (interactive) needs the exclusive session or `run -it` via
  `./setup.sh`; scripted entry points are:

```sh
vivado-exec --timeout 0 'cd workspace/<builder> && kas checkout <cfg>'
vivado-exec --workdir docker/workspace/<builder> 'kas build <cfg>'
```

## Long builds

- A full image build takes far longer than the exec default; give it a big
  `--timeout` or run it detached (background shell) and poll log files.
- Redirect bitbake output to a log file and tail on failure - never stream
  megabytes through the exec pipe. Put the logs under `~/workspace/logs/`:
  the container's `/tmp` dies with every vivado-exec call.
- One heavyweight job at a time on this host: no second full build, and no
  hardware-in-the-loop (HIL) flashing, while a build runs.

## Environment notes

- Home directory: `/home/<host-user>`; gitconfig, `.ssh`, and the
  `~/.Xilinx` bind come from the host automatically.
- `git` in the container uses `StrictHostKeyChecking accept-new` with
  `~/.ssh_internal` - handled by the image entrypoint.
- The image carries `libstdc++-14-dev` for the EDF Yocto setups (Ubuntu
  26.04 base); if a native build complains about `GLIBCXX`, check this
  first.
- Disk: builds live on `/` - `setup.sh doctor` warns below 250 GB free.
- Variable inspection: prefer `bitbake-getvar VAR [-r recipe]` over
  `bitbake -e` (which parses and prints the whole environment). Standalone
  multiconfig recipes need the mc prefix, e.g.
  `bitbake-getvar -r mc:<machine>-fsbl:fsbl-firmware SRC_URI`.
