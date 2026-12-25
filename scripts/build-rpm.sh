#!/usr/bin/env bash
# Build local x86_64 kernel RPMs from the generated SRPM.
#
# Note: keep Fedora's debuginfo default enabled. Its spec strips all
# CONFIG_DEBUG_INFO* when --without debuginfo is passed, which disables
# CONFIG_DEBUG_INFO_BTF and therefore CONFIG_SCHED_CLASS_EXT (sched_ext).
#
# Environment:
#   SRPM          existing SRPM to rebuild (default: run scripts/build-srpm.sh)
#   RPMBUILD_TOP  rpmbuild top directory (default: ~/rpmbuild)
#   JOBS          parallel make jobs (default: nproc)
#   KOON_CCACHE   1 to require/enable ccache, 0 to disable, auto (default)
#                 to enable when ccache and its gcc wrapper are installed
#   KOON_CCACHE_DIR       ccache directory (default: ~/.cache/koon-kernel/ccache)
#   KOON_CCACHE_MAXSIZE   ccache size limit when set via env (default: 30G)
#
# Binary build dependencies and the compiler cache can be installed once with:
#   sudo dnf builddep output/kernel-*.src.rpm
#   sudo dnf install ccache
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RPMBUILD_TOP="${RPMBUILD_TOP:-$HOME/rpmbuild}"
JOBS="${JOBS:-$(nproc)}"
CCACHE_MODE="${KOON_CCACHE:-auto}"

log() { printf '==> %s\n' "$*" >&2; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

[[ "$JOBS" =~ ^[1-9][0-9]*$ ]] || die "JOBS must be a positive integer, got '$JOBS'"
case "$CCACHE_MODE" in
    auto | 0 | 1) ;;
    *) die "KOON_CCACHE must be auto, 0 or 1, got '$CCACHE_MODE'" ;;
esac

# Fedora's helper scripts use '#!/usr/bin/env python3'. Keep the user's
# Homebrew/user Python first in PATH out of this build: /usr/bin/python3 has
# the Fedora PyYAML module required by filtermods.py.
export PATH="/usr/bin:/usr/sbin:/bin:/sbin:$PATH"
for tool in rpmbuild rpm rpm2cpio cpio zstd; do
    command -v "$tool" >/dev/null || die "missing required tool: $tool"
done

# ccache in masquerade mode: prepend Fedora's wrapper directory so the kernel
# Makefile's hardcoded 'gcc' resolves through ccache without editing the spec.
ccache_enabled=0
ccache_wrapper_dir=""
for dir in /usr/lib64/ccache /usr/lib/ccache; do
    if [[ -x "$dir/gcc" ]]; then
        ccache_wrapper_dir="$dir"
        break
    fi
done
if [[ "$CCACHE_MODE" == 1 ]] \
    && { ! command -v ccache >/dev/null || [[ -z "$ccache_wrapper_dir" ]]; }; then
    die "KOON_CCACHE=1 but ccache is not installed (sudo dnf install ccache)"
fi
if [[ "$CCACHE_MODE" != 0 ]] && command -v ccache >/dev/null \
    && [[ -n "$ccache_wrapper_dir" ]]; then
    export CCACHE_DIR="${KOON_CCACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/koon-kernel/ccache}"
    export CCACHE_MAXSIZE="${KOON_CCACHE_MAXSIZE:-30G}"
    export CCACHE_COMPRESS="${CCACHE_COMPRESS:-1}"
    # Build-id/source path changes on every update; ignore CWD/debug comp_dir
    # so unchanged objects still hit the cache across rebuilds.
    export CCACHE_NOHASHDIR="${CCACHE_NOHASHDIR:-1}"
    export CCACHE_SLOPPINESS="${CCACHE_SLOPPINESS:-include_file_mtime,include_file_ctime}"
    mkdir -p "$CCACHE_DIR"
    PATH="$ccache_wrapper_dir:$PATH"
    export PATH
    ccache_enabled=1
    log "ccache enabled: $CCACHE_DIR (max $CCACHE_MAXSIZE)"
    ccache -s >&2 || true
else
    log "ccache not enabled; building without compiler cache"
fi

srpm="${SRPM:-}"
if [[ -z "$srpm" ]]; then
    log "Generating SRPM"
    srpm="$("$REPO_ROOT/scripts/build-srpm.sh")"
else
    [[ -s "$srpm" ]] || die "missing SRPM: $srpm"
fi
[[ -s "$srpm" ]] || die "SRPM was not produced: $srpm"
log "Building local kernel RPMs from $(basename "$srpm")"

