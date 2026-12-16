[![License: GPL v3](https://img.shields.io/badge/License-GPL%20v3-blue.svg)](https://www.gnu.org/licenses/gpl-3.0.html)

Container definition and launcher for the AMD Vivado/Vitis tools (used for
FPGA work and the kas/Yocto EDF builds). `setup.sh` builds and runs the
image; `.agents/skills/` document the agent-facing workflows (`vivado-exec`,
`vivado-linux-run`, `vivado-kas-build`).

Each AMD release lives on its own git branch; this branch provides
**2024.1**. The image tag (`vivado-<version>`) and the installer filename
pattern are derived from `ARG XILINXVERSION` in `docker/Dockerfile`.

## Requirements
- An AMD installer, placed in `download/` (override with `DOWNLOADDIR`,
  absolute paths allowed) - one of:
  - the **SFD full offline installer** `FPGAs_AdaptiveSoCs_Unified_<version>_<build>.tar.gz`
    (~100 GB, no login needed during build), or
  - the **web installer** `FPGAs_AdaptiveSoCs_Unified_*_Lin64.bin` plus a
    Xilinx account: export `XILINXMAIL` and `XILINXLOGIN` for the build
    session (they are not stored inside the image)
  - additionally the **PetaLinux installer** `petalinux-v<version>-*-installer.run`
    (required on this branch, see PetaLinux below)
- Docker with BuildKit (`docker build` must support `--build-context`/`--secret`)
- Disk: installer (~100 GB) + image (~160 GB) + overlay headroom; keep
  ~300 GB free during the build
- A Linux build host

## Build
```
$ mkdir ./download && cp <Downloads>/<installer file> ./download
$ export XILINXMAIL=my.email@company.com XILINXLOGIN='password123'   # web installer only
$ ./setup.sh build          # add --force to rebuild an existing image
```
Build explicitly - nothing builds implicitly (a missing image is an error,
not a multi-hour surprise). Expect 2-3 hours for a from-scratch build.

The installer `RUN` in the Dockerfile is cache critical: keep any new
Dockerfile instructions below it. The build args `USER`/`DOXXXER_UID`/
`DOXXXER_GID` (defaults `xilinx`/1000/1000) bake a neutral build user; the
actual runtime user is provisioned at container start, not at build time.
The image tag is `vivado-<version>`; override with `VIVADO_IMAGE=...`.

## Usage

Interactive session (exclusive - the container name is fixed, a second
session fails with docker's "is already in use"):
```
$ ./setup.sh                # same as: ./setup.sh shell
(docker)$ vivado &
(docker)$ xsdb
(docker)$ exit
```

Throwaway containers for scripts and CI - any number in parallel:
```
$ ./setup.sh run -- vivado -mode batch -source design.tcl
$ ./setup.sh run --label nightly --workdir docker/workspace/mybuild -- kas build <cfg>
```

One-shot commands with the Xilinx environment preloaded (agent entry point):
```
$ .agents/skills/vivado-exec/scripts/vivado-exec 'vivado -version'
$ echo 'sdtgen --help' | .agents/skills/vivado-exec/scripts/vivado-exec
```

Other commands:
```
$ ./setup.sh doctor         # read-only environment checks (mock image detected)
$ ./setup.sh pull           # requires VIVADO_PULL_IMAGE; overwrites local tag
$ ./setup.sh help
```

The directory _workspace_ is mounted into the docker container. Content in
the _workspace_ folder thus persists when exiting the container.

## Runtime user model
The entrypoint starts as root, provisions the calling account and hands
over with `setpriv` - so **any host uid works with one shared image**, and
files created in bind mounts carry the host uid/gid:

| variable | default | meaning |
|---|---|---|
| `RUN_USER`  | baked build user (`ENV BUILD_USER`) | account name to run as |
| `RUN_UID` / `RUN_GID` | baked user's ids | ids to run as; `RUN_UID=0` stays root |
| `RUN_GROUPS` | unset | extra supplementary groups for the handover |
| `RUN_HOME`  | `/home/$RUN_USER` | home directory |
| `RUN_UMASK` | unset | umask before starting the command |

`setup.sh` passes your own `id` values by default. Details:

- Bare `docker run` without `RUN_*` runs the baked user (`xilinx`, 1000).
- Legacy callers that start the container with `-u UID:GID` (no root):
  the entrypoint self-registers the uid by appending `/etc/passwd` and
  `/etc/group` lines (mode 0666 by design), so `id`, `$HOME` and `sudo`
  work. Every runtime user has passwordless sudo - this is a single-purpose
  build container.
- `--privileged` exists for JTAG/hw_server device access; set
  `VIVADO_PRIVILEGED=0` for build-only work (`--net host` stays:
  node-locked licenses check the MAC). This branch additionally always
  runs with `--security-opt seccomp=unconfined --security-opt
  apparmor=unconfined` (historic 2024.x default).

## PetaLinux
This branch also installs **PetaLinux** into the image. Its installer,
`petalinux-v<version>-*-installer.run`, must sit in `download/` beside the
Vivado installer - the build aborts when it is missing (the selftest mock
fixtures provide a stub). PetaLinux lands in `/tools/petalinux/<version>/`
and is loaded automatically: the environment loader
(`/usr/local/etc/xilinx-env.sh`) sources its `settings.sh`, so
`petalinux-config` and friends are on PATH in `./setup.sh shell` sessions.
Environment and license-server variables live in
`docker/configs/.petalinux-sys.env` (this branch exports `PETALINUX_2024_1`
there).

## Licensing
The image ships no license key; the tools find their license through the
runtime environment. The files in `docker/configs/` are synced into the
container's home on every start, so editing `.petalinux-sys.env` takes
effect without a rebuild (keep local server names out of git):

```sh
export XILINXD_LICENSE_FILE=27000@license.example.com   # floating server
# or
export XILINXD_LICENSE_FILE=/separate/mounted/Vitis.lic # license file
```

The AMD EULA texts for what is installed live inside the image at
`/tools/Xilinx/xic/data/images/pdm/unified_xilinx_eulas.txt`. This project
is not affiliated with AMD; the AMD installer EULA applies to downloading
and installing the tools.

## Distrobox
The image works as a distrobox container (docker backend; podman not
tested). `distrobox create --start` needs no network here: the packages
distrobox installs on first start (`xauth`, `openssh-client`,
`libnss-myhostname`, `xdelta3`) are pre-installed, and `/var/log/lastlog`
is absent so even large AD uid ranges create no sparse-file surprise.
To get the AMD tools environment in the login shell, create the box with
`--env VIVADO_AUTOENV=1` (opt-in `/etc/profile.d/zz-xilinx-env.sh`).

## Tests
```
$ tests/selftest.sh static    # repo/contract checks, no containers
$ tests/selftest.sh all       # static + mock-installer container tests (minutes)
$ tests/selftest.sh image     # read-only checks against the real image
$ SELFTEST_SYNTH=1 tests/selftest.sh image   # adds a WebPACK synth smoke
```
`tests/mock-installer/` builds a fake AMD installer, so container behavior
(runtime user model, entrypoint, env loading) can be tested in minutes
without touching the production image.

## Issues

```
$ vivado &
$ ERROR: Vivado Design Suite cannot be launched because a valid license was not found. Visit the Vivado Licensing page to choose and generate the right license.
```

Either generate a floating license and register it, or register the
licensing server in `docker/configs/.petalinux-sys.env` (see Licensing
above). Constraints: only one hw_server/JTAG user per host (port 3121).
