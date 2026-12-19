#!/bin/sh -e
DOXXXER_UID="$(id -u)"
DOXXXER_GID="$(id -g)"
USER="$(whoami)"

die()
{
	echo "FAILED! $@."
	exit 1
}

## MAIN
if [ -d ".git" ]; then
	if [ "main" = "$( git rev-parse --abbrev-ref HEAD )" ]; then
		RELEASES="$( git branch -r --format='%(refname:strip=3)' | grep '^xilinx-' | sort -V )"
		echo "This is 'main': it only documents the repository."
		echo "Each AMD release lives on its own branch:"
		echo "$RELEASES" | sed 's/^/  /'
		echo "Switch to one, e.g.:"
		echo "  git switch $( echo "$RELEASES" | tail -n 1 )"
		exit 1
	fi
fi

test -z "${DOCKERDIR}" && DOCKERDIR="docker"
test -z "${DOWNLOADDIR}" && DOWNLOADDIR="download"
TOPDIR="$(pwd)"
DOCKERFILE="${TOPDIR}/${DOCKERDIR}/Dockerfile"

if [ ! -f "${DOCKERFILE}" ]; then
	die "Dockerfile not found at ${DOCKERFILE}"
fi

VERSION="$(grep -m 1 "^ARG XILINXVERSION=" "${DOCKERFILE}" | cut -d'"' -f2)"

if [ -z "${VERSION}" ]; then
	die "Could not extract XILINXVERSION from ${DOCKERFILE}"
fi

IMAGE="vivado-${VERSION}"
CONTAINER="$( docker images -q ${IMAGE} 2> /dev/null )" || true

if [ -z "${CONTAINER}" ]; then
	INSTALLER_BIN=$(find "${TOPDIR}/${DOWNLOADDIR}/" -name "FPGAs_AdaptiveSoCs_Unified_SDI_${VERSION}_*_Lin64.bin" | head -n 1)
	INSTALLER_TAR=$(find "${TOPDIR}/${DOWNLOADDIR}/" -name "FPGAs_AdaptiveSoCs_Unified_SDI_${VERSION}_*.tar" | head -n 1)

	BUILD_SECRETS=""
	if [ -n "${INSTALLER_BIN}" ]; then
		echo "Found Web Installer: $(basename ${INSTALLER_BIN})"
		if [ -z "${XILINXMAIL}" ] || [ -z "${XILINXLOGIN}" ]; then
			die "Web installer requires XILINXMAIL and XILINXLOGIN environment variables."
		fi
		chmod a+x ${INSTALLER_BIN}
		BUILD_SECRETS="--secret id=XILINXMAIL,env=XILINXMAIL --secret id=XILINXLOGIN,env=XILINXLOGIN"

	elif [ -n "${INSTALLER_TAR}" ]; then
		echo "Found Full Offline Installer SFD: $(basename ${INSTALLER_TAR})"
	else
		die "No valid .bin or .tar installer found for version ${VERSION} in '${TOPDIR}/${DOWNLOADDIR}'"
	fi

	cd "$DOCKERDIR"

	docker build \
		--tag ${IMAGE} \
		--build-context installer="${TOPDIR}/${DOWNLOADDIR}/" \
		--build-arg DOXXXER_UID=${DOXXXER_UID} \
		--build-arg DOXXXER_GID=${DOXXXER_GID} \
		--build-arg USER=${USER} \
		${BUILD_SECRETS} \
		./
	cd "${TOPDIR}"
else
	cd "${DOCKERDIR}"
	APP="/bin/bash"
	if [ ! -e .env ]; then
		APP=""
		echo "DOXXXER_UID=$(id -u)" > .env
		echo "DOXXXER_GID=$(id -g)" >> .env
	fi

	docker run \
		--rm \
		--net host \
		--name ${IMAGE} \
		-u ${DOXXXER_UID}:${DOXXXER_GID} \
		-it \
		--privileged \
		-e USER \
		-e DISPLAY=$DISPLAY \
		--env-file .env \
		--group-add 20 \
		-v /tmp/.X11-unix:/tmp/.X11-unix \
		-v ~/.Xauthority:/home/${USER}/.Xauthority:ro \
		-v ~/.gitconfig:/home/${USER}/.gitconfig:ro \
		-v ~/.ssh:/home/${USER}/.ssh:ro \
		-v ./configs:/tmp/host_configs:ro \
		-v ./workspace:/home/${USER}/workspace \
		-v ./configs/.Xilinx:/home/${USER}/.Xilinx \
		${IMAGE} \
		${APP}

	exit 0
fi

echo "READY."
