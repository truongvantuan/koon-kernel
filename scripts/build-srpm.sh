#!/usr/bin/env bash
# Embedded kernel.spec snippets intentionally contain literal shell/RPM syntax.
# shellcheck disable=SC1003,SC2016
# Build the koon-kernel SRPM from Fedora's kernel dist-git.
#
# Local profile: HP EliteDesk 405 G6 (AMD Renoir), generic x86-64 by default,
# with BORE, threadirqs and the ryzen_smu out-of-tree module.
#
# Environment:
#   FEDORA_BRANCH   preferred dist-git branch (default: f45; falls back to rawhide)
#   KOON_FEDORA_COMMIT exact dist-git commit to check out from the branch
#                    (e.g. a pinned rawhide 7.4 commit after rawhide moves on)
#   WORK_DIR        scratch directory, wiped on each run (default: <repo>/build)
#   OUTPUT_DIR      where the .src.rpm is placed (default: <repo>/output)
#   KOON_BUILDID    package release buildid (default: .koon.hp)
#   KOON_NATIVE_CPU 1 to build for this exact CPU with -march=native (default: 0)
#   KOON_CPU        explicit x86-64 target, e.g. znver2 (default: generic x86-64)
#   KOON_O3         1 to apply the Linux-tkg O3 optimization patch (default: 0)
#   KOON_BORE_VERSION pin an exact BORE patch version, e.g. 7.0.6 or 7.1.0r2
#                    (searches upstream stable/testing); unset uses newest stable patch
#   KOON_OVERRIDES  kernel config override file (default: configs/koon-overrides.config)
#   KOON_OOT_MODULES out-of-tree module list (default: configs/oot-modules.conf)
#   SOURCE_CACHE_DIR Fedora source tarball cache (default: ~/.cache/koon-kernel/sources)
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FEDORA_BRANCH="${FEDORA_BRANCH:-f45}"
WORK_DIR="${WORK_DIR:-$REPO_ROOT/build}"
OUTPUT_DIR="${OUTPUT_DIR:-$REPO_ROOT/output}"
SOURCE_CACHE_DIR="${SOURCE_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/koon-kernel/sources}"
BUILDID="${KOON_BUILDID:-.koon.hp}"
NATIVE_CPU="${KOON_NATIVE_CPU:-0}"
CPU_TARGET="${KOON_CPU:-}"
O3="${KOON_O3:-0}"
BORE_VERSION="${KOON_BORE_VERSION:-}"
FEDORA_COMMIT="${KOON_FEDORA_COMMIT:-}"

DISTGIT_URL="https://src.fedoraproject.org/rpms/kernel.git"
CACHYOS_URL="https://github.com/CachyOS/kernel-patches.git"
BORE_URL="https://github.com/firelzrd/bore-scheduler.git"

OVERRIDES="${KOON_OVERRIDES:-$REPO_ROOT/configs/koon-overrides.config}"
OOT_MODULES="${KOON_OOT_MODULES:-$REPO_ROOT/configs/oot-modules.conf}"
BORE_PATCH="koon-bore.patch"
KMODS_TARBALL="koon-kmods.tar.xz"
KMODS_SCRIPT="koon-kmods.sh"
KERNEL_DIR="$WORK_DIR/kernel"

log() { printf '==> %s\n' "$*" >&2; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

[[ "$BUILDID" =~ ^\.[A-Za-z0-9._-]+$ ]] \
    || die "invalid KOON_BUILDID '$BUILDID' (expected a dot followed by letters, digits, '.', '_' or '-')"
case "$NATIVE_CPU" in
    0 | 1) ;;
    *) die "KOON_NATIVE_CPU must be 0 or 1, got '$NATIVE_CPU'" ;;
esac
case "$O3" in
    0 | 1) ;;
    *) die "KOON_O3 must be 0 or 1, got '$O3'" ;;
esac
if [[ -n "$BORE_VERSION" && ! "$BORE_VERSION" =~ ^[0-9]+(\.[0-9]+)+[A-Za-z0-9]*$ ]]; then
    die "invalid KOON_BORE_VERSION '$BORE_VERSION'"
