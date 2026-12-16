#!/usr/bin/env bash
# Runs inside the kernel RPM build.
#
#   build SOURCES_TAR BUILDROOT KVER FILE_LIST COMPEXT MAKE [ARG...]
#       Build the out-of-tree drivers in the current (built) kernel tree,
#       install them and their config files into BUILDROOT, and add them to
#       the kernel-modules file list.
#   verify BUILDROOT
#       Fail unless every driver is signed with the kernel's own module key and
#       still has the BTF sections it needs to load.
set -euo pipefail

die() { echo "koon-kmods: $*" >&2; exit 1; }

build() {
    local tarball=$1 root=$2 kver=$3 list=$4 compext=$5
    shift 5
    local make=("$@")
    local moddir="$root/lib/modules/$kver"
    local src name file dir version ko

    src="$(cd .. && pwd)/koon-kmods"
    rm -rf "$src"
    mkdir -p "$src"
    tar -xf "$tarball" -C "$src"

    # module() DIR [MAKE_VAR...]
    module() {
        local m="$src/$1"
        shift
        "${make[@]}" M="$m" "$@" modules
        "${make[@]}" M="$m" "$@" INSTALL_MOD_PATH="$root" INSTALL_MOD_DIR=extra/koon \
            KERNELRELEASE="$kver" DEPMOD=true mod-fw= modules_install
    }

    declare -A versions
    while read -r name version _; do
        versions[$name]=$version
    done < <(grep -v '^#' "$src/oot-modules.conf")

    find "$src/xone" -name '*.c' -exec sed -i "s/#VERSION#/${versions[xone]}/" {} +

    module nct6687d
    module lenovo-legion/kernel_module
    module ryzen_smu
    module xone
    module xpadneo/hid-xpadneo/src VERSION="${versions[xpadneo]}"

    # The list of modules this package must contain: a driver that silently
    # stops building one has to fail here.
    for name in nct6687 legion-laptop ryzen_smu hid-xpadneo xone_gip xone_dongle xone_wired; do
        [[ -f "$moddir/extra/koon/$name.ko" ]] || die "$name.ko was not built"
    done

    # Executable, so find-debuginfo strips them like the in-tree modules.
    chmod u+x "$moddir"/extra/koon/*.ko

    # Config files are stored under the versioned module directory and copied
    # to /usr/lib by %posttrans. Kernels are installed side by side, so a plain
    # file at a fixed path would conflict as soon as its content changed.
    local conf="$moddir/koon"
    cp -R "$src/files" "$conf"
    install -D -m 0644 "$src/xpadneo/hid-xpadneo/etc-modprobe.d/xpadneo.conf" "$conf/modprobe.d/xpadneo.conf"
    for file in "$src"/xpadneo/hid-xpadneo/etc-udev-rules.d/*.rules; do
        install -D -m 0644 "$file" "$conf/udev/rules.d/${file##*/}"
    done
    find "$conf" -type f -exec chmod 0644 {} +

    local licenses="$root/usr/share/licenses/koon-kmods-$kver"
    for dir in nct6687d lenovo-legion ryzen_smu xone; do
        install -D -m 0644 "$src/$dir/LICENSE" "$licenses/$dir"
    done
    install -D -m 0644 "$src/xpadneo/LICENSE.md" "$licenses/xpadneo"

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
