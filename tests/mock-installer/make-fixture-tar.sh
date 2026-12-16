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
#   VIVADO_IMAGE=vivado-2021.2-mocktest DOWNLOADDIR="$DL" ./setup.sh build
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
## WebTalk, Third Party) with q/y per agreement, then the two "Please
## input" echoes) and then create the install tree (settings.sh, bin/)
## the image and loader expect. Unlike 2023.2 this installer is spawned
## as "--log <logfile> --dir <target>" and asks no SDK-directory
## question. The branch's 100.exp has "set timeout -1" and comments out
## the two "Please input" expects while keeping their sends, so the stub
## answers in lockstep with the exact byte sequence it receives.
PL_RUN="${OUTDIR}/petalinux-v${PLVERSION}-final-installer.run"
cat > "${PL_RUN}" <<'EOF'
#!/bin/sh
# petalinux stub installer - satisfies the Dockerfile expect(100.exp) flow.
# This branch's 100.exp runs with "set timeout -1" and sends the license
# answers without waiting for the prompts, so the stub must stay in
# lockstep: print one prompt, absorb exactly the bytes expect sends before
# the next prompt, print the next. Raw byte reads (stty -icanon min 1) are
# required because one send is a bare "q" without newline. Honour
# --log <logfile> --dir <target>.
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
stty -icanon -echo min 1 2>/dev/null || true

absorb() {
    dd bs=1 count="${1}" >/dev/null 2>&1 || true
}

echo "PetaLinux tool installer (stub)"
echo "Press Enter to display the license agreements"
absorb 3   # \r and q\r
echo "Xilinx End User License Agreement (stub) > "
absorb 4   # y\r and q\r
echo "WebTalk Terms and Conditions (stub) > "
absorb 3   # y\r and q (no trailing CR before the third license prompt)
echo "Third Party License Agreement (stub) > "
absorb 6   # y\r for the install prompt plus two more y\r (this branch
           # comments out the two "Please input" expects but keeps sends)
echo "Please input \"y\" to proceed the installation, \"n\" to exit otherwise:"
echo "Please input \"y\" to continue to install PetaLinux in that directory?"
if [ -n "${LOG}" ]; then echo "stub log: ${LOG}"; fi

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
