#!/bin/sh
# make-fixture-tar.sh - package the mock-installer into a fake SFD
# installer tarball that setup.sh / the Dockerfile pick up via DOWNLOADDIR.
#
# Usage: make-fixture-tar.sh [OUTDIR]
#   OUTDIR (default /tmp/opencode/vivado-mock-download) is created fresh
#   and holds ONLY the mock tar (plus the PetaLinux stub .run), so find(1)
#   inside the Dockerfile cannot match a real installer by accident.
#   Prints the tar path on stdout.
#
# The resulting build+run cycle:
#   DL=$(mktemp -d /tmp/opencode/mockdl.XXXX)
#   tests/mock-installer/make-fixture-tar.sh "$DL"
#   VIVADO_IMAGE=vivado-2022.1-mocktest DOWNLOADDIR="$DL" ./setup.sh build
set -e

HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
REPO="$(cd "${HERE}/../.." && pwd)"
VERSION="$(grep -m 1 '^ARG XILINXVERSION=' "${REPO}/docker/Dockerfile" | cut -d'"' -f2)"
[ -n "${VERSION}" ] || { echo "make-fixture-tar: cannot read XILINXVERSION" >&2; exit 1; }

## PetaLinux installer version stamp (petalinux-<PLVERSION>-...): follows
## XILINXVERSION, overridable for testing.
PLVERSION="${PLVERSION:-${VERSION}}"

OUTDIR="${1:-/tmp/opencode/vivado-mock-download}"
TAR="${OUTDIR}/Xilinx_Unified_${VERSION}_9999_9999.tar.gz"

rm -rf "${OUTDIR}"
mkdir -p "${OUTDIR}/data"
cp "${HERE}/xsetup" "${OUTDIR}/data/xsetup"
chmod +x "${OUTDIR}/data/xsetup"

## Stub PetaLinux installer: this branch's Dockerfile runs the real
## petalinux .run through expect/100.exp, so the stub must reproduce the
## prompt sequence (Press Enter -> three " > " license prompts (EULA,
## WebTalk, Third Party) with q/y per agreement, "Please input \"y\" to
## proceed the installation", "Please input \"y\" to continue") and then
## create the install tree (settings.sh, bin/) the image and loader
## expect. Unlike 2023.2 this installer is spawned as
## "--log <logfile> --dir <target>" and asks no SDK-directory question.
PL_RUN="${OUTDIR}/petalinux-v${PLVERSION}-final-installer.run"
cat > "${PL_RUN}" <<'EOF'
#!/bin/sh
# petalinux stub installer - satisfies the Dockerfile expect(100.exp) flow.
# The expect script sends the license answers without waiting for the
# prompts (q, then y per agreement), so the stub just needs the prompt
# strings on stdout and to honour --log <logfile> --dir <target>.
set -e
LOG=""
TARGET=""
while [ $# -gt 0 ]; do
    case "${1}" in
        --log)  LOG="${2}"; shift 2 ;;
        --dir)  TARGET="${2}"; shift 2 ;;
        *) shift ;;
    esac
done
[ -n "${TARGET}" ] || { echo "usage: $0 [--log <file>] --dir <target>" >&2; exit 1; }

echo "PetaLinux tool installer (stub)"
echo "Press Enter to display the license agreements"
echo "Xilinx End User License Agreement (stub) > "
echo "WebTalk Terms and Conditions (stub) > "
echo "Third Party License Agreement (stub) > "
echo "Please input \"y\" to proceed the installation, \"n\" to exit otherwise:"
## Consume the exact bytes 100.exp sends (\r, q\r, y\r, q\r, y\r, q, y\r,
## y\r, y\r = 16; this variant never sends a target directory): sending
## to an exited spawn would make expect fail, and a blocking cat would
## deadlock because expect only closes the pty once the installer exits.
printf 'Please input "y" to continue to install PetaLinux in that directory?'
dd bs=1 count=16 >/dev/null 2>&1 || true
[ -n "${LOG}" ] && echo "stub log: ${LOG}"

mkdir -p "${TARGET}/bin"
cat > "${TARGET}/settings.sh" <<'SETTINGS'
export PETALINUX="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
export PATH="${PETALINUX}/bin:${PATH}"
SETTINGS
cat > "${TARGET}/bin/petalinux-config" <<'TOOL'
#!/bin/sh
echo "petalinux-config (mock installer stub)"
TOOL
chmod 755 "${TARGET}/bin/petalinux-config"
echo "Stub PetaLinux installation complete: ${TARGET}"
exit 0
EOF
chmod 755 "${PL_RUN}"

# strip-components=1 in the Dockerfile expects one top-level directory
tar -C "${OUTDIR}" -czf "${TAR}" data
rm -rf "${OUTDIR}/data"

echo "${TAR}"
