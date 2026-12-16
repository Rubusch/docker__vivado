#!/bin/sh
# make-fixture-tar.sh - package the mock-installer into a fake SFD
# installer tar that setup.sh / the Dockerfile pick up via DOWNLOADDIR.
#
# Usage: make-fixture-tar.sh [OUTDIR]
#   OUTDIR (default /tmp/opencode/vivado-mock-download) is created fresh
#   and holds ONLY the mock tar, so find(1) inside the Dockerfile cannot
#   match a real installer by accident. Prints the tar path on stdout.
#
# The resulting build+run cycle:
#   DL=$(mktemp -d /tmp/opencode/mockdl.XXXX)
#   tests/mock-installer/make-fixture-tar.sh "$DL"
#   VIVADO_IMAGE=vivado-2026.2-mocktest DOWNLOADDIR="$DL" ./setup.sh build
set -e

HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
REPO="$(cd "${HERE}/../.." && pwd)"
VERSION="$(grep -m 1 '^ARG XILINXVERSION=' "${REPO}/docker/Dockerfile" | cut -d'"' -f2)"
[ -n "${VERSION}" ] || { echo "make-fixture-tar: cannot read XILINXVERSION" >&2; exit 1; }

OUTDIR="${1:-/tmp/opencode/vivado-mock-download}"
TAR="${OUTDIR}/FPGAs_AdaptiveSoCs_Unified_SDI_${VERSION}_9999_9999.tar"

rm -rf "${OUTDIR}"
mkdir -p "${OUTDIR}/data"
cp "${HERE}/xsetup" "${OUTDIR}/data/xsetup"
chmod +x "${OUTDIR}/data/xsetup"

# strip-components=1 in the Dockerfile expects one top-level directory
tar -C "${OUTDIR}" -cf "${TAR}" data
rm -rf "${OUTDIR}/data"

echo "${TAR}"
