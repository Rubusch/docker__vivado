#!/bin/bash
# tests/selftest.sh - self-checks for the Vivado 2020.3 container project.
#
# Usage: tests/selftest.sh [static|mock|image|all]   (default: all = static+mock)
#
#   static  no docker needed: syntax, layout, Dockerfile cache rules,
#           setup.sh argument contract, skills/agent-files structure
#   mock    builds tests/mock-installer into a throwaway image
#           (SELFTEST_MOCK_IMAGE) and exercises run/exec/parallel/exclusive
#           behavior plus the vivado-exec timeout ladder against it
#   image   read-only checks against the real image ($VIVADO_IMAGE or
#           vivado-<version>): doctor, tools on PATH, silent entrypoint
#           (only decidable on images that have the revision label),
#           optional WebPACK synthesis smoke with SELFTEST_SYNTH=1
#   all     static + mock
#
# Environment overrides:
#   SELFTEST_MOCK_IMAGE    default vivado-<version>-mocktest
#   SELFTEST_DOWNLOADDIR   default /tmp/opencode/selftest-mockdl
#   SELFTEST_SYNTH=1       allow synth_design smoke (image level)
#
# Rules: never deletes images; removes only containers it labeled
# vivado.label=selftest; never touches the production tag.
# Exit code = number of FAILs.

set -u

HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
REPO="$(cd "${HERE}/.." && pwd)"
cd "${REPO}"

VERSION="$(grep -m 1 '^ARG XILINXVERSION=' docker/Dockerfile | cut -d'"' -f2)"
[ -n "${VERSION}" ] || { echo "selftest: cannot read XILINXVERSION" >&2; exit 1; }

MOCK_IMAGE="${SELFTEST_MOCK_IMAGE:-vivado-${VERSION}-mocktest}"
MOCK_DL="${SELFTEST_DOWNLOADDIR:-/tmp/opencode/selftest-mockdl}"
IMAGE="${VIVADO_IMAGE:-vivado-${VERSION}}"
EXEC_BIN="${REPO}/.agents/skills/vivado-exec/scripts/vivado-exec"
SEL_LABEL_KEY="vivado.label"
SEL_LABEL_VAL="selftest"

LEVEL="${1:-all}"
case "${LEVEL}" in static|mock|image|all) ;; *)
    echo "usage: $0 [static|mock|image|all]" >&2; exit 2 ;;
esac

PASS=0; FAIL=0; SKIP=0; WARN=0
FAILED_NAMES=""

