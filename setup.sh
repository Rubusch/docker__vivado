#!/bin/bash
# setup.sh - build and run the AMD Xilinx 2020.1 (Vivado/Vitis) container.
#
# Usage:
#   ./setup.sh                     interactive session (exclusive: the
#                                  container name is fixed, a second
#                                  session fails with "already in use")
#   ./setup.sh shell               same as above
#   ./setup.sh run [opts] -- CMD   run CMD in a fresh throwaway container;
#                                  any number of these run in parallel
#   ./setup.sh build [--force]     build the image (installer must be in
#                                  DOWNLOADDIR; no implicit build anywhere)
#   ./setup.sh pull                docker pull $VIVADO_PULL_IMAGE, re-tag
#                                  it to the local image name (overwrites
#                                  the tag, never deletes the old image)
#   ./setup.sh doctor              read-only environment checks
#   ./setup.sh help                this help
#
# Options for run (before --):
#   --label TEXT      label the run container (shown in docker ps / doctor)
#   --cidfile FILE    write the container id to FILE (for external killers)
#   --workdir DIR     docker -w; default /home/$USER (the entrypoint-
#                     provisioned home). A relative DIR is resolved against
#                     the caller's directory; a host path under
#                     ${DOCKERDIR}/workspace/ is translated to the matching
#                     container path
#
# Environment:
#   VIVADO_IMAGE       image name (default: vivado-<XILINXVERSION>)
#   VIVADO_PULL_IMAGE  source image for 'pull' (required for pull)
#   DOWNLOADDIR        installer directory (default "download"; relative
#                      paths resolve against this script's directory; a
#                      symlinked directory and a trailing / are fine)
#   DOCKERDIR          build/config directory (default "docker")
#   XILINXMAIL/XILINXLOGIN
#                      required while building with the web installer .bin
#
# Exit codes:
#   docker's / payload's status on shell and run
#   2   usage error
#   64  missing option value
#   65  image missing - run './setup.sh build' or './setup.sh pull' first
#
# Notes:
#   - Interactive behavior (no arguments) is a contract: the global
#     xilinx-*-exec tools start a fresh interactive container via
#     '/bin/sh ./setup.sh' and detect its shell prompt. Do not print
#     banners in the shell path and keep the "already in use" docker
#     error verbatim.
#   - This script runs bash constructs when invoked through /bin/sh
#     (dash) by re-execing itself under bash - first line below.

[ -n "${BASH_VERSION:-}" ] || exec bash "$0" "$@"

set -e

die() { echo "setup.sh: $*" >&2; exit 1; }

TOPDIR="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
## caller's cwd, captured before the cd below: run --workdir resolves
## relative paths against the directory setup.sh was invoked from
CALLER_PWD="$(pwd)"
cd "${TOPDIR}"

## release hygiene: never work the container definition from 'main'
if [ -d ".git" ]; then
    if [ "main" = "$(git rev-parse --abbrev-ref HEAD 2>/dev/null || true)" ]; then
        echo "FAILED! THIS IS MAIN, PLEASE CHANGE TO ONE OF THE GIT BRANCHES." >&2
        exit 1
    fi
fi

