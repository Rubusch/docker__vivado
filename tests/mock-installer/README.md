# mock-installer - fake AMD installer for fast container selftests

A permanently kept test fixture. It lets `docker/Dockerfile` run its real
installer code path (find tar → extract → `xsetup -b ConfigGen` via expect
→ rewrite `Destination=` → `xsetup --batch Install`) without downloading or
installing the ~50 GB AMD SFD, so a selftest image builds in minutes on top
of the buildx apt cache.

Nothing in `setup.sh` or the Dockerfile knows about mocks. The mock is
selected purely through the two existing knobs:

```sh
DL=$(mktemp -d /tmp/opencode/mockdl.XXXX)
tests/mock-installer/make-fixture-tar.sh "$DL"
VIVADO_IMAGE=vivado-2025.2-mocktest DOWNLOADDIR="$DL" ./setup.sh build
```

The tar is named `FPGAs_AdaptiveSoCs_Unified_SDI_<version>_9999_9999.tar`,
matches the Dockerfile's `*.tar` pattern, and contains one top-level
directory with a single executable `xsetup`:

* `-b ConfigGen` prints `Please choose:` (what the expect script waits for)
* `-b AuthTokenGen` is a silent no-op (web-installer flow)
* `--batch Install --config FILE` reads `Destination=` from FILE and
  materializes a real-like tree:

```
/tools/Xilinx/.mock                      <- marker: this is not a real install
/tools/Xilinx/<version>/Vivado/{bin/vivado,settings64.sh}
/tools/Xilinx/<version>/Vitis/bin/{vitis,xsdb,xsct,hw_server,bootgen,
                                   sdtgen,lopper,v++,vitis-run}
/tools/Xilinx/<version>/Vitis/settings64.sh
/tools/Xilinx/<version>/{DocNav,data,lnx64,tps,xic}
```

`Vivado/settings64.sh` is quiet and exports
`XILINX_VIVADO`/`XILINX_VITIS`/`XILINX_HLS`/`PATH`/`PYTHONPATH`, like the
real one. `kas` is not stubbed: it comes from pip in the image and is real.

`setup.sh doctor` reports a built-from-fixture image as `MOCK image` via the
`/tools/Xilinx/.mock` marker. Never run synthesis or hardware flows on a
mock image - the tools are `echo` stubs.
