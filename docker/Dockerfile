# syntax=docker/dockerfile:1

ARG XILINXVERSION="2026.2"

FROM ubuntu:26.04 AS final
ENV DEBIAN_FRONTEND=noninteractive

ARG XILINXVERSION
## Generic build user: the image is built once with a fixed, neutral account
## (xilinx:1000) and serves any host uid at runtime - the entrypoint creates
## the caller's account on the fly (RUN_USER/RUN_UID/RUN_GID). setup.sh may
## still override these build args.
ARG USER=xilinx DOXXXER_UID=1000 DOXXXER_GID=1000
ENV XILINXVERSION=${XILINXVERSION}

RUN dpkg --add-architecture i386 && apt-get update

RUN apt-get install -y \
    '^libxcb.*-dev' \
    apt-file \
    aptitude \
    at-spi2-core \
    autoconf \
    automake \
    bc \
    bin86 \
    bind9-utils \
    binutils \
    bison \
    bsdmainutils \
    build-essential \
    bzip2 \
    chrpath \
    cmake \
    colordiff \
    cpio \
    curl \
    dbus-x11 \
    debianutils \
    device-tree-compiler \
    diffstat \
    dos2unix \
    doxygen \
    dpkg-dev \
    emacs \
    expect \
    exuberant-ctags \
    fakeroot \
    file \
    flex \
    fonts-dejavu-core \
    g++ \
    gawk \
    gcc \
    gcc-multilib \
    git \
    gnupg \
    libgoogle-perftools-dev \
    graphviz \
    gzip \
    haveged \
    hdparm \
    i2c-tools \
    iproute2 \
    iputils-ping \
    kmod \
    libc6-dev \
    libc6-i386 \
    libegl1 \
    libelf-dev \
    liberror-perl \
    libfontconfig1 \
    libfontconfig1:i386 \
    libgl1 \
    libglx0 \
    libgl1-mesa-dri \
    libglu1-mesa-dev \
    libgtk2.0-0t64 \
    libncurses6 \
    libncurses-dev \
    libsdl1.2-dev \
    libselinux1 \
    libsm6:i386 \
    libssl-dev \
    libstdc++6:i386 \
    libstdc++-14-dev \
    libtool \
    libx11-6 \
    libx11-6:i386 \
    libx11-xcb-dev \
    libxcb-randr0-dev \
    libxcb-shape0-dev \
    libxcb-xinerama0-dev \
    libxcb-xkb-dev \
    libxcb-xtest0-dev \
    libxext6 \
    libxext6:i386 \
    libxi-dev \
    libxi6 \
    libxinerama1 \
    libxkbcommon-dev \
    libxkbcommon-x11-dev \
    libxrandr2 \
    libxrender-dev \
    libxrender1 \
    libxrender1:i386 \
    libxtst6 \
    libgtk-3-0t64 \
    libcanberra-gtk3-module \
    locales \
    lz4 \
    make \
    mercurial \
    mesa-common-dev \
    mtd-utils \
    net-tools \
    ocl-icd-libopencl1 \
    ocl-icd-opencl-dev \
    opencl-headers \
    openssh-server \
    openssl \
    patch \
    pax \
    perl \
    psmisc \
    putty \
    pylint \
    python3-all \
    python3-dialog \
    python3-git \
    python3-jinja2 \
    python3-pexpect \
    python3-pip \
    python3-subunit \
    python3-venv \
    repo \
    rsync \
    screen \
    socat \
    sudo \
    sysvinit-utils \
    tar \
    texinfo \
    tig \
    tree \
    u-boot-tools \
    udev \
    unzip \
    util-linux \
    vim \
    wget \
    x11-apps \
    x11-utils \
    xdg-utils \
    xinetd \
    xmlto \
    xterm \
    xtrans-dev \
    xz-utils \
    zlib1g \
    zlib1g-dev \
    zlib1g:i386 \
    zstd \
    && apt-get autoremove -y --purge \
    && rm -rf /var/lib/apt/lists/*

## fix: xsim, hw_server and older bundled libraries still link against libtinfo
RUN ln -sf /usr/lib/x86_64-linux-gnu/libtinfo.so.6 /usr/lib/x86_64-linux-gnu/libtinfo.so.5 && \
    ln -sf /usr/lib/x86_64-linux-gnu/libncurses.so.6 /usr/lib/x86_64-linux-gnu/libncurses.so.5

## fix: bypass dash reconfigure limitation natively via symlinking
RUN ln -sf /bin/bash /bin/sh

RUN locale-gen en_US.UTF-8
ENV LANG=en_US.UTF-8 LANGUAGE=en_US:en LC_ALL=en_US.UTF-8

## Overwrite system user profiles if host mirrors collision index spaces
RUN if id "ubuntu" >/dev/null 2>&1; then userdel -r ubuntu || true; fi && \
    if getent group "$DOXXXER_GID"; then groupdel "$DOXXXER_GID" || true; fi

RUN groupadd -g "$DOXXXER_GID" "$USER" && \
    useradd -m -u "$DOXXXER_UID" -g "$DOXXXER_GID" -s /bin/bash "$USER" && \
    echo "$USER ALL=(ALL) NOPASSWD: ALL" >> /etc/sudoers && \
    adduser "$USER" sudo && \
    adduser "$USER" dialout

RUN mkdir -p /tools && chown ${USER}:${USER} /tools

WORKDIR /tmp
SHELL ["/bin/bash", "-c"]

RUN --mount=from=installer,target=/mnt/installer \
    --mount=type=bind,source=./install_config.txt,target=/tmp/install_config.txt \
    --mount=type=secret,id=XILINXMAIL,required=false \
    --mount=type=secret,id=XILINXLOGIN,required=false <<'EOF'
set -ex

INSTALLER_BIN=$(find /mnt/installer -name "FPGAs_AdaptiveSoCs_Unified_SDI_*${XILINXVERSION}_*_Lin64.bin" | head -n 1)
INSTALLER_TAR=$(find /mnt/installer -name "FPGAs_AdaptiveSoCs_Unified_SDI_*${XILINXVERSION}_*.tar" | head -n 1)

mkdir -p /tmp/extracted_xsetup

if [ -n "$INSTALLER_TAR" ]; then
    echo "=== Processing Full Offline Installer SFD (No Credentials Required) ==="
    tar -xf "$INSTALLER_TAR" -C /tmp/extracted_xsetup --strip-components=1
    cd /tmp/extracted_xsetup

elif [ -n "$INSTALLER_BIN" ]; then
    echo "=== Processing Web Installer Binary ==="
    if [ ! -f /run/secrets/XILINXMAIL ] || [ ! -f /run/secrets/XILINXLOGIN ]; then
        echo "Error: Web installer matched but credential secrets were not passed from the host!"
        exit 1
    fi

    export XILINXMAIL=$(cat /run/secrets/XILINXMAIL)
    export XILINXLOGIN=$(cat /run/secrets/XILINXLOGIN)

    "$INSTALLER_BIN" --keep --noexec --target /tmp/extracted_xsetup
    cd /tmp/extracted_xsetup

## heredoc: keep this indention!
    cat << 'EXP220' > /tmp/220.exp
match_max 100000
spawn ./xsetup -b AuthTokenGen
expect -re "E-mail Address:"
send -- "$env(XILINXMAIL)\r"
expect -re "Password:"
send -- "$env(XILINXLOGIN)\r"
expect eof
EXP220
## heredoc done
    su "${USER}" -c 'expect /tmp/220.exp'
else
    echo "Error: No matching Vivado installer file found in the build context!"
    exit 1
fi

cat << 'EXP210' > /tmp/210.exp
match_max 100000
spawn ./xsetup -b ConfigGen
expect -re "Please choose:"
send -- "1\r"
expect eof
EXP210
su "${USER}" -c 'expect /tmp/210.exp'

mkdir -p /tools/Xilinx
chown -R ${USER}:${USER} /tools/Xilinx

mkdir -p /home/${USER}/.Xilinx
cp /tmp/install_config.txt /home/${USER}/.Xilinx/install_config.txt

sed -i 's|^Destination=.*|Destination=/tools/Xilinx|g' /home/${USER}/.Xilinx/install_config.txt
chown -R ${USER}:${USER} /home/${USER}/.Xilinx

su "${USER}" -c './xsetup --agree XilinxEULA,3rdPartyEULA --batch Install --config /home/${USER}/.Xilinx/install_config.txt'

if [ -d "/tools/Xilinx/${XILINXVERSION}/data/xicom/cable_drivers/lin64/install_script/install_drivers" ]; then
    cd /tools/Xilinx/${XILINXVERSION}/data/xicom/cable_drivers/lin64/install_script/install_drivers
    mkdir -p /tools/Xilinx/.install-logs
    ./install_drivers > /tools/Xilinx/.install-logs/install_drivers.log 2>&1
fi

if [ -f "/tools/Xilinx/${XILINXVERSION}/Vitis/scripts/installLibs.sh" ]; then
    mkdir -p /tools/Xilinx/.install-logs
    /tools/Xilinx/${XILINXVERSION}/Vitis/scripts/installLibs.sh > /tools/Xilinx/.install-logs/installLibs.log 2>&1 \
        && echo "installLibs.sh: OK" >> /tools/Xilinx/.install-logs/installLibs.log \
        || echo "installLibs.sh: FAILED rc=$? (tolerated, see /tools/Xilinx/.install-logs/installLibs.log)" >> /tools/Xilinx/.install-logs/installLibs.log
fi

rm -rf /tools/Xilinx/.xinstall
rm -rf /tmp/extracted_xsetup /home/${USER}/.Xilinx /tmp/*.exp
EOF

RUN ln -sf /usr/bin/python3 /usr/bin/python
RUN pip3 install --no-cache-dir --break-system-packages kas

## ---- runtime compatibility layers (cheap, deliberately BELOW the
## ---- installer RUN: they must never invalidate the install cache) ----

## Packages the distrobox init script expects to install on first start;
## pre-installing here keeps `distrobox create --start` fast and offline-safe.
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
        xauth \
        openssh-client \
        libnss-myhostname \
        xdelta3 \
    && rm -rf /var/lib/apt/lists/*

## useradd for a very large uid (AD ranges, well over 100 million) would
## otherwise grow /var/log/lastlog to a ~31 GB sparse file in the writable
## layer.
RUN rm -f /var/log/lastlog

## Runtime user provisioning: the (root) entrypoint registers the caller's
## uid at start; legacy callers that start the container with `-u UID:GID`
## self-register the uid, which needs writable identity databases. This is
## a single-purpose build container where every user effectively has sudo.
RUN chmod 0666 /etc/passwd /etc/group

RUN echo 'ALL ALL=(ALL) NOPASSWD: ALL' > /etc/sudoers.d/build-users && \
    chmod 0440 /etc/sudoers.d/build-users

## Opt-in environment for login shells (distrobox, `bash -l`): bare container
## shells and kas builds stay free of the Xilinx PATH unless VIVADO_AUTOENV=1.
COPY --chmod=0644 zz-xilinx-env.sh /etc/profile.d/zz-xilinx-env.sh

## OCI labels - deliberately BELOW the installer RUN: any
## instruction placed above it invalidates the multi-hour install cache.
## revision: bump when the runtime contract (entrypoint, env file, layout)
## changes; checked by setup.sh doctor.
LABEL org.opencontainers.image.title="vivado-${XILINXVERSION}" \
      org.opencontainers.image.version="${XILINXVERSION}" \
      org.opencontainers.image.revision="dev-2026-12-16-3"

COPY xilinx-env /usr/local/etc/xilinx-env.sh
COPY --chmod=0755 entrypoint.sh /usr/local/bin/entrypoint.sh

## the entrypoint defaults RUN_USER to the baked build user:
ENV BUILD_USER=${USER}

## Stay root at container start: the entrypoint provisions the runtime user
## and drops privileges with setpriv. (Bare `docker run` without the
## entrypoint then also runs as root - acceptable for a build tool.)
USER root
WORKDIR /

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["/bin/bash"]
