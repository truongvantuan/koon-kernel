#!/usr/bin/env bash
# Apply conservative host-level tuning for the HP EliteDesk 405 G6 profile.
# Run as root: sudo ./scripts/apply-host-tuning.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
log() { printf '==> %s\n' "$*"; }

[[ ${EUID:-$(id -u)} -eq 0 ]] || die "run as root (sudo $0)"

install_config() {
    local target=$1 tmp
    tmp="$(mktemp)"
    cat >"$tmp"
    install -D -m 0644 "$tmp" "$target"
    rm -f "$tmp"
}

install_exec() {
    local target=$1 tmp
    tmp="$(mktemp)"
    cat >"$tmp"
    install -D -m 0755 "$tmp" "$target"
    rm -f "$tmp"
}

# AC-powered mini PC: keep the HDA codec powered to avoid runtime-suspend
# first-play latency and codec pop/click artifacts with PipeWire/ALSA.
install_config /etc/modprobe.d/99-koon-audio.conf <<'EOF'
# Kōon local HP 405 G6 profile: keep HDA codecs active for low-latency audio.
options snd_hda_intel power_save=0 power_save_controller=N
EOF
log "Wrote /etc/modprobe.d/99-koon-audio.conf"

# Low-latency PipeWire graph quantum. Benchmarked 2026-12-20 on this desktop:
# 1024 -> 512 -> 256 -> 128 frames under full 16-thread CPU + VM + IO stress.
# 128 frames produced xruns; 256 frames gave zero xruns across three stress
# runs with 5.3 ms buffers (vs 21.3 ms at 1024). Clamp max-quantum too so
# clients requesting a larger buffer still run on the verified 256-frame
# graph. Applies on next PipeWire restart/session start.
install_config /etc/pipewire/pipewire.conf.d/99-koon-lowlatency.conf <<'EOF'
# Kōon local HP 405 G6 profile: 256-frame quantum = 5.3 ms at 48 kHz.
context.properties = {
    default.clock.quantum = 256
    default.clock.max-quantum = 256
}
EOF
log "Wrote /etc/pipewire/pipewire.conf.d/99-koon-lowlatency.conf"

# Expose HP WMI fan and temperature sensors (hp-wmi-sensors has no PCI/USB
# modalias, so load it explicitly).
install_config /etc/modules-load.d/99-koon-hp.conf <<'EOF'
# Kōon local HP 405 G6 profile: expose CPU fan/chassis temperature sensors.
hp-wmi-sensors
EOF
log "Wrote /etc/modules-load.d/99-koon-hp.conf"

# Bluetooth keyboard/mouse latency: avoid USB autosuspend on the Intel 8265
# combo radio. This is an AC-powered desktop, so the small power cost is fine.
install_config /etc/modprobe.d/99-koon-bluetooth.conf <<'EOF'
# Kōon local HP 405 G6 profile: avoid Bluetooth input wake-up latency.
options btusb enable_autosuspend=0
EOF
log "Wrote /etc/modprobe.d/99-koon-bluetooth.conf"

# BlueZ Fast Connectable: increase page-scan duty cycle so paired BR/EDR
# devices (e.g. the FC750RBT keyboard) reconnect faster. AC desktop, so the
# documented higher idle power is acceptable.
bluetooth_conf=/etc/bluetooth/main.conf
if [[ -f "$bluetooth_conf" ]]; then
    if grep -q '^FastConnectable = true$' "$bluetooth_conf"; then
        log "BlueZ FastConnectable already enabled in $bluetooth_conf"
    elif grep -q '^#FastConnectable = false$' "$bluetooth_conf"; then
        sed -i 's/^#FastConnectable = false$/FastConnectable = true/' "$bluetooth_conf"
        log "Enabled BlueZ FastConnectable in $bluetooth_conf"
    else
        log "WARNING: could not find the expected FastConnectable line in $bluetooth_conf"
    fi
fi

# Linux 7.4 defaults CONFIG_BT_HCIBTUSB_POLL_SYNC=y. On legacy-protocol
# controllers such as the Intel 8265 BT (8087:0a2b, full-speed 1 ms interrupt
# endpoint) that queues bulk ACL data for a full USB interrupt interval before
# delivering it to HCI, adding up to 1 ms to HID/A2DP/RFCOMM ACL RX. The
# debugfs override only accepts writes while hci0 is down, so apply it before
# bluetooth.service starts and also live when the adapter is already powered.
install_exec /usr/local/libexec/koon-bt-poll-sync.sh <<'EOF'
#!/bin/sh
# Disable btusb poll_sync ACL batching for the Intel 8265 combo radio.
# Kernel debugfs only allows changing force_poll_sync while hci0 is down.
set -u
path=/sys/kernel/debug/bluetooth/hci0/force_poll_sync
i=0
while [ ! -e "$path" ] && [ "$i" -lt 50 ]; do
    sleep 0.1
    i=$((i + 1))
