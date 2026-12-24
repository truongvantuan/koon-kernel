#!/usr/bin/env bash
# Build the experimental Linux 7.4 test kernel for the HP EliteDesk 405 G6.
#
# This is intentionally separate from the stable 7.3 build:
#   config:  configs/koon-overrides-7.4.config
#   branch:  Fedora rawhide pinned to 31d20d1 (Linux 7.4.0-59 final; rawhide moved to 7.5-rc0)
#   buildid: .koon.hp.74f
#   work:    <repo>/build-7.4
#   output:  <repo>/output-7.4
#   rpmbuild: ~/rpmbuild-7.4
#
# Environment:
#   FEDORA_BRANCH   dist-git branch (default: rawhide)
#   KOON_FEDORA_COMMIT dist-git commit to build (default: 31d20d1... 7.4.0-59;
#                    set empty to track the branch tip, currently 7.5-rc0)
#   KOON_BUILDID    release buildid (default: .koon.hp.74f)
#   WORK_DIR        scratch directory (default: <repo>/build-7.4)
#   OUTPUT_DIR      SRPM output directory (default: <repo>/output-7.4)
#   RPMBUILD_TOP    rpmbuild top directory (default: ~/rpmbuild-7.4)
#   JOBS            parallel make jobs (default: nproc)
#   KOON_CPU        explicit CPU target (default: znver2 Renoir/Zen2; set empty for generic)
#   KOON_O3         1 to enable the Linux-tkg O3 optimization (default: 0; incompatible with znver2 + sched_ext BTF)
#   KOON_BORE_VERSION exact BORE version (default: 7.1.0r2 testing; set 7.0.6 for stable, empty for newest stable)
#   SRPM_ONLY=1     stop after building the SRPM
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

export FEDORA_BRANCH="${FEDORA_BRANCH:-rawhide}"
# rawhide now carries 7.5.0-rc0; pin the last 7.4.0 final build so the 7.4
# kernel (and BORE 7.4 patch series) stays reproducible.
export KOON_FEDORA_COMMIT="${KOON_FEDORA_COMMIT-31d20d1a1e0ddceee8aafa6519821a9fc486b746}"
export KOON_BUILDID="${KOON_BUILDID:-.koon.hp.74f}"
export KOON_OVERRIDES="${KOON_OVERRIDES:-$REPO_ROOT/configs/koon-overrides-7.4.config}"
# This experimental kernel is built for the HP Renoir machine. The stable
# build-srpm.sh default remains generic x86-64 / O2.
export KOON_CPU="${KOON_CPU-znver2}"
export KOON_O3="${KOON_O3:-0}"
# Track BORE 7.1.0r2 (testing) for the 7.4 test kernel; set 7.0.6 for the
# latest stable patch, or empty for newest upstream stable.
export KOON_BORE_VERSION="${KOON_BORE_VERSION-7.1.0r2}"
export WORK_DIR="${WORK_DIR:-$REPO_ROOT/build-7.4}"
export OUTPUT_DIR="${OUTPUT_DIR:-$REPO_ROOT/output-7.4}"
RPMBUILD_TOP="${RPMBUILD_TOP:-$HOME/rpmbuild-7.4}"
JOBS="${JOBS:-$(nproc)}"

log() { printf '==> %s\n' "$*" >&2; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

[[ -s "$KOON_OVERRIDES" ]] || die "missing 7.4 config: $KOON_OVERRIDES"
[[ "$JOBS" =~ ^[1-9][0-9]*$ ]] || die "JOBS must be a positive integer, got '$JOBS'"

log "Building experimental 7.4 SRPM"
srpm="$("$REPO_ROOT/scripts/build-srpm.sh")"
[[ -s "$srpm" ]] || die "SRPM was not produced: $srpm"
log "SRPM: $srpm"
if [[ "${SRPM_ONLY:-0}" == 1 ]]; then
    log "SRPM_ONLY=1: stopping before binary build"
    printf '%s\n' "$srpm"
    exit 0
fi

log "Building experimental 7.4 binary RPMs in $RPMBUILD_TOP"
SRPM="$srpm" RPMBUILD_TOP="$RPMBUILD_TOP" JOBS="$JOBS" \
    "$REPO_ROOT/scripts/build-rpm.sh"
