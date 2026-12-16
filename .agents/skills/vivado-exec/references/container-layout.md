# Container layout and environment (2024.1 image)

Reference for `vivado-exec`, `vivado-linux-run` and `vivado-kas-build` work.
Verified against the production image `vivado-2024.1`.

## Install layout

This branch uses the **pre-2025 layout**: one directory per tool, the
version below it (2025+ releases flip the two levels). The env loader
`/usr/local/etc/xilinx-env.sh` handles both layouts, plus the optional
PetaLinux environment.

```
/tools/Xilinx/
├── Vivado/2024.1/   settings64.sh, bin/vivado
├── Vitis/2024.1/    settings64.sh, bin/{vitis,xsdb,xsct,hw_server,
│                    bootgen,v++,vitis-run}
├── DocNav/2024.1/
/tools/petalinux/2024.1/     settings.sh, bin/petalinux-* (PetaLinux)
/tools/Xilinx/.mock          present only on mock-installer builds
/usr/local/bin/entrypoint.sh config sync + ownership fix, then exec
/usr/local/etc/xilinx-env.sh quiet env loader (new images only)
/usr/local/bin/kas           pip-installed kas (real in mock images too)
```

Sourcing `Vivado/settings64.sh` pulls in the Vitis environment as well:
after it, both `vivado` and `xsdb` resolve. It prints nothing.

## Runtime contract

- The image is user-agnostic: built with a neutral account (`xilinx`,
  1000:1000), started as root; the entrypoint provisions the caller
  (`RUN_USER`/`RUN_UID`/`RUN_GID`/`RUN_HOME`, passed by `setup.sh` from
  `id`) and hands over with `setpriv`, so one image serves any host uid.
  `RUN_UID=0` stays root; legacy `-u UID:GID` callers (no root at start)
  self-register the uid in `/etc/passwd`/`/etc/group` (mode 0666).
- Home is `/home/<user>`; login shells load the tools environment only
  with `VIVADO_AUTOENV=1` (`/etc/profile.d/zz-xilinx-env.sh`).
- Binds: `docker/configs → /tmp/host_configs` (entrypoint copies dotfiles),
  `docker/workspace → /home/<user>/workspace`,
  `docker/configs/.Xilinx → /home/<user>/.Xilinx`, plus `.gitconfig`,
  `.ssh`, `.Xauthority` when present (all read-only). Top-level mount
  directories are chowned to the runtime user (never recursively).
- `--net host --group-add 20`, plus `--privileged` unless
  `VIVADO_PRIVILEGED=0`; this branch additionally always runs with
  `--security-opt seccomp=unconfined --security-opt apparmor=unconfined`
  (historic 2024.x default) - USB-JTAG works; hw_server listens on
  port 3121, one user per host.
- PetaLinux is part of this image: the loader sources
  `/tools/petalinux/<version>/settings.sh` (sets `$PETALINUX`, prepends its
  `bin/` to PATH), so `petalinux-config` resolves without extra steps;
  `~/.petalinux-sys.env` (from `docker/configs/`) is sourced too.
- Non-interactive `bash -c` never reads `.bashrc`; `vivado-exec` therefore
  sources `/usr/local/etc/xilinx-env.sh` (fallback: first settings64.sh in
  either install layout) before the payload.
- Images built before this restructure print entrypoint banners
  (`=== ... ===`) on stdout and have no `org.opencontainers.image.revision`
  label; `doctor` flags both.

## Mock images

Built via `tests/mock-installer` (see its README): same Dockerfile code
path, fake `xsetup`, `/tools/Xilinx/.mock` marker, tool stubs are echo
scripts - `vivado -version` works, synthesis does not.