done
if [ ! -e "$path" ]; then
    logger -t koon-bt-poll-sync "hci0 force_poll_sync node not found; skipping" 2>/dev/null || true
    exit 0
fi
if [ "$(cat "$path" 2>/dev/null || true)" = "N" ]; then
    exit 0
fi
if printf 'N\n' >"$path" 2>/dev/null && [ "$(cat "$path" 2>/dev/null || true)" = "N" ]; then
    logger -t koon-bt-poll-sync "disabled btusb poll_sync (removes 1 ms ACL batching)" 2>/dev/null || true
    exit 0
fi
logger -t koon-bt-poll-sync "hci0 already powered; could not change force_poll_sync" 2>/dev/null || true
exit 0
EOF
log "Wrote /usr/local/libexec/koon-bt-poll-sync.sh"

install_config /etc/systemd/system/koon-bt-poll-sync.service <<'EOF'
[Unit]
Description=Disable btusb poll_sync ACL batching for low-latency Bluetooth
After=sys-kernel-debug.mount
Before=bluetooth.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/bin/sh /usr/local/libexec/koon-bt-poll-sync.sh

[Install]
WantedBy=bluetooth.service
EOF
log "Wrote /etc/systemd/system/koon-bt-poll-sync.service"
if command -v systemctl >/dev/null 2>&1; then
    systemctl daemon-reload
    systemctl enable koon-bt-poll-sync.service >/dev/null 2>&1 || true
fi

# Silence harmless udev warnings for USB interfaces that do not expose
# power/wakeup; only write the attribute when it exists and is enabled.
install_config /etc/udev/rules.d/90-disable-usb-wakeup.rules <<'EOF'
# Kōon local HP 405 G6 profile: disable USB wakeup where supported.
ACTION=="add", SUBSYSTEM=="usb", ATTR{power/wakeup}=="enabled", ATTR{power/wakeup}="disabled"
EOF
log "Wrote /etc/udev/rules.d/90-disable-usb-wakeup.rules"

# Intel 8265 Wi-Fi: Continuously Active Mode (no firmware power save), U-APSD
# disabled for latency, hardware crypto, and Bluetooth coexistence left on.
# power_scheme is read at module load, so this takes effect on the next reboot
# or Wi-Fi module reload; interface power-save is also disabled live below.
install_config /etc/modprobe.d/99-koon-wifi.conf <<'EOF'
# Kōon local HP 405 G6 profile: Intel 8265 Wi-Fi performance/latency.
options iwlwifi power_save=0 bt_coex_active=1 uapsd_disable=3 swcrypto=0
options iwlmvm power_scheme=1
EOF
log "Wrote /etc/modprobe.d/99-koon-wifi.conf"

# NetworkManager: never re-enable Wi-Fi power save on this machine.
install_config /etc/NetworkManager/conf.d/99-koon-wifi.conf <<'EOF'
# Kōon local HP 405 G6 profile: keep Wi-Fi out of power save.
[connection]
wifi.powersave = 2
EOF
log "Wrote /etc/NetworkManager/conf.d/99-koon-wifi.conf"

# AMD Renoir iGPU: keep all stable DPM/display features, but clear the
# PP_OVERDRIVE_MASK bit (0x4000) from the default 0xfff7ffff mask. This avoids
# the "Overdrive is enabled" warning and TAINT_CPU_OUT_OF_SPEC; it does not
# change default clocks (DPM high already runs 1750/1600 MHz).
install_config /etc/modprobe.d/99-koon-gpu.conf <<'EOF'
# Kōon local HP 405 G6 profile: stable amdgpu features without overdrive taint.
options amdgpu ppfeaturemask=0xfff7bfff
EOF
log "Wrote /etc/modprobe.d/99-koon-gpu.conf"

# Remove the earlier local overdrive override if present: it conflicts with
# the managed 99-koon-gpu.conf and can reintroduce TAINT_CPU_OUT_OF_SPEC.
if [[ -e /etc/modprobe.d/99-amdgpu-overdrive.conf ]]; then
    rm -f /etc/modprobe.d/99-amdgpu-overdrive.conf
    log "Removed stale /etc/modprobe.d/99-amdgpu-overdrive.conf"
fi

