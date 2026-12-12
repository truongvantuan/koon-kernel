#!/usr/bin/env bash
# Build the koon-kernel SRPM from Fedora's kernel dist-git.
#
# Environment:
#   FEDORA_BRANCH  preferred dist-git branch (default: f45; falls back to rawhide)
#   WORK_DIR       scratch directory, wiped on each run (default: <repo>/build)
#   OUTPUT_DIR     where the .src.rpm is placed (default: <repo>/output)
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FEDORA_BRANCH="${FEDORA_BRANCH:-f45}"
WORK_DIR="${WORK_DIR:-$REPO_ROOT/build}"
OUTPUT_DIR="${OUTPUT_DIR:-$REPO_ROOT/output}"

DISTGIT_URL="https://src.fedoraproject.org/rpms/kernel.git"
CACHYOS_URL="https://github.com/CachyOS/kernel-patches.git"
BORE_URL="https://github.com/firelzrd/bore-scheduler.git"

OVERRIDES="$REPO_ROOT/configs/koon-overrides.config"
BORE_PATCH="koon-bore.patch"
KERNEL_DIR="$WORK_DIR/kernel"

log() { printf '==> %s\n' "$*" >&2; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

for tool in git curl fedpkg spectool rpmbuild tar xz; do
    command -v "$tool" >/dev/null || die "missing required tool: $tool"
done
[[ -s "$OVERRIDES" ]] || die "missing $OVERRIDES"

rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR" "$OUTPUT_DIR"
rm -f "$OUTPUT_DIR"/*.src.rpm

# --- Fedora dist-git ---------------------------------------------------------

# Separate "branch is absent" from "server unreachable", so a network error
# never silently switches the build to rawhide.
heads="$(git ls-remote --heads "$DISTGIT_URL")" || die "cannot reach $DISTGIT_URL"
branch="$FEDORA_BRANCH"
if ! grep -q "refs/heads/${branch}\$" <<<"$heads"; then
    log "dist-git branch $branch not found, falling back to rawhide"
    branch=rawhide
fi
log "Cloning Fedora kernel dist-git ($branch)"
git clone --quiet --depth 1 --branch "$branch" "$DISTGIT_URL" "$KERNEL_DIR"
cd "$KERNEL_DIR"

spec_define() { awk -v n="$1" '$1 == "%define" && $2 == n { print $3; exit }' kernel.spec; }

specversion="$(spec_define specversion)"
tarfile_release="$(spec_define tarfile_release)"
[[ "$specversion" =~ ^([0-9]+\.[0-9]+)(\.|$) ]] \
    || die "cannot parse specversion from kernel.spec: '$specversion'"
kver="${BASH_REMATCH[1]}"
[[ -n "$tarfile_release" ]] || die "cannot parse tarfile_release from kernel.spec"
log "Kernel $specversion (series $kver)"

# --- Sources -----------------------------------------------------------------

log "Downloading sources"
# spectool covers URL sources; Fedora's kernel tarballs are plain file names
# that live in the lookaside cache, which is what 'fedpkg sources' fetches.
spectool -g -R --define "_sourcedir $KERNEL_DIR" kernel.spec
fedpkg sources
tarball="linux-${tarfile_release}.tar.xz"
[[ -s "$tarball" ]] || die "$tarball was not downloaded"

# --- BORE patch --------------------------------------------------------------

log "Fetching BORE patches for $kver"
git clone --quiet --depth 1 "$CACHYOS_URL" "$WORK_DIR/cachyos"
git clone --quiet --depth 1 "$BORE_URL" "$WORK_DIR/bore"

# CachyOS first. Its patch is based on CachyOS's own tree and does not always
# apply to Fedora's, so fall back to the BORE author's vanilla-based patches.
shopt -s nullglob
candidates=(
    "$WORK_DIR/cachyos/$kver/sched/0001-bore.patch"
    "$WORK_DIR/cachyos/$kver/sched/0001-bore-cachy.patch"
)
upstream=("$WORK_DIR/bore/patches/stable/"*"-linux$kver"[.-]*bore*.patch)
shopt -u nullglob
if ((${#upstream[@]})); then
    mapfile -t -O "${#candidates[@]}" candidates < <(printf '%s\n' "${upstream[@]}" | sort -Vr)
fi

# Test against the tree %prep will have: upstream tarball + Fedora's patch.
log "Unpacking $tarball to test the patches"
tree="$WORK_DIR/tree"
mkdir "$tree"
tar -xf "$tarball" -C "$tree" --strip-components=1
# 'git apply' skips files silently if it finds an enclosing repository.
tree_apply() { (cd "$tree" && GIT_CEILING_DIRECTORIES="$WORK_DIR" git apply "$@"); }
redhat_patch="$KERNEL_DIR/patch-${kver}-redhat.patch"
[[ -s "$redhat_patch" ]] || die "missing $redhat_patch"
tree_apply "$redhat_patch"

selected=""
for patch in "${candidates[@]}"; do
    [[ -s "$patch" ]] || continue
    if tree_apply --check "$patch"; then
        selected="$patch"
        break
    fi
    log "Does not apply to Fedora $specversion: ${patch#"$WORK_DIR"/}"
done
rm -rf "$tree"
[[ -n "$selected" ]] || die "no BORE patch applies to Fedora kernel $specversion"
log "Using BORE patch: ${selected#"$WORK_DIR"/}"
cp "$selected" "$BORE_PATCH"

# --- Config and spec ---------------------------------------------------------

log "Applying Kōon config and spec changes"
{ echo; cat "$OVERRIDES"; } >> kernel-local

sed -i -E 's/^#[[:space:]]*%?define buildid .*/%define buildid .koon/' kernel.spec

# The spec applies patches by name in %prep, so declaring the patch is not
# enough: it also needs an ApplyOptionalPatch call, after Fedora's own patch.
sed -i \
    -e "/^# END OF PATCH DEFINITIONS/i Patch1000: $BORE_PATCH\n" \
    -e "/^ApplyOptionalPatch linux-kernel-test\.patch/i ApplyOptionalPatch $BORE_PATCH\n" \
    kernel.spec

# %prep validates the configs of every architecture, even those not being built,
# and s390x/ppc64le have no HZ_1000. Keep only x86_64, the one we target.
DROP_CONFIGS="find . -name '%{name}-*.config' ! -name '*-x86_64*' -delete"
sed -i "/^FLAVOR=.* \.\/generate_all_configs\.sh\$/a $DROP_CONFIGS" kernel.spec

# Fail here, not hours into a Copr build, if the spec layout ever changes.
expect_once() {
    [[ "$(grep -cxF -- "$1" kernel.spec)" == 1 ]] || die "kernel.spec: expected exactly one '$1'"
}
expect_once "%define buildid .koon"
expect_once "Patch1000: $BORE_PATCH"
expect_once "ApplyOptionalPatch $BORE_PATCH"
expect_once "$DROP_CONFIGS"

# --- SRPM --------------------------------------------------------------------

log "Building SRPM"
fedpkg srpm
srpms=(*.src.rpm)
[[ ${#srpms[@]} -eq 1 && -s "${srpms[0]}" ]] || die "expected exactly one SRPM, got: ${srpms[*]}"
mv "${srpms[0]}" "$OUTPUT_DIR/"
log "Done"
echo "$OUTPUT_DIR/${srpms[0]}"
