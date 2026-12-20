# syntax=docker/dockerfile:1

ARG XILINXVERSION="2020.3"

FROM ubuntu:18.04 AS final
ENV DEBIAN_FRONTEND=noninteractive

ARG XILINXVERSION
## Generic build user: the image is built once with a fixed, neutral account
## (xilinx:1000) and serves any host uid at runtime - the entrypoint creates
## the caller's account on the fly (RUN_USER/RUN_UID/RUN_GID). setup.sh may
## still override these build args.
ARG USER=xilinx DOXXXER_UID=1000 DOXXXER_GID=1000
ENV XILINXVERSION=${XILINXVERSION}

RUN dpkg --add-architecture i386 \
    && apt-get update && apt-get install -y software-properties-common \
    && add-apt-repository universe \
    && apt-get update && apt-get install -y \
    libxcb-shape0-dev \
    libxcb-xinerama0-dev \
    aptitude \
    autoconf \
    automake \
    bc \
    bin86 \
    binutils \
    bison \
    bsdmainutils \
    build-essential \
    bzip2 \
    chrpath \
    cmake \
    cpio \
    curl \
    debianutils \
    device-tree-compiler \
    diffstat \
    dos2unix \
    doxygen \
    dpkg-dev:i386 \
    expect \
    fakeroot \
    file \
    flex \
    g++ \
    gawk \
    gcc \
    gcc-multilib \
    git \
    gnupg \
    google-perftools \
    graphviz \
    gzip \
    haveged \
    hdparm \
    i2c-tools \
    iproute2 \
    iputils-ping \
    kmod \
    lib32stdc++6 \
    libc6-dev \
    libc6-i386 \
    libegl1-mesa \
    libelf-dev \
    liberror-perl \
    libfontconfig1 \
    libfontconfig1:i386 \
    libgl1-mesa-dev \
    libgl1-mesa-dri \
    libgl1-mesa-glx \
    libglu1-mesa-dev \
    libgtk2.0-0:i386 \
    libncurses5 \
    libncurses5-dev \
    libncurses5:i386 \
    libncursesw5-dev \
    libsdl1.2-dev \
    libselinux1 \
    libsm6:i386 \
    libssl-dev \
    libstdc++6:i386 \
    libtinfo5 \
    libtool \
    libx11-6 \
    libx11-6:i386 \
    libx11-xcb-dev \
    libxcb-randr0-dev \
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
    locales \
    make \
    mercurial \
    mesa-common-dev \
    mtd-utils \
    ncurses-dev \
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
    pylint \
    python \
    python3-all \
    python3-dialog \
    python3-git \
    python3-jinja2 \
    python3-pexpect \
    python3-pip \
    python3-subunit \
    python3-venv \
    rsync \
    screen \
    socat \
    software-properties-common \
    sudo \
    sysvinit-utils \
    tar \
    texinfo \
    tftpd \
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

RUN echo "dash dash/sh boolean false" | debconf-set-selections && dpkg-reconfigure dash
RUN locale-gen en_US.UTF-8
ENV LANG=en_US.UTF-8 LANGUAGE=en_US:en LC_ALL=en_US.UTF-8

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
    --mount=type=secret,id=XILINXMAIL \
    --mount=type=secret,id=XILINXLOGIN <<'EOF'
set -ex

export XILINXMAIL=$(cat /run/secrets/XILINXMAIL)
export XILINXLOGIN=$(cat /run/secrets/XILINXLOGIN)

PETALINUX_BIN=$( find /mnt/installer -name "petalinux-v${XILINXVERSION}-*-installer.run" | head -n 1 )
if [ -z "$PETALINUX_BIN" ]; then
    echo "Petalinux binary not found!"
    exit 1
fi

cd /tmp
mkdir -p /tools/petalinux/${XILINXVERSION}
chown -R "${USER}":"${USER}" /tools/petalinux/${XILINXVERSION}

## The .run pages each license through `less`. On the BuildKit pty that
## pager waits for keystrokes at its ":" prompt (the byte-count dance this
## script used to do is TERM-sensitive and deadlocked), while a fixed
## expect timeout silently kills the multi-minute silent extraction and
## bakes a partial tree in with rc 0. Shim `less` to cat for this call
## only, so the flow is pure read prompts, answer them by pattern, and
## let `set timeout -1` cover the long silent phases (wait for eof only).
mkdir -p /tmp/plnx-shim
printf '#!/bin/sh\ncat "$@"\n' > /tmp/plnx-shim/less
chmod 755 /tmp/plnx-shim/less

cat << 'EXP100' > /tmp/100.exp
#!/usr/bin/expect -f
set timeout -1
set INSTALLER [lindex $argv 0]
set DIR [lindex $argv 1]
log_user 0
spawn $INSTALLER --log /tmp/petalinux_installation_log --dir $DIR
match_max 100000
expect {
    -re {Press Enter to display the license agreements}    { send -- "\r"; exp_continue }
    -re {\[y/N\] > }                         { send -- "y\r"; exp_continue }
    -re {Please input "y" to proceed the installation}     { send -- "y\r"; exp_continue }
    -re {continue to install PetaLinux in that directory}  { send -- "y\r"; exp_continue }
    eof
}
catch wait result
set rc [lindex $result 3]
puts "petalinux installer exit code: ${rc}"
exit $rc
EXP100
su -m "${USER}" -c "PATH=/tmp/plnx-shim:\$PATH expect /tmp/100.exp ${PETALINUX_BIN} /tools/petalinux/${XILINXVERSION}"
rm -rf /tmp/plnx-shim /tmp/100.exp
## fail fast: the historical failure was a half-installed tree accepted
## with rc 0 (no settings.sh, petalinux-* missing at runtime)
if [ ! -f "/tools/petalinux/${XILINXVERSION}/settings.sh" ]; then
    echo "FATAL: PetaLinux install left no settings.sh under /tools/petalinux/${XILINXVERSION}:"
    ls -la "/tools/petalinux/${XILINXVERSION}" 2>/dev/null | head -20 || true
    tail -n 20 /tmp/petalinux_installation_log 2>/dev/null || true
    exit 1