# Solidigm P41 Plus (025e:f1ab) on Linux 7.4 needs the dmapool_align_512
# quirk to avoid AMD-Vi IO_PAGE_FAULT/data-integrity issues. New kernels built
# with patches/nvme/7.4 apply the quirk in nvme_id_table; add the equivalent
# module parameter to the persistent kernel cmdline until then. Existing UEFI
# UKI boot entries carry their own load options and must be updated as well.
nvme_quirk='nvme.quirks=025e:f1ab:dmapool_align_512'
cmdline=/etc/kernel/cmdline
if [[ -f "$cmdline" ]] && ! grep -q -- "$nvme_quirk" "$cmdline"; then
    cp -a "$cmdline" "$cmdline.koon.bak"
    python3 - "$cmdline" "$nvme_quirk" <<'PY'
import sys
path, quirk = sys.argv[1], sys.argv[2]
lines = open(path).read().splitlines()
for i in range(len(lines) - 1, -1, -1):
    if lines[i].strip() and not lines[i].lstrip().startswith('#'):
        lines[i] = lines[i].rstrip() + ' ' + quirk
        break
else:
    lines.append(quirk)
with open(path, 'w') as fh:
    fh.write('\n'.join(lines) + '\n')
PY
    log "Added $nvme_quirk to $cmdline (also update UEFI UKI load options and reboot)"
else
    log "NVMe P41 Plus cmdline quirk already present or $cmdline missing"
fi

# Runtime tuning inspired by Linux-tkg/Zenify:
# - Keep VFS caches longer on this 30 GiB machine.
# - Reserve 2% of each RT period for non-RT work with threaded IRQs/audio.
# - Keep swappiness 10 ahead of the packaged 98-koon-kernel default (100).
install_config /etc/sysctl.d/99-koon-runtime.conf <<'EOF'
# Kōon local HP 405 G6 runtime tuning.
vm.vfs_cache_pressure = 50
kernel.sched_rt_runtime_us = 980000
vm.swappiness = 10
EOF
log "Wrote /etc/sysctl.d/99-koon-runtime.conf"

# Keep BORE selected at boot (built into the fairness scheduler). If a
# sched_ext scheduler is manually loaded, the kernel restores BORE when that
# scheduler exits.
install_config /etc/sysctl.d/99-sched-bore.conf <<'EOF'
# Selected scheduler: BORE (built into the fairness scheduler).
# Keep BORE enabled at boot; if a sched_ext scheduler is manually loaded,
# BORE is automatically restored by the kernel when that scheduler exits.
kernel.sched_bore = 1
EOF
log "Wrote /etc/sysctl.d/99-sched-bore.conf"

# THP benchmark (2026-12-20, 4 GiB allocation, 4 KiB random access):
#   madvise default app: touch 1.747 s, rand 0.073 s, 0 MiB AnonHugePages
#   always default app:  touch 0.456 s, rand 0.033 s, 4096 MiB AnonHugePages
#   stress-ng --vm 8x1G: ~5-10% higher bogo ops with always.
# Keep background-only fallback compaction to avoid direct reclaim stalls.
install_config /etc/tmpfiles.d/99-koon-thp.conf <<'EOF'
# Kōon local HP 405 G6: transparent hugepages by default, background defrag.
w /sys/kernel/mm/transparent_hugepage/enabled - - - - always
w /sys/kernel/mm/transparent_hugepage/defrag - - - - defer+madvise
EOF
log "Wrote /etc/tmpfiles.d/99-koon-thp.conf"

# Btrfs/ext4 noatime: 20k-file read benchmark on /home (2026-12-20):
#   relatime 0.10 s -> noatime 0.08 s, and atime metadata updates stop.
# Add noatime to mounted system/home/boot entries idempotently.
fstab=/etc/fstab
if [[ -f "$fstab" ]]; then
    set +e
    fstab_result="$(python3 - "$fstab" <<'PY'
import os, sys, tempfile
path = sys.argv[1]
targets = {"/", "/home", "/boot", "/boot/efi"}
out = []
changed = False
with open(path, "r") as fh:
    for line in fh:
        stripped = line.strip()
        if stripped and not stripped.startswith("#"):
            fields = stripped.split()
            if len(fields) >= 4 and fields[1] in targets:
                opts = fields[3].split(",")
                if "noatime" not in opts:
                    opts = [o for o in opts if o not in ("atime", "relatime")]
                    opts.append("noatime")
                    fields[3] = ",".join(opts)
                    indent = line[: len(line) - len(line.lstrip())]
                    newline = indent + " ".join(fields) + "\n"
                    out.append(newline)
                    changed = True
                    continue
        out.append(line)