fi
if [[ -n "$FEDORA_COMMIT" ]]; then
    FEDORA_COMMIT="${FEDORA_COMMIT,,}"
    [[ "$FEDORA_COMMIT" =~ ^[0-9a-f]{7,40}$ ]] \
        || die "invalid KOON_FEDORA_COMMIT '$FEDORA_COMMIT' (expected 7-40 hex chars)"
fi
if [[ -n "$CPU_TARGET" && "$NATIVE_CPU" == 1 ]]; then
    die "KOON_CPU and KOON_NATIVE_CPU=1 are mutually exclusive"
fi
if [[ -n "$CPU_TARGET" && ! "$CPU_TARGET" =~ ^[A-Za-z0-9_+-]+$ ]]; then
    die "invalid KOON_CPU '$CPU_TARGET'"
fi
if [[ "$O3" == 1 && "$CPU_TARGET" == znver2 ]]; then
    die "KOON_O3=1 with KOON_CPU=znver2 drops scx_bpf_error_bstr from BTF with GCC 16 and breaks sched_ext; use KOON_O3=0 or a generic KOON_CPU= target"
fi
CPU_MTUNE="$CPU_TARGET"
[[ "$CPU_MTUNE" == x86-64* ]] && CPU_MTUNE=generic

for tool in git curl fedpkg spectool rpmbuild tar xz zstd; do
    command -v "$tool" >/dev/null || die "missing required tool: $tool"
done
for file in "$OVERRIDES" "$OOT_MODULES" "$REPO_ROOT/rpm/$KMODS_SCRIPT"; do
    [[ -s "$file" ]] || die "missing $file"
done
[[ -d "$REPO_ROOT/files" ]] || die "missing $REPO_ROOT/files"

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
if [[ -n "$FEDORA_COMMIT" ]]; then
    log "Cloning Fedora kernel dist-git ($branch, commit ${FEDORA_COMMIT:0:12})"
    git clone --quiet --no-checkout --depth 32 --branch "$branch" "$DISTGIT_URL" "$KERNEL_DIR"
    if ! git -C "$KERNEL_DIR" rev-parse --verify --quiet "${FEDORA_COMMIT}^{commit}" >/dev/null; then
        git -C "$KERNEL_DIR" fetch --quiet --deepen 256 origin "$branch"
    fi
    git -C "$KERNEL_DIR" rev-parse --verify --quiet "${FEDORA_COMMIT}^{commit}" >/dev/null \
        || die "commit $FEDORA_COMMIT not found on Fedora branch $branch"
    # Keep HEAD on the branch ref: rpkg/fedpkg rejects a detached HEAD.
    git -C "$KERNEL_DIR" checkout --quiet -B "$branch" "$FEDORA_COMMIT"
else
    log "Cloning Fedora kernel dist-git ($branch)"
    git clone --quiet --depth 1 --branch "$branch" "$DISTGIT_URL" "$KERNEL_DIR"
fi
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

# Fedora's dist-git lists lookaside tarballs in 'sources' as
#   SHA512 (filename) = hash
# Reuse a persistent cache when the cached file still matches that hash.
log "Fetching sources (cache: $SOURCE_CACHE_DIR)"
mkdir -p "$SOURCE_CACHE_DIR"
cached_sources=0
missing_sources=0
source_entries=0
if [[ -s sources ]]; then
    while read -r line; do
        [[ "$line" =~ ^SHA512\ \(([^\)]+)\)\ =\ ([0-9A-Fa-f]+)$ ]] || continue
        source_entries=$((source_entries + 1))
        file="${BASH_REMATCH[1]}"
        expected="${BASH_REMATCH[2],,}"
        cache_file="$SOURCE_CACHE_DIR/$file"
        if [[ -s "$cache_file" ]] \
            && printf '%s  %s\n' "$expected" "$cache_file" | sha512sum -c --status -; then
            cp -f --reflink=auto "$cache_file" "$KERNEL_DIR/$file"
            log "Reusing cached source: $file"
            cached_sources=$((cached_sources + 1))
        else
            [[ -e "$cache_file" ]] && rm -f "$cache_file"
            missing_sources=$((missing_sources + 1))
        fi
    done < sources
fi