pass() { PASS=$((PASS+1)); printf 'PASS %s\n' "$1"; }
skip() { SKIP=$((SKIP+1)); printf 'SKIP %s (%s)\n' "$1" "$2"; }
warn() { WARN=$((WARN+1)); printf 'WARN %s (%s)\n' "$1" "$2"; }
fail() {
    FAIL=$((FAIL+1)); FAILED_NAMES="${FAILED_NAMES}
  - $1"
    printf 'FAIL %s' "$1"
    [ $# -gt 1 ] && printf ': %s' "$2"
    printf '\n'
}

# expect_rc NAME WANT_RC cmd...  -> captures combined output
expect_rc() {
    local name="$1" want="$2" out rc
    shift 2
    out="$("$@" 2>&1)"; rc=$?
    if [ "${rc}" -eq "${want}" ]; then
        pass "${name}"
    else
        fail "${name}" "rc=${rc} want=${want} out=<<$(printf '%s' "${out}" | tail -1)>>"
    fi
}

# expect_out NAME WANT_OUTPUT cmd...
expect_out() {
    local name="$1" want="$2" out rc
    shift 2
    out="$("$@" 2>&1)"; rc=$?
    if [ "${out}" = "${want}" ]; then
        pass "${name}"
    else
        fail "${name}" "got <<$(printf '%s' "${out}" | tail -3 | tr '\n' '|')>> want <<${want}>>"
    fi
}

docker_ok() { docker info > /dev/null 2>&1; }

selftest_containers() {
    docker ps -aq --filter "label=${SEL_LABEL_KEY}=${SEL_LABEL_VAL}" 2>/dev/null
}

cleanup() {
    local ids
    ids="$(selftest_containers)"
    if [ -n "${ids}" ]; then
        # shellcheck disable=SC2086
        docker rm -f ${ids} > /dev/null 2>&1 || true
    fi
}

## ------------------------------------------------------------------- static
level_static() {
    echo "=== static ==="

    local f
    for f in setup.sh docker/entrypoint.sh "${EXEC_BIN}" tests/selftest.sh; do
        expect_rc "bash -n ${f}" 0 bash -n "${f}"
    done
    if command -v dash > /dev/null 2>&1; then
        for f in tests/mock-installer/xsetup tests/mock-installer/make-fixture-tar.sh; do
            expect_rc "dash -n ${f}" 0 dash -n "${f}"
        done
    else
        skip "dash -n installer fixture" "dash not installed"
    fi
    expect_rc "setup.sh runs via /bin/sh (help)" 0 /bin/sh ./setup.sh help

    # Dockerfile cache rule: LABEL revision must sit BELOW the installer RUN
    local il ll
    il="$(grep -n 'RUN --mount=from=installer' docker/Dockerfile | head -1 | cut -d: -f1)"
    ll="$(grep -n 'org.opencontainers.image.revision' docker/Dockerfile | head -1 | cut -d: -f1)"
    if [ -n "${il}" ] && [ -n "${ll}" ] && [ "${ll}" -gt "${il}" ]; then
        pass "Dockerfile: revision label below installer RUN (${il} < ${ll})"
    else
        fail "Dockerfile: revision label must be below installer RUN" "RUN=${il:-none} LABEL=${ll:-none}"
    fi
    grep -q 'COPY xilinx-env /usr/local/etc/xilinx-env.sh' docker/Dockerfile \
        && grep -q 'COPY --chmod=0755 entrypoint.sh' docker/Dockerfile \
        && pass "Dockerfile: entrypoint/env COPY present" \
        || fail "Dockerfile" "entrypoint or xilinx-env COPY missing"

    # expect drivers must wait out the silent installer phases: expect's
    # 10 s default once silently truncated the PetaLinux install to a
    # partial tree (expect still exited 0). Every heredoc needs -1.
    local exp
    for exp in EXP100 EXP210 EXP220; do
        if sed -n "/<< *'${exp}'/,/^${exp}\$/p" docker/Dockerfile | grep -q 'set timeout -1'; then
            pass "expect ${exp}: sets 'set timeout -1'"
        else
            fail "expect ${exp}: sets 'set timeout -1'" "silent installer phases would time out"
        fi
    done
    grep -q 'plnx-shim/less' docker/Dockerfile \
        && pass "Dockerfile: license pager less shimmed to cat (pty-safety)" \
        || fail "Dockerfile: license pager shim" "less->cat shim missing (less deadlocks expect on a pty)"
    # the 2020.1 AuthTokenGen prompt is "User ID:"; answering only
    # "E-mail Address:" (newer xsetup generations) hangs the build
    sed -n "/<< *'EXP220'/,/^EXP220\$/p" docker/Dockerfile | grep -q 'User ID' \
        && pass "Dockerfile: EXP220 answers the 2020.1 'User ID:' prompt" \
        || fail "Dockerfile: EXP220 User ID prompt" "AuthTokenGen would wait forever on 2020.1"
    grep -q 'settings.sh" ]; then' docker/Dockerfile \
        && pass "Dockerfile: post-PetaLinux-install settings.sh assertion" \
        || fail "Dockerfile: post-install assertion" "partial PetaLinux tree would ship silently"

    # runtime user model contract (revision dev-2026-12-16-1):
    # generic baked user, root entrypoint + setpriv handover, distrobox fixes
    grep -Eq '^ARG USER=xilinx DOXXXER_UID=1000 DOXXXER_GID=1000$' docker/Dockerfile \
        && pass "Dockerfile: generic build user defaults (xilinx 1000:1000)" \
        || fail "Dockerfile: generic build user defaults" "ARG USER/DOXXXER_* defaults wrong"
    grep -q '^USER root$' docker/Dockerfile \
        && pass "Dockerfile: image starts as root (entrypoint drops priv)" \
        || fail "Dockerfile" "USER root missing"
    grep -q 'ENV BUILD_USER' docker/Dockerfile \
        && pass "Dockerfile: BUILD_USER baked for entrypoint default" \
        || fail "Dockerfile" "ENV BUILD_USER missing"
    grep -q 'rm -f /var/log/lastlog' docker/Dockerfile \
        && pass "Dockerfile: lastlog removed (huge-uid sparse growth fix)" \
        || fail "Dockerfile" "lastlog removal missing"
    grep -q 'chmod 0666 /etc/passwd /etc/group' docker/Dockerfile \
        && pass "Dockerfile: passwd/group writable (legacy -u callers)" \
        || fail "Dockerfile" "passwd/group chmod missing"
    grep -q 'sudoers.d/build-users' docker/Dockerfile \
        && pass "Dockerfile: sudoers.d/build-users present" \
        || fail "Dockerfile" "sudoers.d/build-users missing"
    grep -q 'COPY --chmod=0644 zz-xilinx-env.sh /etc/profile.d/' docker/Dockerfile \
        && [ -f docker/zz-xilinx-env.sh ] \
        && pass "Dockerfile: opt-in profile.d env shipped" \
        || fail "Dockerfile" "profile.d opt-in env missing"

    grep -q 'setpriv' docker/entrypoint.sh \
        && grep -q 'RUN_GROUPS' docker/entrypoint.sh \
        && pass "entrypoint: setpriv handover implemented" \
        || fail "entrypoint" "setpriv/RUN_GROUPS missing"
    grep -q 'RUN_UID=' setup.sh && grep -q 'VIVADO_PRIVILEGED' setup.sh \
        && pass "setup.sh: RUN_* identity passing + VIVADO_PRIVILEGED" \
        || fail "setup.sh" "RUN_*/VIVADO_PRIVILEGED missing"
    grep -q '/tools/Xilinx/Vivado/' docker/xilinx-env \
        && pass "xilinx-env: pre-2025 layout fallback present" \
        || fail "xilinx-env" "pre-2025 layout fallback missing"

    local m
    for m in docker/entrypoint.sh docker/xilinx-env docker/.dockerignore; do
        [ -f "${m}" ] && pass "exists ${m}" || fail "exists ${m}"
    done

    # setup.sh argument contract (no image needed)
    expect_rc "setup.sh unknown command -> 2" 2 /bin/sh ./setup.sh frobnicate
    expect_rc "setup.sh run without -- -> 2" 2 /bin/sh ./setup.sh run echo
    expect_rc "setup.sh run -- empty -> 2" 2 /bin/sh ./setup.sh run --

    # skills and agent files
    local s
    for s in vivado-exec vivado-linux-run vivado-kas-build; do
        if grep -q "^name: ${s}$" ".agents/skills/${s}/SKILL.md" 2>/dev/null; then
            pass "skill ${s} has frontmatter name"
        else
            fail "skill ${s} frontmatter" "missing .agents/skills/${s}/SKILL.md or name:"
        fi
        if [ -e ".claude/skills/${s}/SKILL.md" ]; then
            pass ".claude bridge ${s}"
        else
            fail ".claude bridge ${s}" "broken symlink or missing dir"
        fi
    done
    expect_out "CLAUDE.md bridges AGENTS.md" "@AGENTS.md" head -n 1 CLAUDE.md

    # generated artifacts must be git-ignored, not untracked noise
    local gn
    gn="$(git status --porcelain 2>/dev/null | grep -E 'docker/(\.env|workspace|configs/\.Xilinx)$')"
    [ -z "${gn}" ] && pass "generated docker artifacts git-ignored" \
                   || fail "generated docker artifacts git-ignored" "${gn}"

    # vivado-exec dry-run: prints, starts nothing
    if docker_ok; then
        local before after
        before="$(docker ps -q | wc -l)"
        expect_rc "vivado-exec --dry-run" 0 "${EXEC_BIN}" --dry-run echo hi
        after="$(docker ps -q | wc -l)"
        [ "${before}" = "${after}" ] && pass "vivado-exec --dry-run starts nothing" \
                                    || fail "vivado-exec --dry-run starts nothing"
    else
        skip "vivado-exec --dry-run" "docker not reachable"
    fi
    expect_rc "vivado-exec missing option value -> 64" 64 "${EXEC_BIN}" --timeout
    expect_rc "vivado-exec unknown option -> 2" 2 "${EXEC_BIN}" --bogus
    expect_rc "vivado-exec --timeout 0 accepted" 0 "${EXEC_BIN}" --dry-run --timeout 0 echo hi
    expect_rc "vivado-exec --timeout -5 -> 2" 2 "${EXEC_BIN}" --dry-run --timeout -5 echo hi
    expect_rc "vivado-exec --timeout abc -> 2" 2 "${EXEC_BIN}" --dry-run --timeout abc echo hi
    # run/shell default to the container home: image WORKDIR is /
    grep -q -- '-w "/home/${RUN_USER}"' setup.sh \
        && pass "setup.sh: shell default -w home" \
        || fail "setup.sh: shell default -w home" "-w /home/\${RUN_USER} missing"
    # installer dir: normalized so find/--build-context append exactly one
    # trailing slash (needed to traverse a symlinked DOWNLOADDIR)
    grep -q -- 'DOWNLOADDIR="${DOWNLOADDIR%/}"' setup.sh \
        && pass "setup.sh: DOWNLOADDIR normalized (one trailing slash at use sites)" \
        || fail "setup.sh: DOWNLOADDIR normalized" 'trailing-slash normalization missing'

    if command -v shellcheck > /dev/null 2>&1; then
        expect_rc "shellcheck (warnings not fatal? see log)" 0 \
            shellcheck -S warning setup.sh docker/entrypoint.sh "${EXEC_BIN}"
    else
        skip "shellcheck" "not installed on host"
    fi
}

## --------------------------------------------------------------------- mock
run_mock()  { VIVADO_IMAGE="${MOCK_IMAGE}" ./setup.sh run --label "${SEL_LABEL_VAL}" -- "$@"; }
run_mock_wd() { local wd="$1"; shift; VIVADO_IMAGE="${MOCK_IMAGE}" ./setup.sh run \
                    --label "${SEL_LABEL_VAL}" --workdir "${wd}" -- "$@"; }
exec_mock() { VIVADO_IMAGE="${MOCK_IMAGE}" "${EXEC_BIN}" --label "${SEL_LABEL_VAL}" "$@"; }

level_mock() {
    echo "=== mock ==="
    if ! docker_ok; then
        skip "mock level" "docker not reachable"
        return
    fi

    local prod_before
    prod_before="$(docker image inspect -f '{{.Id}}' "vivado-${VERSION}" 2>/dev/null || echo none)"

    expect_rc "fixture bin builds" 0 tests/mock-installer/make-fixture-tar.sh "${MOCK_DL}"
    local blog="/tmp/opencode/selftest-mock-build.log"
    local rc
    ## this branch builds from the web-installer .bin, which requires the
    ## XILINXMAIL/XILINXLOGIN build secrets (dummy values suffice here).
    XILINXMAIL="${XILINXMAIL:-mock@invalid.example}" XILINXLOGIN="${XILINXLOGIN:-mock}" \
        VIVADO_IMAGE="${MOCK_IMAGE}" DOWNLOADDIR="${MOCK_DL}" \
        ./setup.sh build --force > "${blog}" 2>&1; rc=$?
    if [ "${rc}" -eq 0 ]; then
        pass "mock image ${MOCK_IMAGE} builds (log: ${blog})"
    else
        fail "mock image build" "rc=${rc}; tail: $(tail -3 "${blog}" | tr '\n' '|')"
    fi
    if grep -q 'CACHED' "${blog}"; then
        pass "buildx cache reused (CACHED lines present)"
    else
        warn "buildx cache reuse" "no CACHED lines (slow rebuild ahead?)"
    fi

    expect_out "run: echo passthrough" "selftest-ok" run_mock echo selftest-ok
    expect_rc "run: rc passthrough (false -> 1)" 1 run_mock false
    expect_rc "run: rc passthrough (exit 42)" 42 run_mock bash -c 'exit 42'
    expect_out "run: quoting survives" "a b" run_mock bash -c 'echo a b'
    expect_rc "mock marker /tools/Xilinx/.mock" 0 run_mock test -f /tools/Xilinx/.mock
    expect_rc "xilinx-env.sh in image" 0 run_mock test -f /usr/local/etc/xilinx-env.sh
    expect_rc "settings stubs present" 0 run_mock test -x /tools/Xilinx/"${VERSION}"/Vivado/bin/vivado
    expect_rc "bare run has NO Xilinx env" 0 run_mock bash -c '! command -v vivado'
    expect_out "silent entrypoint (mock)" "sentinel" run_mock echo sentinel

    # ---- working directory: default home, --workdir resolution ----
    expect_out "workdir: default cwd is the container home" "/home/$(whoami)" \
        run_mock pwd
    expect_out "workdir: host workspace path maps to container" "/home/$(whoami)/workspace" \
        run_mock_wd "${REPO}/docker/workspace" pwd
    expect_out "workdir: relative --workdir resolves from the caller's dir" \
        "/home/$(whoami)/workspace" \
        bash -c "cd docker && VIVADO_IMAGE='${MOCK_IMAGE}' ../setup.sh run \
                 --label '${SEL_LABEL_VAL}' --workdir workspace -- pwd"

    # environment loads through xilinx-env
    expect_rc "env: vivado resolves after source" 0 \
        run_mock bash -c '. /usr/local/etc/xilinx-env.sh && command -v vivado >/dev/null && command -v xsdb >/dev/null'

    # PetaLinux is part of this branch's image (stub-installed in mock builds)
    expect_rc "petalinux: settings.sh installed" 0 \
        run_mock test -f "/tools/petalinux/${VERSION}/settings.sh"
    expect_rc "petalinux: tools available after env source" 0 \
        run_mock bash -c ". /usr/local/etc/xilinx-env.sh && command -v petalinux-config >/dev/null && command -v petalinux-create >/dev/null && [ -n \"\${PETALINUX}\" ]"
    expect_out "petalinux: stub tool runs" "petalinux-create (mock installer stub)" \
        run_mock bash -c ". /usr/local/etc/xilinx-env.sh && petalinux-create"

    # ---- runtime user model (entrypoint provisioning + setpriv) ----
    # default through setup.sh: host identity, provisioned per start
    expect_out "user: default run uses host uid"  "$(id -u)"  run_mock id -u
    expect_out "user: default run uses host name" "$(whoami)" run_mock id -un
    expect_out "user: HOME is /home/<user>" "/home/$(whoami)" \
        run_mock bash -c 'echo "$HOME"'
    expect_rc "user: workspace top dir writable" 0 \
        run_mock bash -c 'touch "$HOME/workspace/.selftest-probe" && rm -f "$HOME/workspace/.selftest-probe"'
    expect_out "user: sudo works for provisioned user" "0" \
        run_mock bash -c 'sudo -n id -u'
    expect_rc "image: /var/log/lastlog absent" 0 run_mock bash -c 'test ! -e /var/log/lastlog'
    expect_rc "image: /etc/passwd writable" 0 run_mock test -w /etc/passwd

    # DISPLAY must survive the setpriv handover
    out="$(DISPLAY=:99 VIVADO_IMAGE="${MOCK_IMAGE}" ./setup.sh run -- \
        bash -c 'echo "$DISPLAY"' 2>/dev/null)"
    [ "${out}" = ":99" ] && pass "user: DISPLAY survives setpriv" \
                        || fail "user: DISPLAY survives setpriv" "<<${out}>>"

    # RUN_UID/RUN_GID override with RUN_GROUPS unset -> --init-groups branch
    out="$(RUN_GROUPS= VIVADO_IMAGE="${MOCK_IMAGE}" ./setup.sh run -- \
        bash -c 'echo "$(id -u):$(id -g)"' 2>/dev/null)"
    [ "${out}" = "$(id -u):$(id -g)" ] && pass "user: init-groups branch (host groups)" \
                                      || fail "user: init-groups branch" "<<${out}>>"

    # raw-container identities (bypassing setup.sh defaults)
    rawrun() { docker run --rm -l "${SEL_LABEL_KEY}=${SEL_LABEL_VAL}" "$@"; }
    expect_out "user: no RUN_* defaults to baked user" "xilinx" \
        rawrun "${MOCK_IMAGE}" id -un
    expect_out "user: RUN_UID=0 stays root" "0" \
        rawrun -e RUN_UID=0 "${MOCK_IMAGE}" id -u
    expect_out "user: bogus RUN_USER falls back" "user4242" \
        rawrun -e 'RUN_USER=has space!' -e RUN_UID=4242 "${MOCK_IMAGE}" id -un
    expect_out "user: RUN_GROUPS grants the extra group" "1" \
        rawrun -e RUN_UID=4242 -e RUN_GROUPS=6 "${MOCK_IMAGE}" \
        bash -c 'id -G | tr " " "\n" | grep -cx 6'

    # legacy `-u UID:GID` callers (prod setup.sh contract): self-registration
    out="$(rawrun -u 1234:5678 -e USER=legacytester "${MOCK_IMAGE}" \
        bash -c 'printf "%s %s" "$(id -un)" "$(sudo -n id -u)"' 2>/dev/null)"
    [ "${out}" = "legacytester 0" ] && pass "user: legacy -u registers name + sudo" \
                                   || fail "user: legacy -u registers name + sudo" "<<${out}>>"

    # /etc/profile.d env is opt-in (VIVADO_AUTOENV)
    expect_rc "profile.d: login env off by default" 1 \
        rawrun "${MOCK_IMAGE}" bash -lc 'command -v vivado'
    expect_rc "profile.d: VIVADO_AUTOENV=1 loads env" 0 \
        rawrun -e VIVADO_AUTOENV=1 "${MOCK_IMAGE}" bash -lc 'command -v vivado'

    # parallel containers (poll instead of a fixed sleep: container start
    # can take seconds on a busy daemon, a short sleep would race it)
    VIVADO_IMAGE="${MOCK_IMAGE}" ./setup.sh run --label "${SEL_LABEL_VAL}" -- sleep 6 >/dev/null 2>&1 &
    local p1=$!
    VIVADO_IMAGE="${MOCK_IMAGE}" ./setup.sh run --label "${SEL_LABEL_VAL}" -- sleep 6 >/dev/null 2>&1 &
    local p2=$!
    local running=0 i
    for i in $(seq 1 20); do
        running="$(docker ps -q --filter "label=${SEL_LABEL_KEY}=${SEL_LABEL_VAL}" | wc -l)"
        [ "${running}" -ge 2 ] && break
        sleep 0.5
    done
    if [ "${running}" -ge 2 ]; then
        pass "two run containers in parallel (${running})"
    else
        fail "two run containers in parallel" "only ${running} visible"
    fi
    wait "${p1}"; local r1=$?
    wait "${p2}"; local r2=$?
    [ "${r1}" -eq 0 ] && [ "${r2}" -eq 0 ] && pass "parallel runs exited 0" \
                      || fail "parallel runs exited 0" "rc ${r1}/${r2}"

    # exclusivity of the interactive shell (fixed container name)
    local cname="${MOCK_IMAGE//[:\/]/-}"
    docker run -d --name "${cname}" -l "${SEL_LABEL_KEY}=${SEL_LABEL_VAL}" \
        "${MOCK_IMAGE}" sleep 15 > /dev/null
    local out rc2
    out="$(VIVADO_IMAGE="${MOCK_IMAGE}" ./setup.sh shell </dev/null 2>&1)"; rc2=$?
    if [ "${rc2}" -ne 0 ] && printf '%s' "${out}" | grep -qi 'already in use'; then
        pass "second shell refused (already in use)"
    else
        fail "second shell refused" "rc=${rc2} out=<<$(printf '%s' "${out}" | tail -1)>>"
    fi
    docker rm -f "${cname}" > /dev/null 2>&1

    # vivado-exec against mock
    expect_out "exec: argument payload" "exec-ok" exec_mock 'echo exec-ok'
    out="$(echo 'echo stdin-ok' | VIVADO_IMAGE="${MOCK_IMAGE}" "${EXEC_BIN}" --label "${SEL_LABEL_VAL}" 2>&1)"
    [ "${out}" = "stdin-ok" ] && pass "exec: stdin payload" || fail "exec: stdin payload" "<<${out}>>"
    expect_rc "exec: rc passthrough (false -> 1)" 1 exec_mock false
    expect_rc "exec: env loaded by default" 0 exec_mock 'command -v vivado >/dev/null'
    expect_rc "exec: --no-env leaves env unloaded" 1 exec_mock --no-env 'command -v vivado'
    expect_rc "exec: timeout -> 124" 124 exec_mock --timeout 3 'sleep 30'
    expect_rc "exec: no leftover container after timeout" 0 \
        bash -c "test -z \"\$(docker ps -aq --filter label=${SEL_LABEL_KEY}=${SEL_LABEL_VAL})\""

    # production image untouched
    local prod_after
    prod_after="$(docker image inspect -f '{{.Id}}' "vivado-${VERSION}" 2>/dev/null || echo none)"
    [ "${prod_before}" = "${prod_after}" ] \
        && pass "production image ${prod_before:7:12} unchanged" \
        || fail "production image changed!" "${prod_before} -> ${prod_after}"
}

## -------------------------------------------------------------------- image
level_image() {
    echo "=== image (${IMAGE}) ==="
    if ! docker_ok || ! docker image inspect "${IMAGE}" > /dev/null 2>&1; then
        skip "image level" "image ${IMAGE} missing"
        return
    fi

    expect_rc "doctor" 0 ./setup.sh doctor
    expect_rc "exec: vivado -version" 0 env VIVADO_IMAGE="${IMAGE}" "${EXEC_BIN}" 'vivado -version'
    expect_rc "exec: xsdb resolves" 0 env VIVADO_IMAGE="${IMAGE}" "${EXEC_BIN}" 'command -v xsdb >/dev/null'
    expect_rc "exec: petalinux-create resolves" 0 env VIVADO_IMAGE="${IMAGE}" "${EXEC_BIN}" 'command -v petalinux-create >/dev/null'

    local rev silent
    rev="$(docker image inspect "${IMAGE}" -f "{{index .Config.Labels \"org.opencontainers.image.revision\"}}" 2>/dev/null || true)"
    silent="$(VIVADO_IMAGE="${IMAGE}" ./setup.sh run -- echo sentinel | tail -1)"
    if [ "${rev}" = "<no value>" ] || [ -z "${rev}" ]; then
        skip "silent entrypoint" "image predates revision label (banner era)"
    elif [ "${silent}" = "sentinel" ]; then
        pass "silent entrypoint"
    else
        fail "silent entrypoint" "output tail <<${silent}>>"
    fi

    if [ "${SELFTEST_SYNTH:-0}" = "1" ] && [ "${IMAGE}" != "${MOCK_IMAGE}" ]; then
        local tcl out rc tcl_ctr
        tcl="${REPO}/docker/workspace/.selftest-synth.$$.tcl"
        mkdir -p "${REPO}/docker/workspace"
        tcl_ctr="/home/$(whoami)/workspace/$(basename "${tcl}")"
        # plain (non-BD) synth: create_bd_port errors in batch mode without
        # a block design, so synthesize a tiny counter read from Verilog
        printf 'file mkdir /tmp/selftest-synth\ncd /tmp/selftest-synth\ncreate_project -in_memory -part xc7z010clg400-1\nset fo [open cnt.v w]\nputs $fo {module cnt(input clk, output reg [3:0] q); always @(posedge clk) q <= q + 1; endmodule}\nclose $fo\nread_verilog cnt.v\nsynth_design -top cnt -part xc7z010clg400-1 -mode out_of_context\nputs SYNTH_SMOKE_OK\nexit\n' \
            > "${tcl}"
        out="$(VIVADO_IMAGE="${IMAGE}" "${EXEC_BIN}" --label "${SEL_LABEL_VAL}" \
            "vivado -mode batch -notrace -source ${tcl_ctr}" 2>&1)"; rc=$?
        if [ "${rc}" -eq 0 ] && printf '%s' "${out}" | grep -q SYNTH_SMOKE_OK; then
            pass "WebPACK synth smoke (xc7z010 out-of-context)"
        elif printf '%s' "${out}" | grep -qi 'valid license was not found'; then
            # no license reachable: docker/configs/.petalinux-sys.env is a
            # placeholder in git; set XILINXD_LICENSE_FILE there to run this
            skip "WebPACK synth smoke" "no license server configured here"
        else
            fail "WebPACK synth smoke" "rc=${rc} $(printf '%s' "${out}" | tail -1)"
        fi
        rm -f "${tcl}"
    else
        skip "synth smoke" "set SELFTEST_SYNTH=1 to run"
    fi
}

## ---------------------------------------------------------------- dispatch
echo "selftest level: ${LEVEL}  (repo: ${REPO})"
cleanup   # sweep leftovers of previous aborted runs

case "${LEVEL}" in
    static) level_static ;;
    mock)   level_mock ;;
    image)  level_image ;;
    all)    level_static; echo; level_mock ;;
esac

cleanup   # remove only selftest-labeled containers, never images

echo
echo "selftest ${LEVEL}: ${PASS} pass, ${FAIL} fail, ${WARN} warn, ${SKIP} skip"
if [ "${FAIL}" -gt 0 ]; then
    echo "failed:${FAILED_NAMES}" >&2
fi
exit "${FAIL}"
