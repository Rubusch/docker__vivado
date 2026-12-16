#!/bin/bash
# Container entrypoint.
#
# Started as root (image default): provision the runtime user from
# RUN_USER / RUN_UID / RUN_GID / RUN_HOME (defaults: the baked build user,
# ENV BUILD_USER) and hand over to the command with setpriv, keeping the
# environment intact (DISPLAY, licence vars, ...).
#
# Started non-root (legacy `-u UID:GID` callers): the uid cannot be created
# with useradd(8) here, so register it by appending /etc/passwd and
# /etc/group lines (writable by design, see Dockerfile) so name, HOME and
# sudo work, then run the command directly.
#
# Silent by design - payload stdout must stay machine parseable
# (vivado-exec, CI). Do not add echo statements here.

set -e

BUILD_USER="${BUILD_USER:-xilinx}"

if [ "$(id -u)" = 0 ]; then
    RUN_USER="${RUN_USER:-${BUILD_USER}}"
    RUN_UID="${RUN_UID:-$(id -u "${BUILD_USER}" 2>/dev/null || echo 1000)}"
    RUN_GID="${RUN_GID:-$(id -g "${BUILD_USER}" 2>/dev/null || echo 1000)}"
    case "${RUN_USER}" in ''|-*|*[!A-Za-z0-9._-]*) RUN_USER="user${RUN_UID}" ;; esac
    case "${RUN_UID}" in ''|*[!0-9]*) RUN_UID=1000 ;; esac
    case "${RUN_GID}" in ''|*[!0-9]*) RUN_GID=1000 ;; esac

    if [ "${RUN_UID}" = 0 ]; then
        MY_UID=0; MY_GID=0
    else
        RUN_HOME="${RUN_HOME:-/home/${RUN_USER}}"
        MY_UID="${RUN_UID}"; MY_GID="${RUN_GID}"

        ## create the account unless uid and name already agree
        if [ "$(id -un "${RUN_UID}" 2>/dev/null || true)" != "${RUN_USER}" ]; then
            ## free the uid: an account from a previous container run may hold it
            other="$(getent passwd "${RUN_UID}" | cut -d: -f1)"
            if [ -n "${other}" ] && [ "${other}" != "${RUN_USER}" ]; then
                userdel "${other}" 2>/dev/null || usermod -l "${other}__old" "${other}" 2>/dev/null || true
            fi
            ## free the name when it belongs to a different uid
            if id "${RUN_USER}" >/dev/null 2>&1 && [ "$(id -u "${RUN_USER}")" != "${RUN_UID}" ]; then
                usermod -l "${RUN_USER}__old" "${RUN_USER}" 2>/dev/null || true
            fi
            if ! getent group "${RUN_GID}" >/dev/null; then
                groupadd -g "${RUN_GID}" "g${RUN_GID}" 2>/dev/null || RUN_GID=100
            fi
            useradd -l -M -N -o -u "${RUN_UID}" -g "${RUN_GID}" -G dialout \
                -d "${RUN_HOME}" -s /bin/bash "${RUN_USER}" 2>/dev/null || true
            ## useradd(8) rewrites passwd/group through a temp file and can
            ## drop the 0666 mode (umask), so restore it: later in-container
            ## self-registration (legacy -u) depends on the writable bits.
            chmod 0666 /etc/passwd /etc/group 2>/dev/null || true
        fi

        export HOME="${RUN_HOME}" USER="${RUN_USER}" LOGNAME="${RUN_USER}"
    fi

    MY_USER="$(id -un "${MY_UID}" 2>/dev/null || echo root)"
    MY_HOME="${HOME:-/root}"
    SUDO=""

    ## Bind-mount points that the daemon auto-created are root-owned: fix
    ## the top-level directories only, never recursively (a recursive chown
    ## would rewrite the ownership of the mounted host files for everyone).
    for d in "${MY_HOME}" "${MY_HOME}/workspace" "${MY_HOME}/.Xilinx"; do
        [ -d "${d}" ] && chown "${MY_UID}:${MY_GID}" "${d}" 2>/dev/null || true
    done
