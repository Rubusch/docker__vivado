# Load the AMD tools environment in login shells (distrobox, `bash -l`).
# Opt-in: bare containers and kas builds keep a clean PATH unless
# VIVADO_AUTOENV is set (e.g. docker run -e VIVADO_AUTOENV=1).
if [ -n "${VIVADO_AUTOENV:-}" ] && [ -r /usr/local/etc/xilinx-env.sh ]; then
    . /usr/local/etc/xilinx-env.sh
fi