# Keep debuginfo enabled so Fedora keeps CONFIG_DEBUG_INFO_BTF, which
# CONFIG_SCHED_CLASS_EXT depends on. --with baseonly skips non-stock/debug
# kernel variants, perf, tools and selftests.
# Preserve the dist tag from the SRPM (e.g. .fc46 on rawhide) instead of using
# the host Fedora release tag.
srpm_release="$(rpm -qp --qf '%{RELEASE}' "$srpm")"
rpmbuild_args=(--rebuild --with baseonly)
if [[ "$srpm_release" =~ (\.fc[0-9]+)$ ]]; then
    dist_tag="${BASH_REMATCH[1]}"
    rpmbuild_args+=(--define "dist $dist_tag")
    log "Using dist tag $dist_tag from SRPM"
fi
rpmbuild "${rpmbuild_args[@]}" \
    --define "_topdir $RPMBUILD_TOP" \
    --define "_smp_mflags -j$JOBS" \
    "$srpm"

if [[ "$ccache_enabled" == 1 ]]; then
    log "ccache statistics after build:"
    ccache -s >&2 || true
fi

sver="$(rpm -qp --qf '%{VERSION}-%{RELEASE}' "$srpm")"
mapfile -t rpms < <(find "$RPMBUILD_TOP/RPMS/x86_64" -maxdepth 1 -type f \
    -name "*${sver}.x86_64.rpm" -print | sort)
((${#rpms[@]})) || die "no RPMs found for $sver under $RPMBUILD_TOP/RPMS/x86_64"

# Verify the merged config actually made it into kernel-core. This catches
# accidentally passing --without debuginfo (which drops BTF and sched_ext).
core_rpm="$(find "$RPMBUILD_TOP/RPMS/x86_64" -maxdepth 1 -type f \
    -name "kernel-core-${sver}.x86_64.rpm" -print -quit)"
[[ -f "$core_rpm" ]] || die "kernel-core RPM for $sver was not produced"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
rpm2cpio "$core_rpm" | (cd "$tmp" && cpio -idm --quiet '*modules/*/config')
cfg="$(find "$tmp" -path '*/modules/*/config' -type f -print -quit)"
[[ -f "$cfg" ]] || die "kernel config not found in $core_rpm"
while read -r expected; do
    grep -qxF -- "$expected" "$cfg" || die "built kernel config is missing: $expected"
done <<'EOF'
CONFIG_PREEMPT=y
CONFIG_HZ=1000
CONFIG_SCHED_BORE=y
CONFIG_DEBUG_INFO_BTF=y
CONFIG_SCHED_CLASS_EXT=y
CONFIG_NTSYNC=y
CONFIG_MODULE_COMPRESS_ZSTD=y
# CONFIG_MODULE_COMPRESS_XZ is not set
CONFIG_CMDLINE_BOOL=y
CONFIG_CMDLINE="threadirqs"
# CONFIG_CMDLINE_OVERRIDE is not set
CONFIG_X86_AMD_PSTATE=y
CONFIG_X86_AMD_PSTATE_DEFAULT_MODE=3
CONFIG_HP_WMI=m
CONFIG_HP_BIOSCFG=m
CONFIG_SENSORS_K10TEMP=m
CONFIG_DRM_AMDGPU=m
CONFIG_DRM_AMDGPU_USERPTR=y
CONFIG_SND_HDA_INTEL=m
CONFIG_SND_HDA_CODEC_REALTEK=m
CONFIG_SND_HDA_CODEC_ALC662=m
CONFIG_IWLWIFI=m
CONFIG_IWLMVM=m
CONFIG_BT_HCIBTUSB=m
# CONFIG_BT_HCIBTUSB_POLL_SYNC is not set
CONFIG_R8169=m
CONFIG_BLK_DEV_NVME=m
CONFIG_MODULE_SIG_SHA512=y
EOF
if [[ "${KOON_O3:-0}" == 1 ]]; then
    for expected in \
        'CONFIG_CC_OPTIMIZE_FOR_PERFORMANCE_O3=y' \
        '# CONFIG_CC_OPTIMIZE_FOR_PERFORMANCE is not set'; do
        grep -qxF -- "$expected" "$cfg" || die "built kernel config is missing: $expected"
    done
fi
log "Kernel config assertions passed (BTF, sched_ext, threadirqs, HP drivers, zstd modules)"

log "Built RPMs:"
printf '%s\n' "${rpms[@]}"
