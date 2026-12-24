#!/usr/bin/env bash
# Runs inside the kernel RPM build.
#
#   build SOURCES_TAR BUILDROOT KVER FILE_LIST COMPEXT MAKE [ARG...]
#       Build the out-of-tree ryzen_smu driver in the current (built) kernel
#       tree, install it and its config files into BUILDROOT, and add them to
#       the kernel-modules file list.
#   verify BUILDROOT
#       Fail unless the driver is signed with the kernel's own module key and
#       still has the BTF sections it needs to load.
set -euo pipefail

die() { echo "koon-kmods: $*" >&2; exit 1; }

build() {
    local tarball=$1 root=$2 kver=$3 list=$4 compext=$5
    shift 5
    local make=("$@")
    local moddir="$root/lib/modules/$kver"
    local src module_dir file license

    src="$(cd .. && pwd)/koon-kmods"
    rm -rf "$src"
    mkdir -p "$src"
    tar -xf "$tarball" -C "$src"

    module_dir="$src/ryzen_smu"
    [[ -f "$module_dir/Makefile" ]] || die "ryzen_smu sources missing from $tarball"

    # Build against the kernel tree the spec is currently building.
    "${make[@]}" M="$module_dir" modules
    "${make[@]}" M="$module_dir" INSTALL_MOD_PATH="$root" INSTALL_MOD_DIR=extra/koon \
        KERNELRELEASE="$kver" DEPMOD=true mod-fw= modules_install

    [[ -f "$moddir/extra/koon/ryzen_smu.ko" ]] || die "ryzen_smu.ko was not built"

    # Executable, so find-debuginfo strips it like the in-tree modules.
    chmod u+x "$moddir"/extra/koon/*.ko

    # Config files are stored under the versioned module directory and copied
    # to /usr/lib by %posttrans. Kernels are installed side by side, so a plain
    # file at a fixed path would conflict as soon as its content changed.
    local conf="$moddir/koon"
    cp -R "$src/files" "$conf"
    find "$conf" -type f -exec chmod 0644 {} +

    local licenses="$root/usr/share/licenses/koon-kmods-$kver"
    license="$module_dir/LICENSE"
    [[ -s "$license" ]] || die "ryzen_smu LICENSE missing from $tarball"
    install -D -m 0644 "$license" "$licenses/ryzen_smu"

    {
        echo "%dir /lib/modules/$kver/extra"
        echo "%dir /lib/modules/$kver/extra/koon"
        for ko in "$moddir"/extra/koon/*.ko; do
            echo "/lib/modules/$kver/extra/koon/${ko##*/}.$compext"
        done
        echo "/lib/modules/$kver/koon"
        echo "%dir /usr/share/licenses/koon-kmods-$kver"
        for file in "$licenses"/*; do
            echo "%license ${file#"$root"}"
        done
        while read -r file; do
            install -D -m 0644 "$conf/$file" "$root/usr/lib/$file"
            echo "%ghost %attr(0644,root,root) /usr/lib/$file"
        done < <(cd "$conf" && find . -type f -printf '%P\n' | sort)
    } >> "$list"
}

# Runs after Fedora's __modsign_install_post, which signs every .ko in the
# buildroot with scripts/sign-file and certs/signing_key.pem, then compresses.
verify() {
    local root=$1 dir ref key ko sections tmp found=0
    tmp="$(mktemp)"
    for dir in "$root"/lib/modules/*/; do
        # Variants such as "+debug" carry no out-of-tree drivers.
        [[ "$dir" != *+*/ ]] || continue
        ref="$(find "$dir/kernel" -name '*.ko*' -print -quit)"
        [[ -n "$ref" ]] || die "no in-tree module in $dir"
        key="$(modinfo -F sig_key "$ref")"
        [[ -n "$key" ]] || die "$ref is not signed"
        for ko in "$dir"extra/koon/*.ko*; do
            [[ -f "$ko" ]] || die "no out-of-tree modules in $dir"
            [[ "$(modinfo -F sig_key "$ko")" == "$key" ]] || die "$ko is not signed with the kernel's key"
            [[ "$(modinfo -F sig_hashalgo "$ko")" == sha512 ]] || die "$ko is not signed with sha512"
            case "$ko" in
                *.xz) xz -dc "$ko" ;;
                *.zst) zstd -dc "$ko" ;;
                *) cat "$ko" ;;
            esac >"$tmp"
            sections="$(readelf -SW "$tmp")"
            [[ "$sections" != *" .BTF "* || "$sections" == *" .BTF.base "* ]] \
                || die "$ko lost its .BTF.base section and would not load"
            found=$((found + 1))
        done
    done
    rm -f "$tmp"
    (( found )) || die "no out-of-tree modules found in $root"
    echo "koon-kmods: $found modules signed with the kernel's module key (sha512)"
}

case "${1:-}" in
    build | verify) "$@" ;;
    *) die "unknown command: ${1:-}" ;;
esac
