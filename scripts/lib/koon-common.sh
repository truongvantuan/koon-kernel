#!/usr/bin/env bash
# Shared helpers for Kōon kernel build scripts.
# Source this file; it must not enable `set -e` or change IFS.

log() { printf '==> %s\n' "$*" >&2; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

# Configure ccache in the current shell.
# Usage: setup_ccache [auto|0|1]
# Returns 0 when ccache is enabled, 1 when unavailable/disabled.
# KOON_CCACHE=1 is strict and aborts when ccache or a gcc wrapper is missing.
setup_ccache() {
    local mode="${1:-auto}" wrapper_dir=""
    case "$mode" in
        auto | 0 | 1) ;;
        *) die "KOON_CCACHE must be auto, 0 or 1, got '$mode'" ;;
    esac

    for wrapper_dir in /usr/lib64/ccache /usr/lib/ccache; do
        if [[ -x "$wrapper_dir/gcc" ]]; then
            break
        fi
        wrapper_dir=""
    done

    if [[ "$mode" == 1 ]] \
        && { ! command -v ccache >/dev/null || [[ -z "$wrapper_dir" ]]; }; then
        die "KOON_CCACHE=1 but ccache is not installed (sudo dnf install ccache)"
    fi

    if [[ "$mode" != 0 ]] && command -v ccache >/dev/null && [[ -n "$wrapper_dir" ]]; then
        export CCACHE_DIR="${KOON_CCACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/koon-kernel/ccache}"
        export CCACHE_MAXSIZE="${KOON_CCACHE_MAXSIZE:-30G}"
        export CCACHE_COMPRESS="${KOON_CCACHE_COMPRESS:-1}"
        export CCACHE_NOHASHDIR="${KOON_CCACHE_NOHASHDIR:-1}"
        export CCACHE_SLOPPINESS="${CCACHE_SLOPPINESS:-include_file_mtime,include_file_ctime}"
        mkdir -p "$CCACHE_DIR"
        PATH="$wrapper_dir:$PATH"
        export PATH
        return 0
    fi

    return 1
}
