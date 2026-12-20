#!/bin/sh
# make-fixture-tar.sh - package the mock-installer into a fake web-installer
# .bin that setup.sh / the Dockerfile pick up via DOWNLOADDIR.
#
# Usage: make-fixture-tar.sh [OUTDIR]
#   OUTDIR (default /tmp/opencode/vivado-mock-download) is created fresh
#   and holds ONLY the mock .bin (plus the PetaLinux stub .run), so find(1)
#   inside the Dockerfile cannot match a real installer by accident.
#   Prints the .bin path on stdout.
#
# Unlike later branches this Dockerfile has no SFD tar path: it runs the
# web installer .bin through  "--keep --noexec --target"  and executes the
# extracted ./xsetup. The stub .bin below mimics exactly that self-extract
# contract (payload = the ./xsetup stub, appended as tar below a marker).
#
# The resulting build+run cycle:
#   DL=$(mktemp -d /tmp/opencode/mockdl.XXXX)
#   tests/mock-installer/make-fixture-tar.sh "$DL"
#   XILINXMAIL=mock@invalid XILINXLOGIN=mock \
#     VIVADO_IMAGE=vivado-2020.1-mocktest DOWNLOADDIR="$DL" ./setup.sh build
set -e

HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
REPO="$(cd "${HERE}/../.." && pwd)"
VERSION="$(grep -m 1 '^ARG XILINXVERSION=' "${REPO}/docker/Dockerfile" | cut -d'"' -f2)"
[ -n "${VERSION}" ] || { echo "make-fixture-tar: cannot read XILINXVERSION" >&2; exit 1; }

## PetaLinux installer version stamp (petalinux-<PLVERSION>-...): follows
## XILINXVERSION, overridable for testing.
PLVERSION="${PLVERSION:-${VERSION}}"

OUTDIR="${1:-/tmp/opencode/vivado-mock-download}"
BIN="${OUTDIR}/Xilinx_Unified_${VERSION}_9999_9999_Lin64.bin"

rm -rf "${OUTDIR}"
mkdir -p "${OUTDIR}/payload"
cp "${HERE}/xsetup" "${OUTDIR}/payload/xsetup"
chmod +x "${OUTDIR}/payload/xsetup"

## Stub PetaLinux installer: this branch's Dockerfile runs the real
## petalinux .run through expect/100.exp, so the stub must reproduce the
## prompt protocol: one `read -p` prompt per license agreement (the real
## installer pages via `less`, which the Dockerfile shims to cat), then
## the two "Please input" install confirmations, and finally create the
## install tree (settings.sh, bin/) the image and loader expect. Prompts
## and answers alternate like the real script does, so the expect pattern
## loop drives it without any byte-count lockstep. The installer is
## spawned as "--log <logfile> --dir <target>" and asks no SDK-directory
## question. The install phase sleeps longer than expect's 10 s default
## timeout: if `set timeout -1` ever disappears from 100.exp again, the
## mock build fails loudly instead of baking a partial tree silently.
PL_RUN="${OUTDIR}/petalinux-v${PLVERSION}-final-installer.run"
cat > "${PL_RUN}" <<'EOF'
#!/bin/sh
# petalinux stub installer - satisfies the Dockerfile expect(100.exp) flow.
# Prompt protocol mirrors the real 2020.1 .run; see the note in
# make-fixture-tar.sh. Honour --log <logfile> --dir <target>.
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
stty -echo 2>/dev/null || true

echo "PetaLinux tool installer (stub)"
echo "Press Enter to display the license agreements"
read -r _ack || exit 1
for f in "Xilinx End User License Agreement" \
         "Webtalk Terms and Conditions" \
         "Third Party End User License Agreement"; do
    printf 'Do you accept %s? [y/N] > ' "${f}"
    read -r accept || exit 1
    case "${accept}" in
        [yY]*) ;;
        *) echo; echo "stub: license not accepted: <<${accept}>>"; exit 255 ;;
    esac
done
printf 'Please input "y" to proceed the installation, "n" to exit otherwise: '
read -r accept || exit 1
printf 'Please input "y" to continue to install PetaLinux in that directory? '
read -r accept || exit 1

## silent install phase (see the sleep rationale above)
sleep "${MOCK_INSTALL_DELAY:-12}"
[ -n "${LOG}" ] && echo "stub log: ${LOG}"

mkdir -p "${TARGET}/bin"
cat > "${TARGET}/settings.sh" <<'SETTINGS'
export PETALINUX="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
export PATH="${PETALINUX}/bin:${PATH}"
SETTINGS
for tool in petalinux-config petalinux-create petalinux-build; do
    cat > "${TARGET}/bin/${tool}" <<TOOL
#!/bin/sh
echo "${tool} (mock installer stub)"
TOOL
    chmod 755 "${TARGET}/bin/${tool}"
done
echo "Stub PetaLinux installation complete: ${TARGET}"
exit 0
EOF
chmod 755 "${PL_RUN}"

## Fake web-installer .bin: the Dockerfile invokes it with
## "--keep --noexec --target DIR" and expects ./xsetup inside DIR
## afterwards (the real .bin would also keep the payload intact, hence
## the stub simply reads its own tail below the marker line).
cat > "${BIN}" <<'BINHEAD'
#!/bin/sh
# mock Xilinx web-installer .bin (see make-fixture-tar.sh)
set -e
TARGET=""
while [ $# -gt 0 ]; do
    case "${1}" in
        --keep) shift ;;
        --noexec) shift ;;
        --target) TARGET="${2}"; shift 2 ;;
        *) shift ;;
    esac
done
[ -n "${TARGET}" ] || { echo "usage: $0 --keep --noexec --target <dir>" >&2; exit 1; }
mkdir -p "${TARGET}"
sed '1,/^## PAYLOAD ##$/d' "$0" | tar xz -C "${TARGET}"
echo "mock .bin: extracted $(ls "${TARGET}" | tr '\n' ' ')into ${TARGET}"
exit 0
## PAYLOAD ##
BINHEAD
tar -C "${OUTDIR}/payload" -czf - . >> "${BIN}"
chmod 755 "${BIN}"
rm -rf "${OUTDIR}/payload"

echo "${BIN}"
