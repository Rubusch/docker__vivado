[![License: GPL v3](https://img.shields.io/badge/License-GPL%20v3-blue.svg)](https://www.gnu.org/licenses/gpl-3.0.html)

# Docker containers for AMD Vivado™, Vitis™ & PetaLinux®

Ready-to-build containers for the AMD/Xilinx FPGA tools, **one git branch per
AMD release** — from Vivado 2020.1 to 2026.2. Each branch pins its own
`docker/Dockerfile` and a matching `setup.sh` launcher, so an old project
keeps building on its era's toolchain while you try the newest release in a
second checkout.

## Quickstart

```
git clone -b xilinx-2026.2 https://github.com/Rubusch/docker__vivado.git
cd docker__vivado
# put the AMD installer into download/ (see "Getting an AMD installer")
./setup.sh build      # once, ~2-3 h; or ./setup.sh pull for a prebuilt image
./setup.sh shell      # interactive session, exclusive by design
```

## Releases

| Branch / tag    | Vivado  | Ubuntu base | PetaLinux baked into image  |
|-----------------|---------|-------------|-----------------------------|
| [xilinx-2020.1](https://github.com/Rubusch/docker__vivado/tree/xilinx-2020.1) | 2020.1 | 18.04 | yes                         |
| [xilinx-2020.2](https://github.com/Rubusch/docker__vivado/tree/xilinx-2020.2) | 2020.2 | 18.04 | yes                         |
| [xilinx-2020.3](https://github.com/Rubusch/docker__vivado/tree/xilinx-2020.3) | 2020.3 | 18.04 | yes                         |
| [xilinx-2021.1](https://github.com/Rubusch/docker__vivado/tree/xilinx-2021.1) | 2021.1 | 20.04 | yes                         |
| [xilinx-2021.2](https://github.com/Rubusch/docker__vivado/tree/xilinx-2021.2) | 2021.2 | 20.04 | yes                         |
| [xilinx-2022.1](https://github.com/Rubusch/docker__vivado/tree/xilinx-2022.1) | 2022.1 | 20.04 | yes                         |
| [xilinx-2022.2](https://github.com/Rubusch/docker__vivado/tree/xilinx-2022.2) | 2022.2 | 20.04 | yes                         |
| [xilinx-2023.1](https://github.com/Rubusch/docker__vivado/tree/xilinx-2023.1) | 2023.1 | 22.04 | yes                         |
| [xilinx-2023.2](https://github.com/Rubusch/docker__vivado/tree/xilinx-2023.2) | 2023.2 | 22.04 | yes                         |
| [xilinx-2024.1](https://github.com/Rubusch/docker__vivado/tree/xilinx-2024.1) | 2024.1 | 22.04 | yes                         |
| [xilinx-2024.2](https://github.com/Rubusch/docker__vivado/tree/xilinx-2024.2) | 2024.2 | 22.04 | no — use Yocto/kas instead  |
| [xilinx-2025.1](https://github.com/Rubusch/docker__vivado/tree/xilinx-2025.1) | 2025.1 | 24.04 | no — use Yocto/kas instead  |
| [xilinx-2025.2](https://github.com/Rubusch/docker__vivado/tree/xilinx-2025.2) | 2025.2 | 24.04 | no — use Yocto/kas instead  |
| [xilinx-2026.1](https://github.com/Rubusch/docker__vivado/tree/xilinx-2026.1) | 2026.1 | 24.04 | no — use Yocto/kas instead  |
| [xilinx-2026.2](https://github.com/Rubusch/docker__vivado/tree/xilinx-2026.2) | 2026.2 | 26.04 | no — use Yocto/kas instead  |

## This branch (`main`)

`main` is documentation only and intentionally **not buildable** — running
`./setup.sh` here prints the available release branches and exits. Check out
a release branch (or its `v<version>` tag) to build:

```
git switch xilinx-2026.2
```

## Getting an AMD installer

Nothing downloads during the image build; you provide the installer and drop
it into `download/` (override the directory with `DOWNLOADDIR`, absolute
paths and symlinks to a single installer directory are fine):

- **SFD full offline installer** (`.tar` / `.tar.gz`, ~100 GB): built with
  **no AMD account and no credentials** — the recommended path.
- **Web installer** (`*_Lin64.bin`): export `XILINXMAIL` and `XILINXLOGIN`
  for the build session (they are passed as build secrets, never stored in
  the image).

AMD renamed the archives over the years (`Xilinx_Unified_*` up to 2023.2,
`FPGAs_AdaptiveSoCs_Unified_*` from 2024.1); each branch's README and
`setup.sh` know the exact filename pattern of their release.

## Using `setup.sh`

| Command | What it does |
|---|---|
| `./setup.sh shell` | exclusive interactive session (login shell) |
| `./setup.sh run -- <cmd>` | throwaway container for one command, may run in parallel |
| `./setup.sh run --timeout 0 -- <cmd>` | no time limit (default is 300 s; exit 124 on timeout) |
| `./setup.sh run --workdir DIR -- <cmd>` | explicit working dir; by default you start in the container home |
| `./setup.sh build` | builds `vivado-<version>` from `docker/Dockerfile` (needs BuildKit) |
| `./setup.sh build --force` | rebuild ignoring the cache |
| `./setup.sh pull` | fetch a prebuilt image (`VIVADO_PULL_IMAGE=repo:tag`) |
| `./setup.sh doctor` | read-only health check of an existing image |

A missing image is never built implicitly: commands exit 65 and tell you to
run `build` or `pull`. `docker/` is the only mount point — `workspace/`
inside it appears at `/home/<user>/workspace` (unmounted = the container
cannot trash your host checkout).

## Container features

- **Your identity inside:** the entrypoint provisions the calling host
  account (`RUN_USER`/`RUN_UID`/`RUN_GID`, auto-detected) and hands the
  command over with `setpriv` — files written to mounts are owned by *you*,
  `$HOME` is `/home/<user>`, and one image serves any host uid.
- **GUIs and X11:** `vivado` (the IDE) works over X11 forwarding; license
  wizards included.
- **PetaLinux** settings preloaded per shell (branches up to 2024.1).
- **distrobox-friendly:** the entrypoint honors a preset `$HOME` and stays
  silent on stdout, so `distrobox create` and friends parse output cleanly.
- **Licensing:** `docker/configs/.petalinux-sys.env` is mounted into the
  container home on every start — set e.g.
  `XILINXLICENSE_SERVER="5053@localhost"` there for a floating WebPACK/
  feature license; or pass `--licence` interactively.
- **Agent-ready:** every branch ships skills in `.agents/skills/` —
  `vivado-exec` (one-shot commands), `vivado-linux-run` (long Linux
  builds), `vivado-kas-build` (kas/Yocto) — plus `AGENTS.md`, so AI coding
  agents can drive the container without guessing.

## Testing

Each branch carries a selftest harness — no AMD installer or hours-long
build required:

```
tests/selftest.sh static   # contract checks, no containers
tests/selftest.sh mock     # real Dockerfile + fake installer fixture (minutes)
tests/selftest.sh image    # read-only checks against your built image
```

## Expectations

A full build consumes ~100 GB of installer plus ~140 GB of image and takes
2–3 hours — including up to an hour of **silent image-layer export** at the
end. That is normal; let it run. Only one hw_server/JTAG user per host
(TCP port 3121).

## License

The container scaffolding (scripts, Dockerfiles, configs, tests) is
GPL-3.0 — see [LICENSE](LICENSE). The AMD tools themselves arrive via
AMD's own EULA and are not redistributed by this repository; using the
container to build commercial products does not affect the licensing of
your designs, sources, or bitstreams.

Not affiliated with AMD. Vivado, Vitis, PetaLinux and Xilinx are trademarks
of their respective owners.
