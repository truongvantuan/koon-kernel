#!/usr/bin/env bash
# Fast incremental Linux 7.4 development builds in a persistent kernel tree.
#
# Snapshot a completed rpmbuild tree once, then on later patch/config updates
# edit that tree in place and run incremental `make` (Kbuild rebuilds only
# changed objects). The same ccache directory as scripts/build-rpm.sh is used,
# so objects compiled here are reused by the official RPM rebuild too.
#
# Usage:
#   kernel-dev-7.4.sh init <built-tree> <bore-patch>
#       Copy a completed linux-7.4 tree (btrfs reflink when supported) and
#       record the applied BORE patch.
#   kernel-dev-7.4.sh update-bore <new-bore.patch> [--build]
#       Reverse the recorded BORE patch, apply the new one, and record it.
#       Does not compile unless --build is given.
#   kernel-dev-7.4.sh build
#       Incremental `make -j$JOBS ARCH=x86_64 KCFLAGS= WITH_GCOV=0 bzImage modules`.
#   kernel-dev-7.4.sh status
#       Show tree, recorded BORE patch, kernel release and ccache stats.
#
# Environment:
#   KOON_DEV_DIR   persistent dev directory (default: ~/kernel-dev/7.4)
#   JOBS           parallel make jobs (default: nproc)
#   KOON_CCACHE    0 to disable ccache (default: auto)
set -euo pipefail

DEV_DIR="${KOON_DEV_DIR:-$HOME/kernel-dev/7.4}"
TREE="$DEV_DIR/linux"
BORE_PATCH_SAVED="$DEV_DIR/bore.patch"
JOBS="${JOBS:-$(nproc)}"

log() { printf '==> %s\n' "$*" >&2; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

[[ "$JOBS" =~ ^[1-9][0-9]*$ ]] || die "JOBS must be a positive integer, got '$JOBS'"

cmd="${1:-}"
shift || true

if [[ "$cmd" == init ]]; then
    built_tree="${1:-}"
    bore_patch="${2:-}"
    [[ -n "$built_tree" && -d "$built_tree" ]] \
        || die "usage: $0 init <built-tree> <bore-patch>"
    [[ -n "$bore_patch" && -s "$bore_patch" ]] \
        || die "usage: $0 init <built-tree> <bore-patch>"
    [[ -f "$built_tree/Makefile" && -f "$built_tree/.config" ]] \
        || die "$built_tree does not look like a configured kernel tree"
    [[ ! -e "$TREE" ]] \
        || die "$TREE already exists; remove it or use update-bore/build"
    mkdir -p "$DEV_DIR"
    log "Snapshotting $built_tree -> $TREE"
    cp -a --reflink=auto "$built_tree" "$TREE"
    cp -f "$bore_patch" "$BORE_PATCH_SAVED"
    log "Initialized dev tree (BORE patch: $(basename "$bore_patch"))"
    exit 0
fi

[[ -d "$TREE" ]] \
    || die "no dev tree at $TREE (run: $0 init <built-tree> <bore-patch>)"

export PATH="/usr/bin:/usr/sbin:/bin:/sbin:$PATH"
if [[ "${KOON_CCACHE:-auto}" != 0 ]]; then
    ccache_wrapper_dir=""
    for dir in /usr/lib64/ccache /usr/lib/ccache; do
        if [[ -x "$dir/gcc" ]]; then
            ccache_wrapper_dir="$dir"
            break
        fi
    done
    if command -v ccache >/dev/null && [[ -n "$ccache_wrapper_dir" ]]; then
        export CCACHE_DIR="${KOON_CCACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/koon-kernel/ccache}"
        export CCACHE_MAXSIZE="${KOON_CCACHE_MAXSIZE:-30G}"
        export CCACHE_COMPRESS="${CCACHE_COMPRESS:-1}"
        export CCACHE_NOHASHDIR="${CCACHE_NOHASHDIR:-1}"
        export CCACHE_SLOPPINESS="${CCACHE_SLOPPINESS:-include_file_mtime,include_file_ctime}"
        mkdir -p "$CCACHE_DIR"
        PATH="$ccache_wrapper_dir:$PATH"
        export PATH
    fi
fi

tree_git_apply() {
    (cd "$TREE" && GIT_CEILING_DIRECTORIES="$DEV_DIR" git --work-tree=. apply "$@")
}

case "$cmd" in
update-bore)
    new_patch="${1:-}"
    do_build="${2:-}"
    [[ -n "$new_patch" && -s "$new_patch" ]] \
        || die "usage: $0 update-bore <new-bore.patch> [--build]"
    [[ -z "$do_build" || "$do_build" == --build ]] \
        || die "unknown option for update-bore: $do_build"
    if [[ -f "$BORE_PATCH_SAVED" ]]; then
        log "Reversing old BORE patch ($(basename "$BORE_PATCH_SAVED"))"
        tree_git_apply -R --check "$BORE_PATCH_SAVED" \
            || die "old BORE patch does not reverse cleanly in $TREE"
        tree_git_apply -R "$BORE_PATCH_SAVED"
    fi
    log "Applying new BORE patch: $(basename "$new_patch")"
    if ! tree_git_apply --check "$new_patch"; then
        if [[ -f "$BORE_PATCH_SAVED" ]]; then
            log "New patch failed; restoring old BORE patch"
            tree_git_apply "$BORE_PATCH_SAVED" || true
        fi
        die "new BORE patch does not apply cleanly to $TREE"
    fi
    tree_git_apply "$new_patch"
    cp -f "$new_patch" "$BORE_PATCH_SAVED"
    log "Updated BORE patch in dev tree"
    [[ "$do_build" == --build ]] || exit 0
    cmd=build
    ;;
build)
    ;;
status)
    log "Dev tree: $TREE"
    log "Recorded BORE patch: $(basename "$BORE_PATCH_SAVED" 2>/dev/null || echo none)"
    grep -E '^(VERSION|PATCHLEVEL|SUBLEVEL|EXTRAVERSION) =' "$TREE/Makefile" || true
    grep -E '^CONFIG_BUILD_SALT=' "$TREE/.config" || true
    command -v ccache >/dev/null && ccache -s || true
    exit 0
    ;;
*)
    die "usage: $0 {init <built-tree> <bore-patch>|update-bore <patch> [--build]|build|status}"
    ;;
esac

log "Incremental build in $TREE (JOBS=$JOBS)"
(cd "$TREE" && make -j"$JOBS" ARCH=x86_64 KCFLAGS= WITH_GCOV=0 bzImage modules)
if command -v ccache >/dev/null && [[ "${KOON_CCACHE:-auto}" != 0 ]]; then
    ccache -s >&2 || true
fi