else
    ## legacy non-root start: append identity lines instead of useradd(8)
    MY_UID="$(id -u)"; MY_GID="$(id -g)"
    MY_USER="${USER:-}"
    case "${MY_USER}" in ''|-*|*[!A-Za-z0-9._-]*) MY_USER="user${MY_UID}" ;; esac
    if id "${MY_USER}" >/dev/null 2>&1 && [ "$(id -u "${MY_USER}")" != "${MY_UID}" ]; then
        MY_USER="user${MY_UID}"
    fi
    if ! getent passwd "${MY_UID}" >/dev/null 2>&1; then
        ## empty (not "x") password field: there is no shadow entry for a
        ## runtime-registered uid and sudo would treat "x"-without-shadow
        ## as a locked account ("Account validation failure")
        { [ -w /etc/passwd ] && printf '%s::%s:%s::/home/%s:/bin/bash\n' \
            "${MY_USER}" "${MY_UID}" "${MY_GID}" "${MY_USER}" >> /etc/passwd; } 2>/dev/null || true
    fi
    if ! getent group "${MY_GID}" >/dev/null 2>&1; then
        { [ -w /etc/group ] && printf 'g%s:x:%s:\n' "${MY_GID}" "${MY_GID}" >> /etc/group; } 2>/dev/null || true
    fi
    if [ -z "${HOME:-}" ] || [ "${HOME:-}" = "/" ]; then
        pe="$(getent passwd "${MY_UID}" | cut -d: -f6)"
        export HOME="${pe:-/home/${MY_USER}}"
    fi
    export USER="${MY_USER}" LOGNAME="${MY_USER}"
    MY_HOME="${HOME}"
    SUDO="sudo -n"

    for d in "${MY_HOME}" "${MY_HOME}/workspace" "${MY_HOME}/.Xilinx"; do
        [ -d "${d}" ] && ${SUDO} chown "${MY_UID}:${MY_GID}" "${d}" 2>/dev/null || true
    done
fi

## --- synchronize host config profiles (mounted at /tmp/host_configs) ---
HOST_CONFIG_DIR="/tmp/host_configs"
if [ -d "${HOST_CONFIG_DIR}" ]; then
    for cfg_path in "${HOST_CONFIG_DIR}"/.*; do
        cfg="$(basename "${cfg_path}")"
        if [ "${cfg}" != "." ] && [ "${cfg}" != ".." ] && [ -f "${cfg_path}" ]; then
            rm -f "${MY_HOME}/${cfg}" 2>/dev/null || true
            cp "${cfg_path}" "${MY_HOME}/${cfg}" 2>/dev/null || continue
            chown "${MY_UID}:${MY_GID}" "${MY_HOME}/${cfg}" 2>/dev/null \
                || ${SUDO} chown "${MY_UID}:${MY_GID}" "${MY_HOME}/${cfg}" 2>/dev/null || true
        fi
    done
fi

INTERNAL_SSH="${MY_HOME}/.ssh_internal"
mkdir -p "${INTERNAL_SSH}" 2>/dev/null || true
if [ -d "${INTERNAL_SSH}" ]; then
    if [ -d "${MY_HOME}/.ssh" ]; then
        cp -rp "${MY_HOME}/.ssh/." "${INTERNAL_SSH}/" 2>/dev/null || true
    fi
    ${SUDO} chown -R "${MY_UID}:${MY_GID}" "${INTERNAL_SSH}" 2>/dev/null || true
    chmod 700 "${INTERNAL_SSH}" 2>/dev/null || true
    if [ -f "${INTERNAL_SSH}/id_rsa" ]; then chmod 600 "${INTERNAL_SSH}/id_rsa"; fi
    if [ -f "${INTERNAL_SSH}/id_ed25519" ]; then chmod 600 "${INTERNAL_SSH}/id_ed25519"; fi

    cat << 'SSHCFG' > "${INTERNAL_SSH}/config"
Host *
    StrictHostKeyChecking accept-new
    UpdateHostKeys yes
    UserKnownHostsFile ~/.ssh_internal/known_hosts
SSHCFG
    chmod 600 "${INTERNAL_SSH}/config" 2>/dev/null || true
fi

if [ -n "${RUN_UMASK:-}" ]; then umask "${RUN_UMASK}" 2>/dev/null || true; fi

## --- privilege handover ---
if [ "$(id -u)" = 0 ] && [ "${MY_UID}" != 0 ]; then
    if [ -n "${RUN_GROUPS:-}" ]; then
        ## bionic's setpriv (util-linux 2.31) only accepts numeric ids for
        ## --groups (focal added name support); resolve the container
        ## default groups here. RUN_GROUPS itself is a numeric gid list
        ## (setup.sh derives it from `id -G`).
        DEFAULT_GIDS=""
        for grp in sudo tty dialout; do
            grpid="$(sed -n "s/^${grp}:[^:]*:\([0-9]\{1,\}\):.*/\1/p" /etc/group)"
            [ -n "${grpid}" ] && DEFAULT_GIDS="${DEFAULT_GIDS:+${DEFAULT_GIDS},}${grpid}"
        done
        exec setpriv --reuid "${MY_UID}" --regid "${MY_GID}" \
            --groups "${RUN_GROUPS:+${RUN_GROUPS},}${DEFAULT_GIDS}" "$@"
    fi
    exec setpriv --reuid "${MY_UID}" --regid "${MY_GID}" --init-groups "$@"
fi
exec "$@"