test -z "${DOCKERDIR}"   && DOCKERDIR="docker"
test -z "${DOWNLOADDIR}" && DOWNLOADDIR="download"
case "${DOWNLOADDIR}" in /*) ;; *) DOWNLOADDIR="${TOPDIR}/${DOWNLOADDIR}" ;; esac
## drop any trailing slash: every use site appends exactly one, which find
## and docker --build-context need to traverse a symlinked installer dir
DOWNLOADDIR="${DOWNLOADDIR%/}"

DOCKERFILE="${TOPDIR}/${DOCKERDIR}/Dockerfile"
[ -f "${DOCKERFILE}" ] || die "Dockerfile not found at ${DOCKERFILE}"

VERSION="$(grep -m 1 '^ARG XILINXVERSION=' "${DOCKERFILE}" | cut -d'"' -f2)"
[ -n "${VERSION}" ] || die "Could not extract XILINXVERSION from ${DOCKERFILE}"

IMAGE="${VIVADO_IMAGE:-vivado-${VERSION}}"
CONTAINER="$(printf '%s' "${IMAGE}" | tr '/:' '--')"
LABEL_KEY="vivado"
RUN_USER="$(whoami)"
## runtime identity for the entrypoint (any host uid works; the entrypoint
## provisions the account at container start and hands over with setpriv).
## RUN_GROUPS defaults to the host supplementary groups; set RUN_GROUPS=''
## to keep only the container defaults (sudo,tty,dialout).
RUN_UID="${RUN_UID:-$(id -u)}"
RUN_GID="${RUN_GID:-$(id -g)}"
RUN_GROUPS="${RUN_GROUPS-$(id -G 2>/dev/null | tr ' ' ',')}"
WORKSPACE_HOST="${TOPDIR}/${DOCKERDIR}/workspace"
XILINX_HOST="${TOPDIR}/${DOCKERDIR}/configs/.Xilinx"
WS_CONTAINER="/home/${RUN_USER}/workspace"

usage() {
    awk 'NR > 1 { if ($0 !~ /^#/) exit; sub(/^# ?/, ""); print }' "$0"
}

image_present() { docker image inspect "${IMAGE}" > /dev/null 2>&1; }

require_image() {
    image_present && return 0
    echo "setup.sh: image '${IMAGE}' missing. Run './setup.sh build' or './setup.sh pull' first." >&2
    return 65
}

ensure_layout() {
    ## docker would auto-create missing bind sources as root-owned dirs
    mkdir -p "${WORKSPACE_HOST}" "${XILINX_HOST}"
}

## ---------------------------------------------------------------- docker run
## fills the array DOCKER_ARGS with everything but name/label/command;
## exactly one 'docker run' happens per command (xilinx-*-exec contract)

DOCKER_ARGS=()
common_docker_args() {
    DOCKER_ARGS=(
        --rm
        --net host
        --init
        -e "RUN_USER=${RUN_USER}"
        -e "RUN_UID=${RUN_UID}"
        -e "RUN_GID=${RUN_GID}"
        --group-add 20
        -e USER="${RUN_USER}"
        -e DISPLAY="${DISPLAY:-}"
    )
    ## --privileged passes all host devices (JTAG/hw_server); drop it with
    ## VIVADO_PRIVILEGED=0 for users who only build - builds and .xsa export
    ## need no devices. --net host stays: node-locked licences check the MAC.
    if [ "${VIVADO_PRIVILEGED:-1}" != 0 ]; then
        DOCKER_ARGS+=(--privileged)
    fi
    if [ -n "${RUN_GROUPS:-}" ]; then
        DOCKER_ARGS+=(-e "RUN_GROUPS=${RUN_GROUPS}")
    fi
    if [ -n "${TERM:-}" ]; then DOCKER_ARGS+=(-e TERM="${TERM}"); fi
    if [ -d /tmp/.X11-unix ]; then
        DOCKER_ARGS+=(-v /tmp/.X11-unix:/tmp/.X11-unix)
    fi
    if [ -e "${HOME}/.Xauthority" ]; then
        DOCKER_ARGS+=(-v "${HOME}/.Xauthority:/home/${RUN_USER}/.Xauthority:ro")
    fi
    if [ -f "${HOME}/.gitconfig" ]; then
        DOCKER_ARGS+=(-v "${HOME}/.gitconfig:/home/${RUN_USER}/.gitconfig:ro")
    fi
    if [ -d "${HOME}/.ssh" ]; then
        DOCKER_ARGS+=(-v "${HOME}/.ssh:/home/${RUN_USER}/.ssh:ro")
    fi
    DOCKER_ARGS+=(
        -v "${TOPDIR}/${DOCKERDIR}/configs:/tmp/host_configs:ro"
        -v "${WORKSPACE_HOST}:${WS_CONTAINER}"
        -v "${XILINX_HOST}:/home/${RUN_USER}/.Xilinx"
    )
}

## ------------------------------------------------------------------ commands

cmd_shell() {
    ensure_layout
    require_image || return $?
    common_docker_args
    ## -t with a real terminal, or when 'docker' resolves to an
    ## xilinx-*-exec PATH shim: that wrapper drives an interactive session
    ## and its own pty satisfies docker's client-side isatty check. Bare
    ## pipe-stdin callers keep "-i" only, because recent docker rejects
    ## "-it" when stdin is not a terminal.
    local tty_flag="-i" docker_bin
    docker_bin="$(command -v docker 2>/dev/null || true)"
    if [ -t 0 ] || grep -q "PATH shim invoked by setup.sh" "${docker_bin}" 2>/dev/null; then
        tty_flag="-it"
    fi
    docker run "${DOCKER_ARGS[@]}" \
        --name "${CONTAINER}" \
        --label "${LABEL_KEY}=dev" \
        "${tty_flag}" \
        -w "/home/${RUN_USER}" \
        "${IMAGE}" /bin/bash
}

cmd_run() {
    local label="" cidfile="" workdir="" cw="" a
    while [ $# -gt 0 ]; do
        case "$1" in
            --label)   [ $# -ge 2 ] || die "run --label needs a value"; label="$2"; shift 2 ;;
            --cidfile) [ $# -ge 2 ] || die "run --cidfile needs a value"; cidfile="$2"; shift 2 ;;
            --workdir) [ $# -ge 2 ] || die "run --workdir needs a value"; workdir="$2"; shift 2 ;;
            --)        shift; break ;;
            *)         echo "setup.sh run: unknown option '$1' (usage: run [opts] -- COMMAND)" >&2; exit 2 ;;
        esac
    done
    if [ $# -eq 0 ]; then
        echo "setup.sh run: no command (usage: ./setup.sh run [opts] -- COMMAND)" >&2
        exit 2
    fi

    ensure_layout
    require_image || return $?

    local cname
    cname="${CONTAINER}-run-${RUN_USER}-$(head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n' | cut -c1-6)"

    common_docker_args
    if [ -n "${label}" ]; then
        label="$(printf '%s' "${label}" | tr -c 'a-zA-Z0-9._-' '-' | cut -c1-63)"
        DOCKER_ARGS+=(--label "${LABEL_KEY}.label=${label}")
    fi
    DOCKER_ARGS+=(--label "${LABEL_KEY}=run")
    if [ -n "${cidfile}" ]; then
        mkdir -p "$(dirname "${cidfile}")"
        DOCKER_ARGS+=(--cidfile "${cidfile}")
    fi
    ## land in the entrypoint-provisioned home, as the pre-rework image's
    ## WORKDIR /home/$USER did; without -w the container would start in the
    ## image's WORKDIR (/).
    if [ -z "${workdir}" ]; then
        DOCKER_ARGS+=(-w "/home/${RUN_USER}")
    else
        case "${workdir}" in
            /*) cw="${workdir}" ;;
            *)  cw="${CALLER_PWD}/${workdir}" ;;
        esac
        case "${cw}" in
            "${WORKSPACE_HOST}")   cw="${WS_CONTAINER}" ;;
            "${WORKSPACE_HOST}"/*) cw="${WS_CONTAINER}/${cw#"${WORKSPACE_HOST}/"}" ;;
        esac
        DOCKER_ARGS+=(-w "${cw}")
    fi

    docker run "${DOCKER_ARGS[@]}" --name "${cname}" -i "${IMAGE}" "$@"
}

cmd_build() {
    local force=0 installer_bin="" installer_tar="" build_secrets=""
    while [ $# -gt 0 ]; do
        case "$1" in
            --force) force=1 ;;
            *) echo "setup.sh build: unknown option '$1'" >&2; exit 2 ;;
        esac
        shift
    done

    if image_present && [ "${force}" -eq 0 ]; then
        echo "Image '${IMAGE}' found. Use './setup.sh build --force' to rebuild."
        return 0
    fi

    installer_bin=$(find "${DOWNLOADDIR}/" -name "Xilinx_Unified_${VERSION}_*_Lin64.bin" 2>/dev/null | head -n 1)
    installer_tar=$(find "${DOWNLOADDIR}/" -name "Xilinx_Unified_${VERSION}_*.tar.gz" 2>/dev/null | head -n 1)

    if [ -n "${installer_bin}" ]; then
        echo "Found Web Installer: $(basename "${installer_bin}")"
        if [ -z "${XILINXMAIL}" ] || [ -z "${XILINXLOGIN}" ]; then
            die "Web installer requires XILINXMAIL and XILINXLOGIN environment variables."
        fi
        chmod a+x "${installer_bin}"
        build_secrets="--secret id=XILINXMAIL,env=XILINXMAIL --secret id=XILINXLOGIN,env=XILINXLOGIN"
    elif [ -n "${installer_tar}" ]; then
        echo "Found Full Offline Installer SFD: $(basename "${installer_tar}")"
    else
        die "No valid .bin or .tar installer found for version ${VERSION} in '${DOWNLOADDIR}'"
    fi

    ## this branch bakes PetaLinux into the image (the Dockerfile RUN that is
    ## cached BELOW the long Vivado install requires it): fail fast here.
    petalinux_bin=$(find "${DOWNLOADDIR}/" -name "petalinux-v${VERSION}-*-installer.run" 2>/dev/null | head -n 1)
    if [ -z "${petalinux_bin}" ]; then
        die "No petalinux-v${VERSION}-*-installer.run file found in '${DOWNLOADDIR}'"
    fi
    chmod a+x "${petalinux_bin}"

    docker build \
        --tag "${IMAGE}" \
        --build-context installer="${DOWNLOADDIR}/" \
        --build-arg DOXXXER_UID="${DOXXXER_UID:-1000}" \
        --build-arg DOXXXER_GID="${DOXXXER_GID:-1000}" \
        --build-arg USER="${BUILD_USER:-xilinx}" \
        ${build_secrets} \
        "${TOPDIR}/${DOCKERDIR}/"
}

cmd_pull() {
    local old="" new=""
    [ -n "${VIVADO_PULL_IMAGE:-}" ] || die "pull: set VIVADO_PULL_IMAGE=<registry/image:tag>"
    old="$(docker image inspect -f '{{.Id}}' "${IMAGE}" 2>/dev/null || true)"
    docker pull "${VIVADO_PULL_IMAGE}"
    docker tag "${VIVADO_PULL_IMAGE}" "${IMAGE}"
    new="$(docker image inspect -f '{{.Id}}' "${IMAGE}")"
    if [ -n "${old}" ] && [ "${old}" != "${new}" ]; then
        echo "Note: previous image ${old} is now untagged (not deleted)."
    fi
    echo "Pulled ${VIVADO_PULL_IMAGE} as ${IMAGE}."
}

cmd_doctor() {
    local rc=0 line free_gb probe imgver rev installer runs
    report() { printf '%-5s %s\n' "$1" "$2"; }

    if docker info > /dev/null 2>&1; then
        report OK "docker daemon reachable"
    else
        report FAIL "docker daemon not reachable"
        return 1
    fi

    if ! image_present; then
        report FAIL "image ${IMAGE} missing (./setup.sh build or ./setup.sh pull)"
        return 1
    fi
    report OK "image ${IMAGE} present"

    imgver="$(docker image inspect "${IMAGE}" -f '{{range .Config.Env}}{{println .}}{{end}}' 2>/dev/null | grep '^XILINXVERSION=' | cut -d= -f2 || true)"
    if [ "${imgver}" = "${VERSION}" ]; then
        report OK "image XILINXVERSION ${imgver} matches Dockerfile"
    else
        report WARN "image XILINXVERSION '${imgver:-none}' differs from Dockerfile '${VERSION}'"
    fi

    rev="$(docker image inspect "${IMAGE}" -f "{{index .Config.Labels \"org.opencontainers.image.revision\"}}" 2>/dev/null || true)"
    case "${rev}" in
        ""|"<no value>") report WARN "image has no org.opencontainers.image.revision label (predates this script generation)" ;;
        *)               report OK "image revision ${rev}" ;;
    esac

    ## single throwaway probe: entrypoint overridden, no mounts, silent
    probe="$(docker run --rm --entrypoint /bin/bash "${IMAGE}" -c '
        test -f /tools/Xilinx/.mock && echo "MOCK=1"
        if [ -f /usr/local/etc/xilinx-env.sh ]; then echo "ENVFILE=1"; fi
        command -v setpriv > /dev/null 2>&1 && echo "SETPRIV=1"
        echo "PWMPERM=$(stat -c "%a" /etc/passwd 2>/dev/null)"
        . /usr/local/etc/xilinx-env.sh 2>/dev/null || \
            . "$(echo /tools/Xilinx/*/Vivado/settings64.sh | cut -d" " -f1)" 2>/dev/null
        command -v vivado >/dev/null 2>&1 && echo "VIVADO=$(command -v vivado)"
        command -v xsdb   >/dev/null 2>&1 && echo "XSDB=1"
        command -v petalinux-create >/dev/null 2>&1 && echo "PLNXCREATE=1"
    ' 2>/dev/null)" || true

    if printf '%s\n' "${probe}" | grep -q '^SETPRIV=1$'; then
        report OK "setpriv present (runtime user handover)"
    else
        report FAIL "setpriv missing - image too old for the RUN_* user model"
        rc=1
    fi
    if printf '%s\n' "${probe}" | grep -Eq '^PWMPERM=[0-7]{0,2}[2367]$'; then
        report OK "/etc/passwd writable (legacy -u callers can register)"
    else
        report WARN "/etc/passwd not group/other-writable (legacy -u callers show numeric ids)"
    fi

    if printf '%s\n' "${probe}" | grep -q '^MOCK=1$'; then
        report WARN "MOCK image (fake Vivado tree, not a real installation)"
    else
        report OK "Vivado tree present (no mock marker)"
    fi
    if printf '%s\n' "${probe}" | grep -q '^ENVFILE=1$'; then
        report OK "/usr/local/etc/xilinx-env.sh present"
    else
        report WARN "/usr/local/etc/xilinx-env.sh missing (old image; scripts rely on .bashrc)"
    fi
    if printf '%s\n' "${probe}" | grep -q '^VIVADO='; then
        report OK "vivado on PATH: $(printf '%s\n' "${probe}" | grep '^VIVADO=' | cut -d= -f2)"
        if printf '%s\n' "${probe}" | grep -q '^XSDB=1$'; then
            report OK "xsdb on PATH"
        else
            report WARN "xsdb not on PATH"
        fi
    else
        report FAIL "vivado not on PATH after environment load"
        rc=1
    fi
    if printf '%s\n' "${probe}" | grep -q '^PLNXCREATE=1$'; then
        report OK "petalinux-create on PATH (PetaLinux environment loads)"
    else
        report FAIL "petalinux-create not on PATH (PetaLinux missing or half-installed)"
        rc=1
    fi

    if [ -f "${TOPDIR}/${DOCKERDIR}/configs/.bashrc" ] && \
       [ -f "${TOPDIR}/${DOCKERDIR}/install_config.txt" ]; then
        report OK "configs/.bashrc and install_config.txt present"
    else
        report FAIL "container config files incomplete (docker/configs/, install_config.txt)"
        rc=1
    fi

    ensure_layout
    if [ -w "${WORKSPACE_HOST}" ] && [ -w "${XILINX_HOST}" ]; then
        report OK "workspace and .Xilinx areas writable (${WORKSPACE_HOST})"
    else
        report FAIL "workspace or .Xilinx area not writable"
        rc=1
    fi

    if [ -n "${DISPLAY:-}" ] && [ -d /tmp/.X11-unix ]; then
        report OK "X11 available (DISPLAY=${DISPLAY})"
    else
        report WARN "no X11 (DISPLAY='${DISPLAY:-unset}') - GUI tools will not start"
    fi
    if [ -e "${HOME}/.Xauthority" ]; then
        report OK "~/.Xauthority present"
    else
        report WARN "~/.Xauthority missing (X11 licensing/xauth may complain)"
    fi

    installer="$(find "${DOWNLOADDIR}/" -name "Xilinx_Unified_${VERSION}_*" 2>/dev/null | head -n 1)"
    if [ -n "${installer}" ]; then
        report OK "installer present: $(basename "${installer}")"
        case "${installer}" in
            *.bin)
                if [ -z "${XILINXMAIL:-}" ] || [ -z "${XILINXLOGIN:-}" ]; then
                    report WARN "web installer needs XILINXMAIL/XILINXLOGIN at build time"
                fi ;;
        esac
    else
        report WARN "no installer in ${DOWNLOADDIR} (needed only for './setup.sh build')"
    fi

    if timeout 1 bash -c "echo > /dev/tcp/127.0.0.1/3121" 2>/dev/null; then
        report WARN "port 3121 busy (a hw_server is running - JTAG users collide)"
    fi

    if [ ! -d /dev/bus/usb ]; then
        report WARN "/dev/bus/usb missing (no USB-JTAG access)"
    fi

    runs="$(docker ps --filter "label=${LABEL_KEY}" \
        --format "RUN: {{.Names}} [{{.Label \"${LABEL_KEY}\"}}] {{.Status}}" 2>/dev/null)"
    if [ -n "${runs}" ]; then
        while IFS= read -r line; do report INFO "${line}"; done <<< "${runs}"
    fi

    free_gb="$(df -BG --output=avail / 2>/dev/null | tail -1 | tr -dc '0-9')"
    if [ -n "${free_gb}" ] && [ "${free_gb}" -lt 250 ]; then
        report WARN "only ${free_gb} GB free on / (image build wants headroom)"
    else
        report OK "disk headroom: ${free_gb:-?} GB free on /"
    fi

    return ${rc}
}

## ----------------------------------------------------------------- dispatch

COMMAND=""
ARGS=()

while [ $# -gt 0 ]; do
    case "$1" in
        shell|run|build|pull|doctor|help|--help|-h)
            if [ -z "${COMMAND}" ]; then COMMAND="$1"; else ARGS+=("$1"); fi
            ;;
        *)
            if [ -z "${COMMAND}" ]; then
                echo "setup.sh: unknown command '$1' (try: ./setup.sh help)" >&2
                exit 2
            fi
            ARGS+=("$1")
            ;;
    esac
    shift
done

case "${COMMAND}" in
    "")           cmd_shell ;;
    shell)        cmd_shell ${ARGS[@]+"${ARGS[@]}"} ;;
    run)          cmd_run ${ARGS[@]+"${ARGS[@]}"} ;;
    build)        cmd_build ${ARGS[@]+"${ARGS[@]}"} ;;
    pull)         cmd_pull ;;
    doctor)       cmd_doctor ;;
    help|--help|-h) usage ;;
    *)            usage >&2; exit 2 ;;
esac