if changed:
    st = os.stat(path)
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".fstab.koon.")
    try:
        with os.fdopen(fd, "w") as fh:
            fh.writelines(out)
        os.chmod(tmp, st.st_mode & 0o7777)
        os.chown(tmp, st.st_uid, st.st_gid)
        os.replace(tmp, path)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)
    print("updated")
else:
    print("unchanged")
PY
)"
    rc=$?
    set -e
    if [[ $rc -eq 0 ]]; then
        log "/etc/fstab noatime: $fstab_result"
    else
        log "WARNING: could not update /etc/fstab for noatime"
    fi
fi

# Apply immediately to currently loaded modules/devices where possible.
if [[ -d /sys/module/snd_hda_intel/parameters ]]; then
    [[ -w /sys/module/snd_hda_intel/parameters/power_save ]] \
        && printf '0\n' >/sys/module/snd_hda_intel/parameters/power_save || true
    [[ -w /sys/module/snd_hda_intel/parameters/power_save_controller ]] \
        && printf 'N\n' >/sys/module/snd_hda_intel/parameters/power_save_controller || true
    log "Live snd_hda_intel power_save=$(cat /sys/module/snd_hda_intel/parameters/power_save 2>/dev/null || echo n/a) power_save_controller=$(cat /sys/module/snd_hda_intel/parameters/power_save_controller 2>/dev/null || echo n/a)"
fi

if [[ -w /sys/module/btusb/parameters/enable_autosuspend ]]; then
    printf 'N\n' >/sys/module/btusb/parameters/enable_autosuspend 2>/dev/null \
        || printf '0\n' >/sys/module/btusb/parameters/enable_autosuspend 2>/dev/null || true
fi
for dev in /sys/bus/usb/devices/*; do
    [[ -r "$dev/idVendor" && -r "$dev/idProduct" ]] || continue
    if [[ "$(cat "$dev/idVendor")" == 8087 && "$(cat "$dev/idProduct")" == 0a2b ]]; then
        [[ -w "$dev/power/control" ]] && printf 'on\n' >"$dev/power/control" || true
    fi
done
log "Live btusb enable_autosuspend=$(cat /sys/module/btusb/parameters/enable_autosuspend 2>/dev/null || echo n/a)"

poll_sync=/sys/kernel/debug/bluetooth/hci0/force_poll_sync
if [[ -e "$poll_sync" ]]; then
    if [[ "$(cat "$poll_sync" 2>/dev/null || true)" == N ]]; then
        log "Live btusb force_poll_sync=N"
    elif printf 'N\n' >"$poll_sync" 2>/dev/null; then
        log "Live btusb force_poll_sync=$(cat "$poll_sync" 2>/dev/null || echo n/a)"
    else
        log "WARNING: hci0 is powered; force_poll_sync will be disabled by koon-bt-poll-sync.service on next boot"
    fi
fi
if command -v btmgmt >/dev/null 2>&1 && bluetoothctl show 2>/dev/null | grep -q 'Powered: yes'; then
    btmgmt --index 0 fast-conn on >/dev/null 2>&1 || true
    log "Live Bluetooth settings: $(btmgmt --index 0 info 2>/dev/null | awk -F': ' '/current settings/ {print $2}' || echo n/a)"
fi

if command -v iw >/dev/null 2>&1; then
    for iface in $(iw dev 2>/dev/null | awk '$1 == "Interface" {print $2}'); do
        iw dev "$iface" set power_save off 2>/dev/null || true
        log "Live Wi-Fi $iface power_save=$(iw dev "$iface" get power_save 2>/dev/null | awk -F': ' '{print $2}' || echo n/a)"
    done
fi

# Ensure the active iGPU is in high performance DPM mode immediately.
for dev in /sys/class/drm/card*/device; do
    if [[ -w "$dev/vendor" ]]; then :; fi
    vendor_file="$dev/vendor"
    [[ -r "$vendor_file" && "$(cat "$vendor_file")" == 0x1002 ]] || continue
    if [[ -w "$dev/power_dpm_force_performance_level" ]]; then
        printf 'high\n' >"$dev/power_dpm_force_performance_level" 2>/dev/null || true
        log "Live amdgpu DPM=$(cat "$dev/power_dpm_force_performance_level" 2>/dev/null || echo n/a)"
    fi
    break
done

modprobe hp-wmi-sensors 2>/dev/null || true
fan_rpm="$(for h in /sys/class/hwmon/hwmon*; do
    [[ "$(cat "$h/name" 2>/dev/null)" == hp_wmi_sensors ]] && cat "$h/fan1_input" 2>/dev/null || true
done | head -1 || true)"
log "HP WMI sensors loaded (CPU fan=${fan_rpm:-n/a} RPM)"