# spectool covers URL sources; Fedora's kernel tarballs are plain file names
# that live in the lookaside cache, which is what 'fedpkg sources' fetches.
if ((missing_sources > 0 || source_entries == 0)); then
    spectool -g -R --define "_sourcedir $KERNEL_DIR" kernel.spec >&2
    fedpkg sources >&2
else
    log "All $source_entries lookaside sources reused from cache"
fi

if ((source_entries > 0)); then
    while read -r line; do
        [[ "$line" =~ ^SHA512\ \(([^\)]+)\)\ =\ ([0-9A-Fa-f]+)$ ]] || continue
        file="${BASH_REMATCH[1]}"
        expected="${BASH_REMATCH[2],,}"
        src="$KERNEL_DIR/$file"
        cache_file="$SOURCE_CACHE_DIR/$file"
        [[ -s "$src" ]] || die "source was not downloaded: $file"
        actual="$(sha512sum "$src" | awk '{print $1}')"
        [[ "${actual,,}" == "$expected" ]] || die "SHA-512 mismatch for $file"
        if [[ ! -s "$cache_file" ]]; then
            tmp_cache="$cache_file.tmp.$$"
            cp -f --reflink=auto "$src" "$tmp_cache"
            mv -f "$tmp_cache" "$cache_file"
            log "Cached source: $file"
        fi
    done < sources
fi

tarball="linux-${tarfile_release}.tar.xz"
[[ -s "$tarball" ]] || die "$tarball was not downloaded"

# --- BORE patch --------------------------------------------------------------

log "Fetching BORE patches for $kver"
git clone --quiet --depth 1 "$CACHYOS_URL" "$WORK_DIR/cachyos"
git clone --quiet --depth 1 "$BORE_URL" "$WORK_DIR/bore"