fi

INSTALLER_BIN=$(find /mnt/installer -name "Xilinx_Unified_${XILINXVERSION}_*_Lin64.bin" | head -n 1)
if [ -z "$INSTALLER_BIN" ]; then
    echo "Installer binary not found!"
    exit 1
fi

"$INSTALLER_BIN" --keep --noexec --target /tmp/extracted_xsetup
cd /tmp/extracted_xsetup

cat << 'EXP210' > /tmp/210.exp
#!/usr/bin/expect -f
set timeout -1
match_max 100000
spawn ./xsetup -b ConfigGen
expect -re "Please choose:"
send -- "1\r"
expect eof
EXP210
su -m "${USER}" -c 'expect /tmp/210.exp'

cat << 'EXP220' > /tmp/220.exp
#!/usr/bin/expect -f
set timeout -1
match_max 100000
spawn ./xsetup -b AuthTokenGen
## 2020.1 asks "User ID:"; newer xsetup generations ask "E-mail Address:"
expect -re "User ID:|E-mail Address:"
send -- "$env(XILINXMAIL)\r"
expect -re "Password:"
send -- "$env(XILINXLOGIN)\r"
expect eof
EXP220
su -m "${USER}" -c 'expect /tmp/220.exp'

mkdir -p /home/${USER}/.Xilinx
cp /tmp/install_config.txt /home/${USER}/.Xilinx/install_config.txt
chown -R ${USER}:${USER} /home/${USER}/.Xilinx

## fixes: the known xilinx installer issue of hanging installers
su -l "${USER}" -c "
    export XILINXVERSION=${XILINXVERSION}
    cd /tmp/extracted_xsetup
    ./xsetup --agree XilinxEULA,3rdPartyEULA,WebTalkTerms --batch Install --config /home/${USER}/.Xilinx/install_config.txt
"
pkill -9 -f "xsetup" || true
pkill -9 -f "Xilinx" || true
pkill -9 -f "java" || true
pkill -9 -f "disne" || true
pkill -9 -f "xreg" || true
sleep 2

## fail fast: the pkills above tolerate a hanging installer; a half-written
## /tools/Xilinx (no settings64.sh) must abort the build, not ship silently
if ! find /tools/Xilinx -maxdepth 4 -type f -name settings64.sh 2>/dev/null | grep -q .; then
    echo "FATAL: Vivado/Vitis install incomplete (no settings64.sh under /tools/Xilinx):"
    ls -la /tools/Xilinx 2>/dev/null | head -20 || true
    exit 1
fi

## Xilnix y2k patch
## https://support.xilinx.com/s/article/76960?language=en_US
Y2K_ZIP=$(find /mnt/installer -name "y2k22_patch-*.zip" | head -n 1)
if [ -n "$Y2K_ZIP" ]; then
    echo "Applying y2k22 patch..."
    mkdir -p /tmp/y2k_patch
    unzip -q "$Y2K_ZIP" -d /tmp/y2k_patch
    cp -rf /tmp/y2k_patch/y2k22_patch /tools/Xilinx/
    export LD_LIBRARY_PATH=/tools/Xilinx/Vivado/${XILINXVERSION}/tps/lnx64/python-3.8.3/lib/
    /tools/Xilinx/Vivado/${XILINXVERSION}/tps/lnx64/python-3.8.3/bin/python3 /tools/Xilinx/y2k22_patch/patch.py
    rm -rf /tmp/y2k_patch
fi

if [ -d "/tools/Xilinx/Vitis/${XILINXVERSION}/data/xicom/cable_drivers/lin64/install_script/install_drivers" ]; then
    cd /tools/Xilinx/Vitis/${XILINXVERSION}/data/xicom/cable_drivers/lin64/install_script/install_drivers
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
RUN pip3 install --no-cache-dir --upgrade pip setuptools wheel && \
    pip3 install --no-cache-dir kas

## ---- runtime compatibility layers (cheap, deliberately BELOW the
## ---- installer RUN: they must never invalidate the install cache) ----

## Packages the distrobox init script expects to install on first start;
## pre-installing here keeps `distrobox create --start` fast and offline-safe.
## setpriv: on bionic the binary is a separate (universe) package split out
## of util-linux (focal folded it back in); the entrypoint's privilege
## handover needs it.
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
        xauth \
        openssh-client \
        libnss-myhostname \
        xdelta3 \
        setpriv \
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
      org.opencontainers.image.revision="dev-2026-12-20-1"

COPY xilinx-env /usr/local/etc/xilinx-env.sh
COPY --chmod=0755 entrypoint.sh /usr/local/bin/entrypoint.sh

## the entrypoint defaults RUN_USER to the baked build user:
ENV BUILD_USER=${USER}

## Per-user BitBake defaults kept from this branch (default build user's
## home; runtime users bring their own conf): rm_work keeps Yocto sstate lean
RUN mkdir -p /home/${USER}/.bitbake && \
    echo 'INHERIT += "rm_work"' > /home/${USER}/.bitbake/site.conf && \
    chown -R ${USER}:${USER} /home/${USER}/.bitbake

## Stay root at container start: the entrypoint provisions the runtime user
## and drops privileges with setpriv. (Bare `docker run` without the
## entrypoint then also runs as root - acceptable for a build tool.)
USER root
WORKDIR /

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["/bin/bash"]