if command -v sysctl >/dev/null 2>&1; then
    sysctl -w vm.vfs_cache_pressure=50 >/dev/null 2>&1 || true
    sysctl -w kernel.sched_rt_runtime_us=980000 >/dev/null 2>&1 || true
    sysctl -w vm.swappiness=10 >/dev/null 2>&1 || true
    sysctl -w kernel.sched_bore=1 >/dev/null 2>&1 || true
    log "Live sysctl: vfs_cache_pressure=$(sysctl -n vm.vfs_cache_pressure 2>/dev/null || echo n/a) sched_rt_runtime_us=$(sysctl -n kernel.sched_rt_runtime_us 2>/dev/null || echo n/a) swappiness=$(sysctl -n vm.swappiness 2>/dev/null || echo n/a) sched_bore=$(sysctl -n kernel.sched_bore 2>/dev/null || echo n/a)"
fi
if command -v systemd-tmpfiles >/dev/null 2>&1 && [[ -f /etc/tmpfiles.d/99-koon-thp.conf ]]; then
    systemd-tmpfiles --create /etc/tmpfiles.d/99-koon-thp.conf >/dev/null 2>&1 || true
    log "THP enabled=$(cat /sys/kernel/mm/transparent_hugepage/enabled 2>/dev/null || echo n/a) defrag=$(cat /sys/kernel/mm/transparent_hugepage/defrag 2>/dev/null || echo n/a)"
fi

# Apply noatime to already-mounted filesystems now; fstab persists it.
if command -v findmnt >/dev/null 2>&1; then
    for mnt in / /home /boot /boot/efi; do
        [[ -d "$mnt" ]] || continue
        opts="$(findmnt -no OPTIONS --target "$mnt" 2>/dev/null || true)"
        [[ -n "$opts" ]] || continue
        if [[ ",$opts," != *,noatime,* ]]; then
            if mount -o remount,noatime "$mnt" 2>/dev/null; then
                log "Remounted $mnt noatime"
            else
                log "WARNING: could not remount $mnt noatime now (will apply on next boot)"
            fi
        else
            log "$mnt already noatime"
        fi
    done
fi

if command -v udevadm >/dev/null 2>&1; then
    udevadm control --reload-rules 2>/dev/null || true
fi
if [[ -n "${SUDO_USER:-}" && "${SUDO_USER:-}" != root ]] && command -v runuser >/dev/null 2>&1; then
    # Best-effort live PipeWire config apply for the invoking desktop user.
    # A new login/session picks up the config automatically even if this fails.
    uid="$(id -u "$SUDO_USER" 2>/dev/null || true)"
    if [[ -n "$uid" && -S "/run/user/$uid/bus" ]]; then
        runuser -u "$SUDO_USER" -- env XDG_RUNTIME_DIR="/run/user/$uid" \
            systemctl --user restart pipewire.service pipewire-pulse.service wireplumber.service \
            >/dev/null 2>&1 || true
    fi
fi

# Storage reliability monitoring after the 2026-12-28 NVMe timeout incident:
# daily Btrfs/NVMe health check (tracks NVMe error-log baseline) plus a weekly
# low-priority Btrfs scrub of the root filesystem.
install -D -m 0755 "$REPO_ROOT/files/storage-health/koon-storage-health.sh" \
    /usr/local/libexec/koon-storage-health.sh
for unit in \
    koon-storage-health.service \
    koon-storage-health.timer \
    koon-btrfs-scrub.service \
    koon-btrfs-scrub.timer; do
    install -D -m 0644 "$REPO_ROOT/files/storage-health/$unit" "/etc/systemd/system/$unit"
done
log "Wrote storage health check and weekly Btrfs scrub units"
if command -v systemctl >/dev/null 2>&1; then
    systemctl daemon-reload
    systemctl enable --now koon-storage-health.timer koon-btrfs-scrub.timer >/dev/null 2>&1 || true
    log "Storage timers: health=$(systemctl is-enabled koon-storage-health.timer 2>/dev/null || echo n/a) scrub=$(systemctl is-enabled koon-btrfs-scrub.timer 2>/dev/null || echo n/a)"
fi

# amdgpu loads before /usr is available in some initramfs setups; refresh the
# current kernel initramfs so the new modprobe settings apply on next boot.
kernel="$(uname -r)"
if command -v dracut >/dev/null 2>&1 && [[ -f "/boot/initramfs-${kernel}.img" ]]; then
    log "Refreshing initramfs for $kernel (amdgpu modprobe settings)"
    dracut --force --kver "$kernel"
fi

log "Host tuning applied"