# Prefer the BORE author's upstream-stable patch. It is based on vanilla Linux
# and is the safest match for Fedora's tree. CachyOS's patch is rebased onto
# CachyOS and may also apply, so keep it as a fallback.
# When KOON_BORE_VERSION is set, only an exact upstream patch of that version
# (stable or testing) is accepted; do not silently substitute CachyOS.
shopt -s nullglob
candidates=()
if [[ -n "$BORE_VERSION" ]]; then
    log "Selecting BORE $BORE_VERSION upstream patch (stable/testing)"
    upstream=(
        "$WORK_DIR/bore/patches/stable/"*"-linux$kver"[.-]*"bore-$BORE_VERSION.patch"
        "$WORK_DIR/bore/patches/testing/"*"-linux$kver"[.-]*"bore-$BORE_VERSION.patch"
    )
    if ((${#upstream[@]})); then
        mapfile -t candidates < <(printf '%s\n' "${upstream[@]}" | sort -Vr)
    fi
else
    upstream=("$WORK_DIR/bore/patches/stable/"*"-linux$kver"[.-]*bore*.patch)
    if ((${#upstream[@]})); then
        mapfile -t candidates < <(printf '%s\n' "${upstream[@]}" | sort -Vr)
    fi
    candidates+=(
        "$WORK_DIR/cachyos/$kver/sched/0001-bore.patch"
        "$WORK_DIR/cachyos/$kver/sched/0001-bore-cachy.patch"
    )
fi
shopt -u nullglob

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
if [[ -n "$BORE_VERSION" && -z "$selected" ]]; then
    die "no applying BORE $BORE_VERSION patch for Fedora kernel $specversion"
fi
if [[ -z "$selected" ]]; then
    log "No BORE patch applies to Fedora kernel $specversion yet; skipping build"
    if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
        echo "**Build skipped** — Waiting for an upstream BORE patch compatible with Fedora kernel $specversion." >> "$GITHUB_STEP_SUMMARY"
    fi
    exit 0
fi
log "Using BORE patch: ${selected#"$WORK_DIR"/}"
cp "$selected" "$BORE_PATCH"

# Linux-tkg derived patches for this kernel series. 0010 is optional (O3).
EXTRA_PATCH_DIR="$REPO_ROOT/patches/linux-tkg/$kver"
EXTRA_PATCHES=()
if [[ -d "$EXTRA_PATCH_DIR" ]]; then
    shopt -s nullglob
    for patch in "$EXTRA_PATCH_DIR"/*.patch; do
        name="$(basename "$patch")"
        if [[ "$name" == "0010-optimize-harder-o3.patch" && "$O3" != 1 ]]; then
            continue
        fi
        EXTRA_PATCHES+=("$name")
        cp "$patch" .
    done
    shopt -u nullglob
fi
if [[ "$O3" == 1 ]]; then
    [[ " ${EXTRA_PATCHES[*]} " == *" 0010-optimize-harder-o3.patch "* ]] \
        || die "KOON_O3=1 but $EXTRA_PATCH_DIR/0010-optimize-harder-o3.patch is missing"
fi

# Zen kernel backports selected for this series. Kept separate from Linux-tkg
# so provenance and local 7.4 adaptations stay documented in
# patches/zen-kernel/README.md.
ZEN_PATCH_DIR="$REPO_ROOT/patches/zen-kernel/$kver"
ZEN_PATCHES=()
if [[ -d "$ZEN_PATCH_DIR" ]]; then
    shopt -s nullglob
    for patch in "$ZEN_PATCH_DIR"/*.patch; do
        name="$(basename "$patch")"
        ZEN_PATCHES+=("$name")
        EXTRA_PATCHES+=("$name")
        cp "$patch" .
    done
    shopt -u nullglob
fi

if ((${#ZEN_PATCHES[@]})); then
    log "Zen kernel patches ($kver): ${ZEN_PATCHES[*]}"
fi

# Local NVMe fixes selected for this series, documented in
# patches/nvme/README.md.
NVME_PATCH_DIR="$REPO_ROOT/patches/nvme/$kver"
NVME_PATCHES=()
if [[ -d "$NVME_PATCH_DIR" ]]; then
    shopt -s nullglob
    for patch in "$NVME_PATCH_DIR"/*.patch; do
        name="$(basename "$patch")"
        NVME_PATCHES+=("$name")
        EXTRA_PATCHES+=("$name")
        cp "$patch" .
    done
    shopt -u nullglob
fi

if ((${#EXTRA_PATCHES[@]})); then
    log "Extra patches ($kver): ${EXTRA_PATCHES[*]}"
fi
if ((${#ZEN_PATCHES[@]})); then
    log "Zen kernel patches ($kver): ${ZEN_PATCHES[*]}"
fi
if ((${#NVME_PATCHES[@]})); then
    log "NVMe patches ($kver): ${NVME_PATCHES[*]}"
fi

cp "$REPO_ROOT/rpm/$KMODS_SCRIPT" .

# --- Out-of-tree drivers -----------------------------------------------------

# Copr builds without network access, so the sources travel inside the SRPM.
log "Fetching out-of-tree drivers"
kmods="$WORK_DIR/kmods"
mkdir -p "$kmods" "$WORK_DIR/oot"
cp -R "$REPO_ROOT/files" "$kmods/"
cp "$OOT_MODULES" "$kmods/"
while read -r name version commit url extra; do
    if [[ -z "${name:-}" || "$name" == \#* ]]; then
        continue
    fi
    [[ -n "${version:-}" && -n "${commit:-}" && -n "${url:-}" && -z "${extra:-}" ]] \
        || die "malformed $OOT_MODULES line for '$name'"
    log "$name $version (${commit:0:12})"
    git init --quiet "$WORK_DIR/oot/$name"
    git -C "$WORK_DIR/oot/$name" fetch --quiet --depth 1 "$url" "$commit" \
        || die "cannot fetch $commit from $url"
    mkdir "$kmods/$name"
    git -C "$WORK_DIR/oot/$name" archive FETCH_HEAD | tar -x -C "$kmods/$name"
    # Apply local, audited integration/hardening patches for this driver.
    if [[ -d "$REPO_ROOT/patches/$name" ]]; then
        shopt -s nullglob
        for patch in "$REPO_ROOT/patches/$name"/*.patch; do
            log "Applying $name patch: $(basename "$patch")"
            # Prevent git from discovering the enclosing koon-kernel repo and
            # skipping patch paths as outside the current directory.
            (cd "$kmods/$name" && GIT_CEILING_DIRECTORIES="$kmods" \
                git apply --whitespace=nowarn "$patch") \
                || die "failed to apply $patch to $name"
        done
        shopt -u nullglob
    fi
done < "$OOT_MODULES"
tar -C "$kmods" -cJf "$KMODS_TARBALL" .

# --- Config and spec ---------------------------------------------------------

log "Applying Kōon config and spec changes"
{
    echo
    if [[ "$NATIVE_CPU" == 1 ]]; then
        sed -e 's/^# CONFIG_X86_NATIVE_CPU is not set$/CONFIG_X86_NATIVE_CPU=y/' \
            "$OVERRIDES"
    else
        cat "$OVERRIDES"
    fi
    if [[ "$O3" == 1 ]]; then
        cat <<'EOF'

# Linux-tkg O3 compiler optimization (KOON_O3=1)
# CONFIG_CC_OPTIMIZE_FOR_PERFORMANCE is not set
CONFIG_CC_OPTIMIZE_FOR_PERFORMANCE_O3=y
EOF
    fi
} >> kernel-local
if [[ -n "$CPU_TARGET" ]]; then
    log "CPU target: $CPU_TARGET (-march=$CPU_TARGET -mtune=$CPU_MTUNE)"
elif [[ "$NATIVE_CPU" == 1 ]]; then
    log "CPU target: native/local (-march=native)"
else
    log "CPU target: generic x86-64"
fi

sed -i -E "s|^#[[:space:]]*%?define buildid .*|%define buildid $BUILDID|" kernel.spec

# Out-of-tree drivers: declare the sources, build them once the stock kernel's
# modules are installed and listed, verify their signatures after Fedora signs
# the buildroot, and put their config files in place on the installed system.
edit_dir="$WORK_DIR/spec-edits"
mkdir "$edit_dir"
# insert_after LINE FILE: append FILE after the only line of kernel.spec equal to LINE.
insert_after() {
    local n
    n="$(grep -nxF -- "$1" kernel.spec | cut -d: -f1 || true)"
    [[ "$n" =~ ^[0-9]+$ ]] || die "kernel.spec: expected exactly one '$1'"
    sed -i "${n}r $2" kernel.spec
}
# insert_before LINE FILE: insert FILE before the only line of kernel.spec equal to LINE.
insert_before() {
    local n
    n="$(grep -nxF -- "$1" kernel.spec | cut -d: -f1 || true)"
    [[ "$n" =~ ^[0-9]+$ ]] || die "kernel.spec: expected exactly one '$1'"
    (( n > 1 )) || die "kernel.spec: cannot insert before line 1 ('$1')"
    sed -i "$((n - 1))r $2" kernel.spec
}

# Module compression must match the kernel config and Fedora's spec macros.
# Keep MODULE_COMPRESS_ALL unset so Fedora signs modules before compressing.
if grep -qxF 'CONFIG_MODULE_COMPRESS_ZSTD=y' kernel-local; then
    compression=zstd
    compression_flags='--rm'
    compext=zst
elif grep -qxF 'CONFIG_MODULE_COMPRESS_XZ=y' kernel-local; then
    compression=xz
    compression_flags='--compress --check=crc32 --lzma2=dict=1MiB'
    compext=xz
else
    die "kernel-local: expected CONFIG_MODULE_COMPRESS_ZSTD=y or CONFIG_MODULE_COMPRESS_XZ=y"
fi
log "Module compression: $compression"
sed -i \
    -e "s|^%global compression xz$|%global compression $compression|" \
    -e "s|^%global compression_flags --compress --check=crc32 --lzma2=dict=1MiB$|%global compression_flags $compression_flags|" \
    -e "s|^%global compext xz$|%global compext $compext|" \
    kernel.spec

kmods_build="bash %{SOURCE5001} build %{SOURCE5000} \$RPM_BUILD_ROOT \$KernelVer ../kernel-modules.list %compext %{make} %{?_smp_mflags} ARCH=\$Arch KCFLAGS=\"\$KCFLAGS\""
printf '%s\n' 'if [ $DoModules -eq 1 ] && [ -z "$Variant" ]; then' "    $kmods_build" 'fi' >"$edit_dir/build"
insert_after '    fi # $DoModules -eq 1' "$edit_dir/build"

# __spec_install_post: Fedora 45 ends the macro at __modsign_install_post
# (no trailing backslash); rawhide continues it with a following
# __kmod_depcache_install_post line. Insert verify so it continues the macro in
# both layouts and the following line remains part of the macro.
if [[ "$(grep -cxF -- "  %{__modsign_install_post}\\" kernel.spec)" == 1 ]]; then
    signing="  %{__modsign_install_post}\\"
    verify_line="  bash %{SOURCE5001} verify \"\$RPM_BUILD_ROOT\"\\"
elif [[ "$(grep -cxF -- "  %{__modsign_install_post}" kernel.spec)" == 1 ]]; then
    sed -i 's/^  %{__modsign_install_post}$/&\\/' kernel.spec
    signing="  %{__modsign_install_post}\\"
    verify_line="  bash %{SOURCE5001} verify \"\$RPM_BUILD_ROOT\""
else
    die "kernel.spec: expected one __modsign_install_post line"
fi
printf '%s\n' "$verify_line" >"$edit_dir/verify"
insert_after "$signing" "$edit_dir/verify"

cat >"$edit_dir/posttrans" <<'SPEC'
if [ -d /lib/modules/%{KVERREL}%{?1:+%{1}}/koon ]; then\
	cp -r /lib/modules/%{KVERREL}%{?1:+%{1}}/koon/. /usr/lib/ || :\
fi\
SPEC
insert_after '%{expand:%%posttrans %{?1:%{1}-}modules}\' "$edit_dir/posttrans"

# find-debuginfo strips the modules but keeps their .BTF. Out-of-tree modules also
# need .BTF.base: without it the kernel refuses to load them (BTF: -22).
sed -i "s/ --keep-section '\.BTF' / --keep-section '.BTF' --keep-section '.BTF.base' /" kernel.spec

# The spec applies patches by name in %prep, so declaring the patches is not
# enough: they also need ApplyOptionalPatch calls. Keep Fedora's ordering,
# then BORE, then the selected Linux-tkg patches, then linux-kernel-test.
{
    echo "Patch1000: $BORE_PATCH"
    patch_index=1001
    for name in "${EXTRA_PATCHES[@]}"; do
        echo "Patch${patch_index}: $name"
        patch_index=$((patch_index + 1))
    done
    echo "Source5000: $KMODS_TARBALL"
    echo "Source5001: $KMODS_SCRIPT"
} >"$edit_dir/patch-defs"
insert_before '# END OF PATCH DEFINITIONS' "$edit_dir/patch-defs"

{
    echo "ApplyOptionalPatch $BORE_PATCH"
    for name in "${EXTRA_PATCHES[@]}"; do
        echo "ApplyOptionalPatch $name"
    done
} >"$edit_dir/patch-applies"
insert_before 'ApplyOptionalPatch linux-kernel-test.patch' "$edit_dir/patch-applies"

# Explicit CPU targeting: hardcode -march/-mtune in the kernel Makefile so
# external modules and DKMS builds inherit the same target (Linux-tkg idea).
if [[ -n "$CPU_TARGET" ]]; then
    cat >"$edit_dir/cpu" <<EOF
# Kōon explicit CPU target: -march=$CPU_TARGET -mtune=$CPU_MTUNE
sed -i \\
  -e '/^KBUILD_CFLAGS[[:space:]]*+=[[:space:]]*\\\$(KCFLAGS)/i KBUILD_CFLAGS += -march=$CPU_TARGET -mtune=$CPU_MTUNE' \\
  -e '/^KBUILD_CPPFLAGS[[:space:]]*+=[[:space:]]*\\\$(KCPPFLAGS)/i KBUILD_CPPFLAGS += -march=$CPU_TARGET -mtune=$CPU_MTUNE' \\
  -e '/^KBUILD_RUSTFLAGS[[:space:]]*+=[[:space:]]*\\\$(KRUSTFLAGS)/i KBUILD_RUSTFLAGS += -Ctarget-cpu=$CPU_TARGET -Ztune-cpu=$CPU_MTUNE' \\
  Makefile
EOF
    insert_after 'ApplyOptionalPatch linux-kernel-test.patch' "$edit_dir/cpu"
fi

# %prep validates the configs of every architecture, even those not being built,
# and s390x/ppc64le have no HZ_1000. Keep only x86_64, the one we target.
DROP_CONFIGS="find . -name '%{name}-*.config' ! -name '*-x86_64*' -delete"
sed -i "/^FLAVOR=.* \.\/generate_all_configs\.sh\$/a $DROP_CONFIGS" kernel.spec

# Fail here, not hours into a Copr build, if the spec layout ever changes.
expect_once() {
    [[ "$(grep -cxF -- "$1" kernel.spec)" == 1 ]] || die "kernel.spec: expected exactly one '$1'"
}
expect_once "%define buildid $BUILDID"
expect_once "Patch1000: $BORE_PATCH"
expect_once "ApplyOptionalPatch $BORE_PATCH"
for name in "${EXTRA_PATCHES[@]}"; do
    grep -qxF -- "ApplyOptionalPatch $name" kernel.spec \
        || die "kernel.spec: ApplyOptionalPatch $name was not inserted"
    grep -qF -- ": $name" kernel.spec \
        || die "kernel.spec: Patch entry for $name was not inserted"
done
expect_once "$DROP_CONFIGS"
[[ "$(grep -cF -- "--keep-section '.BTF.base'" kernel.spec)" == 1 ]] \
    || die "kernel.spec: cannot keep .BTF.base in the modules"
expect_once "Source5000: $KMODS_TARBALL"
expect_once "Source5001: $KMODS_SCRIPT"
expect_once "    $kmods_build"
expect_once "$verify_line"
[[ "$(grep -cxF -- "%global compression $compression" kernel.spec)" -ge 1 ]] \
    || die "kernel.spec: module compression macro was not updated"
[[ "$(grep -cxF -- "%global compression_flags $compression_flags" kernel.spec)" -ge 1 ]] \
    || die "kernel.spec: module compression flags were not updated"
[[ "$(grep -cxF -- "%global compext $compext" kernel.spec)" -ge 1 ]] \
    || die "kernel.spec: module compression extension was not updated"
if [[ "$compression" == zstd ]]; then
    ! grep -qF -- '%global compression xz' kernel.spec \
        || die "kernel.spec: old xz compression macro still present"
    grep -qxF 'CONFIG_MODULE_COMPRESS_ZSTD=y' kernel-local \
        || die "kernel-local: CONFIG_MODULE_COMPRESS_ZSTD=y was not applied"
fi
if [[ -n "$CPU_TARGET" ]]; then
    grep -qF -- "KBUILD_CFLAGS += -march=$CPU_TARGET -mtune=$CPU_MTUNE" kernel.spec \
        || die "kernel.spec: CPU target snippet was not inserted"
fi
if [[ "$O3" == 1 ]]; then
    grep -qxF 'CONFIG_CC_OPTIMIZE_FOR_PERFORMANCE_O3=y' kernel-local \
        || die "kernel-local: CONFIG_CC_OPTIMIZE_FOR_PERFORMANCE_O3=y was not applied"
    grep -qxF '# CONFIG_CC_OPTIMIZE_FOR_PERFORMANCE is not set' kernel-local \
        || die "kernel-local: CONFIG_CC_OPTIMIZE_FOR_PERFORMANCE was not disabled"
fi
grep -qxF 'CONFIG_CMDLINE_BOOL=y' kernel-local \
    || die "kernel-local: CONFIG_CMDLINE_BOOL=y was not applied"
grep -qxF 'CONFIG_CMDLINE="threadirqs"' kernel-local \
    || die "kernel-local: CONFIG_CMDLINE=threadirqs was not applied"
grep -qxF '# CONFIG_CMDLINE_OVERRIDE is not set' kernel-local \
    || die "kernel-local: CONFIG_CMDLINE_OVERRIDE must remain unset"
if [[ "$NATIVE_CPU" == 1 ]]; then
    grep -qxF 'CONFIG_X86_NATIVE_CPU=y' kernel-local \
        || die "kernel-local: CONFIG_X86_NATIVE_CPU=y was not applied"
fi

# --- SRPM --------------------------------------------------------------------

log "Building SRPM"
fedpkg srpm >&2
srpms=(*.src.rpm)
[[ ${#srpms[@]} -eq 1 && -s "${srpms[0]}" ]] || die "expected exactly one SRPM, got: ${srpms[*]}"
mv "${srpms[0]}" "$OUTPUT_DIR/"
log "Done"
echo "$OUTPUT_DIR/${srpms[0]}"
