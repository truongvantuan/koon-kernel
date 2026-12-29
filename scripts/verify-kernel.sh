#!/usr/bin/env bash
# Verify the running local Koon kernel and HP EliteDesk 405 G6 hardware state.
# Exit status is non-zero if any required check fails.
# shellcheck disable=SC2009
set -euo pipefail

failures=0
ok() { printf 'OK   %s\n' "$*"; }
warn() { printf 'WARN %s\n' "$*"; }
bad() { printf 'FAIL %s\n' "$*" >&2; failures=$((failures + 1)); }

check_cmdline() {
    local arg=$1
    if grep -qw -- "$arg" /proc/cmdline; then ok "/proc/cmdline has $arg"; else bad "/proc/cmdline missing $arg"; fi
}
check_config_line() {
    local line=$1
    if grep -qxF -- "$line" "$cfg"; then ok "config: $line"; else bad "config missing: $line"; fi
}
check_sysctl() {
    local key=$1 expected=$2 actual
    actual="$(sysctl -n "$key" 2>/dev/null || true)"
    if [[ "$actual" == "$expected" ]]; then ok "sysctl $key=$actual"; else bad "sysctl $key='$actual' (expected '$expected')"; fi
}

kernel="$(uname -r)"
cfg="/boot/config-$kernel"

printf '==> Verifying kernel %s\n' "$kernel"
if [[ "$kernel" == *koon* ]]; then ok "running Koon kernel $kernel"; else warn "running kernel does not carry Koon tag: $kernel"; fi
[[ -r "$cfg" ]] || bad "missing $cfg"

check_cmdline threadirqs
if grep -q -- 'nvme.quirks=025e:f1ab:dmapool_align_512' /proc/cmdline; then
    ok "NVMe P41 Plus dmapool_align_512 quirk active on kernel cmdline"
elif [[ -r /etc/kernel/cmdline ]] && grep -q -- 'nvme.quirks=025e:f1ab:dmapool_align_512' /etc/kernel/cmdline; then
    warn "NVMe P41 Plus quirk configured in /etc/kernel/cmdline; reboot required to activate"
else
    warn "NVMe P41 Plus quirk missing from /proc/cmdline and /etc/kernel/cmdline"
fi
if [[ -r /sys/module/nvme/parameters/quirks ]] && grep -q -- '025e:f1ab:dmapool_align_512' /sys/module/nvme/parameters/quirks; then
    ok "NVMe module quirk parameter active"
else
    warn "NVMe module quirk parameter not active yet (reboot required after adding nvme.quirks=025e:f1ab:dmapool_align_512)"
fi
for line in \
    'CONFIG_DEBUG_INFO_BTF=y' \
    'CONFIG_SCHED_CLASS_EXT=y' \
    'CONFIG_SCHED_BORE=y' \
    'CONFIG_PREEMPT=y' \
    'CONFIG_HZ=1000' \
    'CONFIG_NTSYNC=y' \
    'CONFIG_LRU_GEN_ENABLED=y' \
    'CONFIG_CMDLINE_BOOL=y' \
    'CONFIG_CMDLINE="threadirqs"' \
    '# CONFIG_CMDLINE_OVERRIDE is not set' \
    'CONFIG_X86_AMD_PSTATE=y' \
    'CONFIG_X86_AMD_PSTATE_DEFAULT_MODE=3' \
    'CONFIG_HP_WMI=m' \
    'CONFIG_HP_BIOSCFG=m' \
    'CONFIG_SENSORS_K10TEMP=m' \
    'CONFIG_DRM_AMDGPU=m' \
    'CONFIG_DRM_AMDGPU_USERPTR=y' \
    'CONFIG_SND_HDA_INTEL=m' \
    'CONFIG_SND_HDA_CODEC_REALTEK=m' \
    'CONFIG_SND_HDA_CODEC_ALC662=m' \
    'CONFIG_IWLWIFI=m' \
    'CONFIG_IWLMVM=m' \
    'CONFIG_BT_HCIBTUSB=m' \
    'CONFIG_R8169=m' \
    'CONFIG_BLK_DEV_NVME=m' \
    'CONFIG_MODULE_SIG_SHA512=y' \
    'CONFIG_NR_CPUS=64' \
    '# CONFIG_MAXSMP is not set' \
    '# CONFIG_KUNIT is not set' \
    '# CONFIG_RUST is not set' \
    'CONFIG_KFENCE_SAMPLE_INTERVAL=0'; do
    check_config_line "$line"
done
if grep -qxF 'CONFIG_TCP_CONG_BBR3=y' "$cfg"; then
    check_config_line 'CONFIG_TCP_CONG_BBR3=y'
    if grep -qw bbr3 /proc/sys/net/ipv4/tcp_available_congestion_control 2>/dev/null; then
        ok "BBRv3 congestion control available (default remains BBR)"
    else
        bad "CONFIG_TCP_CONG_BBR3=y but bbr3 not in tcp_available_congestion_control"
    fi
fi
if grep -qxF '# CONFIG_BT_HCIBTUSB_POLL_SYNC is not set' "$cfg"; then
    ok "btusb poll_sync disabled by default in kernel config"
else
    warn "btusb poll_sync not disabled in kernel config (run time override expected)"
fi

check_sysctl kernel.sched_bore 1
check_sysctl vm.swappiness 10
check_sysctl vm.max_map_count 2147483642
check_sysctl vm.vfs_cache_pressure 50
check_sysctl kernel.sched_rt_runtime_us 980000
check_sysctl net.ipv4.tcp_congestion_control bbr
check_sysctl net.core.default_qdisc fq
if grep -q '\[always\]' /sys/kernel/mm/transparent_hugepage/enabled 2>/dev/null; then
    ok "THP enabled=always"
else
    warn "THP enabled=$(cat /sys/kernel/mm/transparent_hugepage/enabled 2>/dev/null || echo n/a) (run scripts/apply-host-tuning.sh)"
fi
if grep -q '\[defer+madvise\]' /sys/kernel/mm/transparent_hugepage/defrag 2>/dev/null; then
    ok "THP defrag=defer+madvise"
else
    warn "THP defrag=$(cat /sys/kernel/mm/transparent_hugepage/defrag 2>/dev/null || echo n/a)"
fi
for mnt in / /home /boot; do
    opts="$(findmnt -no OPTIONS --target "$mnt" 2>/dev/null || true)"
    if [[ ",$opts," == *,noatime,* ]]; then
        ok "$mnt mounted noatime"
    else
        warn "$mnt not mounted noatime (run scripts/apply-host-tuning.sh)"
    fi
done
if [[ -r /etc/pipewire/pipewire.conf.d/99-koon-lowlatency.conf ]]; then
    ok "PipeWire low-latency config present"
else
    warn "PipeWire low-latency config missing"
fi
if command -v pw-metadata >/dev/null 2>&1; then
    # PipeWire runs in the login user's session; when this script is invoked via
    # sudo, XDG_RUNTIME_DIR points at root and pw-metadata cannot connect.
    pw_uid="${SUDO_UID:-$(id -u)}"
    if [[ "$(id -u)" -eq 0 && "$pw_uid" != 0 ]]; then
        pw_q="$(sudo -u "#$pw_uid" env XDG_RUNTIME_DIR="/run/user/$pw_uid" \
            pw-metadata -n settings 0 2>/dev/null \
            | awk -F"'" '/clock\.quantum/ {print $4; exit}' || true)"
    else
        pw_q="$(pw-metadata -n settings 0 2>/dev/null | awk -F"'" '/clock\.quantum/ {print $4; exit}' || true)"
    fi
    if [[ "$pw_q" == 256 ]]; then ok "PipeWire quantum=256"; else warn "PipeWire quantum=${pw_q:-unavailable} (restart PipeWire/session)"; fi
fi
if [[ ! -e /etc/modprobe.d/99-amdgpu-overdrive.conf ]]; then
    ok "no stale amdgpu overdrive modprobe override"
else
    warn "stale /etc/modprobe.d/99-amdgpu-overdrive.conf present"
fi

if [[ -d /sys/kernel/sched_ext ]]; then ok "sched_ext interface present"; else bad "sched_ext interface missing"; fi
if [[ -r /sys/kernel/sched_ext/state ]]; then ok "sched_ext state: $(cat /sys/kernel/sched_ext/state)"; fi
irq_threads="$(ps -eLo comm 2>/dev/null | grep -c '^irq/' || true)"
if ((irq_threads >= 10)); then ok "threadirqs active ($irq_threads IRQ threads)"; else bad "only $irq_threads IRQ threads"; fi

for p in \
    /sys/devices/system/cpu/amd_pstate/status \
    /sys/devices/system/cpu/cpufreq/policy0/scaling_driver \
    /sys/devices/system/cpu/cpufreq/policy0/scaling_governor \
    /sys/devices/system/cpu/cpufreq/policy0/energy_performance_preference; do
    [[ -r "$p" ]] || { bad "missing $p"; continue; }
    value="$(cat "$p")"
    case "$p" in
        */amd_pstate/status)
            if [[ "$value" == active ]]; then ok "amd_pstate=active"; else bad "amd_pstate=$value"; fi
            ;;
        */scaling_driver)
            if [[ "$value" == amd-pstate-epp ]]; then ok "cpufreq=amd-pstate-epp"; else bad "cpufreq=$value"; fi
            ;;
        */scaling_governor)
            if [[ "$value" == performance ]]; then ok "governor=performance"; else warn "governor=$value"; fi
            ;;
        */energy_performance_preference)
            if [[ "$value" == performance ]]; then ok "EPP=performance"; else warn "EPP=$value"; fi
            ;;
    esac
done

# Verify the out-of-tree driver is signed with the kernel's own key.
ko="$(find "/lib/modules/$kernel/extra/koon" -maxdepth 1 -type f -name 'ryzen_smu.ko.*' -print -quit 2>/dev/null || true)"
if [[ -n "$ko" && -r "$ko" ]]; then
    ok "ryzen_smu module present ($(basename "$ko"))"
    ref="$(find "/lib/modules/$kernel/kernel/drivers/platform/x86" -name 'hp-wmi.ko*' -print -quit 2>/dev/null || true)"
    k1="$(modinfo -F sig_key "$ko" 2>/dev/null || true)"
    a1="$(modinfo -F sig_hashalgo "$ko" 2>/dev/null || true)"
    if [[ -n "$ref" ]]; then
        k2="$(modinfo -F sig_key "$ref" 2>/dev/null || true)"
        if [[ -n "$k1" && "$k1" == "$k2" && "$a1" == sha512 ]]; then ok "ryzen_smu signed with kernel key (sha512)"; else bad "ryzen_smu signature mismatch"; fi
    fi
    tmpko="$(mktemp)"
    decompress_ok=0
    case "$ko" in
        *.xz) xz -dc "$ko" >"$tmpko" 2>/dev/null && decompress_ok=1 ;;
        *.zst) zstd -dc "$ko" >"$tmpko" 2>/dev/null && decompress_ok=1 ;;
        *) cp "$ko" "$tmpko" && decompress_ok=1 ;;
    esac
    if ((decompress_ok)); then
        sections="$(readelf -SW "$tmpko" 2>/dev/null || true)"
        if grep -q ' .BTF ' <<<"$sections" && grep -q ' \.BTF\.base ' <<<"$sections"; then ok "ryzen_smu has .BTF and .BTF.base"; else bad "ryzen_smu missing BTF sections"; fi
    else
        bad "cannot decompress $ko"
    fi
    rm -f "$tmpko"
else
    bad "missing /lib/modules/$kernel/extra/koon/ryzen_smu.ko.xz or .ko.zst"
fi
if [[ -r /sys/kernel/ryzen_smu_drv/drv_version ]]; then
    ok "ryzen_smu loaded, driver version $(cat /sys/kernel/ryzen_smu_drv/drv_version)"
else
    warn "ryzen_smu not currently loaded"
fi

if [[ -r /sys/module/snd_hda_intel/parameters/power_save ]]; then
    hda_ps="$(cat /sys/module/snd_hda_intel/parameters/power_save)"
    if [[ "$hda_ps" == 0 ]]; then ok "HDA power_save=0 (host tuning applied)"; else warn "HDA power_save=$hda_ps (run scripts/apply-host-tuning.sh)"; fi
fi
if [[ -r /sys/module/iwlwifi/parameters/power_save ]]; then
    wifi_ps="$(cat /sys/module/iwlwifi/parameters/power_save)"
    if [[ "$wifi_ps" == N || "$wifi_ps" == 0 ]]; then ok "iwlwifi power_save=$wifi_ps"; else warn "iwlwifi power_save=$wifi_ps"; fi
fi
if [[ -r /sys/module/iwlmvm/parameters/power_scheme ]]; then
    wifi_scheme="$(cat /sys/module/iwlmvm/parameters/power_scheme)"
    if [[ "$wifi_scheme" == 1 ]]; then ok "iwlmvm power_scheme=1 (active/CAM)"; else warn "iwlmvm power_scheme=$wifi_scheme (1 configured in 99-koon-wifi.conf; reboot/reload to apply)"; fi
fi
for kv in \
    'bt_coex_active:Y' \
    'uapsd_disable:3' \
    'swcrypto:0' \
    'disable_11ac:N'; do
    key="${kv%%:*}" expected="${kv#*:}"
    p="/sys/module/iwlwifi/parameters/$key"
    [[ -r "$p" ]] || continue
    actual="$(cat "$p" 2>/dev/null || true)"
    if [[ "$actual" == "$expected" ]]; then
        ok "iwlwifi $key=$actual"
    else
        warn "iwlwifi $key=$actual (expected $expected in 99-koon-wifi.conf)"
    fi
done
if [[ -r /sys/module/amdgpu/parameters/ppfeaturemask ]]; then
    gpu_mask="$(cat /sys/module/amdgpu/parameters/ppfeaturemask)"
    if [[ "${gpu_mask,,}" == 0xfff7bfff ]]; then ok "amdgpu ppfeaturemask=$gpu_mask (overdrive disabled)"; else warn "amdgpu ppfeaturemask=$gpu_mask (0xfff7bfff configured in 99-koon-gpu.conf; reboot to apply)"; fi
fi
gpu_dev=""
for card in /sys/class/drm/card[0-9]*; do
    if [[ -r "$card/device/vendor" && "$(cat "$card/device/vendor")" == 0x1002 ]]; then gpu_dev="$card/device"; break; fi
done
if [[ -n "$gpu_dev" ]]; then
    gpu_dpm="$(cat "$gpu_dev/power_dpm_force_performance_level" 2>/dev/null || true)"
    if [[ "$gpu_dpm" == high ]]; then ok "amdgpu DPM=high"; else warn "amdgpu DPM=$gpu_dpm (expected high in desktop-performance)"; fi
    gpu_vram_used="$(cat "$gpu_dev/mem_info_vram_used" 2>/dev/null || true)"
    gpu_vram_total="$(cat "$gpu_dev/mem_info_vram_total" 2>/dev/null || true)"
    [[ -n "$gpu_vram_total" ]] && ok "amdgpu VRAM ${gpu_vram_used:-?}/${gpu_vram_total} bytes"
fi

# Display/monitor profile (HP EliteDesk 405 G6 + HKC MG27S9Q on DP-2).
dp_connected=0
dp_status=""
dp_dpms=""
drm_dbg=""
for dp in /sys/class/drm/card[0-9]*-DP-2; do
    [[ -e "$dp/status" ]] || continue
    dp_status="$(cat "$dp/status" 2>/dev/null || true)"
    dp_dpms="$(cat "$dp/dpms" 2>/dev/null || true)"
    if [[ -e "$dp/device" ]]; then
        # device -> <pci-bdf>/drm/cardN
        bdf="$(basename "$(dirname "$(dirname "$(readlink -f "$dp/device")")")")"
        [[ -n "$bdf" ]] && drm_dbg="/sys/kernel/debug/dri/$bdf"
    fi
    [[ "$dp_status" == connected ]] && { dp_connected=1; break; }
done
if ((dp_connected)); then
    ok "Display DP-2 connected"
    if [[ -r "$drm_dbg/DP-2/vrr_range" ]] \
        && grep -q 'Min: 48' "$drm_dbg/DP-2/vrr_range" 2>/dev/null \
        && grep -q 'Max: 144' "$drm_dbg/DP-2/vrr_range" 2>/dev/null; then
        ok "Display adaptive-sync range 48-144 Hz"
    else
        warn "Display VRR range not readable or unexpected"
    fi
    if [[ -r "$drm_dbg/DP-2/output_bpc" ]] && grep -q 'Maximum: 8' "$drm_dbg/DP-2/output_bpc" 2>/dev/null; then
        ok "Display sink max 8 bpc (matches EDID)"
    else
        warn "Display output bpc capability not verified"
    fi
    if [[ -r "$drm_dbg/DP-2/link_settings" ]] && grep -q 'Current:  4  0x14' "$drm_dbg/DP-2/link_settings" 2>/dev/null; then
        ok "Display DP link 4 lanes HBR2 (0x14)"
    else
        warn "Display DP link settings not verified"
    fi
    if [[ -r "$drm_dbg/crtc-0/amdgpu_current_bpc" ]] && grep -q 'Current: 8' "$drm_dbg/crtc-0/amdgpu_current_bpc" 2>/dev/null; then
        ok "Display active output 8 bpc"
    else
        warn "Display active bpc not verified"
    fi
    if [[ -r "$drm_dbg/crtc-0/amdgpu_current_colorspace" ]] && grep -q 'sRGB' "$drm_dbg/crtc-0/amdgpu_current_colorspace" 2>/dev/null; then
        ok "Display active colorspace sRGB"
    else
        warn "Display colorspace not verified"
    fi
    if [[ -r "$drm_dbg/state" ]] && grep -q 'mode: "2560x1440": 144 575020' "$drm_dbg/state" 2>/dev/null; then
        ok "Display active mode 2560x1440@144 (575.02 MHz pixel clock)"
    else
        warn "Display active mode not verified"
    fi
    if [[ -r "$drm_dbg/framebuffer" ]] && grep -q 'modifier=0x200000440517901' "$drm_dbg/framebuffer" 2>/dev/null; then
        ok "Display primary scanout uses tiled+DCC explicit modifier"
    else
        warn "Display DCC/modifier scanout not verified"
    fi
elif [[ "$dp_dpms" == Off || "$dp_dpms" == Off* ]]; then
    ok "Display DP-2 idle (DPMS off; active-mode checks skipped)"
elif [[ -n "$dp_status" ]]; then
    warn "Display DP-2 status=$dp_status"
fi
display_home="${HOME:-}"
if [[ -n "${SUDO_USER:-}" && "${SUDO_USER}" != root ]]; then
    _home="$(getent passwd "$SUDO_USER" 2>/dev/null | cut -d: -f6 || true)"
    [[ -n "$_home" ]] && display_home="$_home"
fi
if [[ -z "$display_home" ]]; then
    display_home="$(getent passwd "$(id -u)" 2>/dev/null | cut -d: -f6 || true)"
fi
if [[ -n "$display_home" && -r "$display_home/.config/monitors.xml" ]]; then
    if grep -q '<width>2560</width>' "$display_home/.config/monitors.xml" \
        && grep -q '<height>1440</height>' "$display_home/.config/monitors.xml" \
        && grep -q '<rate>144.000</rate>' "$display_home/.config/monitors.xml" \
        && grep -q '<ratemode>variable</ratemode>' "$display_home/.config/monitors.xml" \
        && grep -q '<scale>1</scale>' "$display_home/.config/monitors.xml"; then
        ok "GNOME monitor config: 2560x1440@144 variable, scale 1.0"
    else
        warn "GNOME monitor config differs from native 144 Hz variable/scale 1.0"
    fi
fi

if command -v iw >/dev/null 2>&1; then
    for iface in $(iw dev 2>/dev/null | awk '$1 == "Interface" {print $2}'); do
        wifi_ps_state="$(iw dev "$iface" get power_save 2>/dev/null | awk -F': ' '{print $2}')"
        if [[ "$wifi_ps_state" == off ]]; then ok "Wi-Fi $iface power save off"; else warn "Wi-Fi $iface power save=$wifi_ps_state"; fi
    done
fi
if [[ -r /sys/module/btusb/parameters/enable_autosuspend ]]; then
    bt_ps="$(cat /sys/module/btusb/parameters/enable_autosuspend)"
    if [[ "$bt_ps" == N || "$bt_ps" == 0 ]]; then ok "btusb autosuspend disabled"; else warn "btusb autosuspend=$bt_ps (run scripts/apply-host-tuning.sh)"; fi
fi
for dev in /sys/bus/usb/devices/*; do
    [[ -r "$dev/idVendor" && -r "$dev/idProduct" ]] || continue
    if [[ "$(cat "$dev/idVendor")" == 8087 && "$(cat "$dev/idProduct")" == 0a2b ]]; then
        bt_usb_power="$(cat "$dev/power/control" 2>/dev/null || true)"
        if [[ "$bt_usb_power" == on ]]; then ok "Intel BT USB power/control=on"; else warn "Intel BT USB power/control=$bt_usb_power (expected on)"; fi
    fi
done
poll_sync=/sys/kernel/debug/bluetooth/hci0/force_poll_sync
if [[ -e "$poll_sync" ]]; then
    poll_val="$(cat "$poll_sync" 2>/dev/null || true)"
    if [[ "$poll_val" == N ]]; then
        ok "btusb force_poll_sync=N (no 1 ms ACL batching)"
    else
        warn "btusb force_poll_sync=$poll_val (expected N; reboot or power-cycle hci0)"
    fi
fi
if systemctl is-enabled koon-bt-poll-sync.service >/dev/null 2>&1; then
    ok "koon-bt-poll-sync.service enabled"
else
    warn "koon-bt-poll-sync.service not enabled (run scripts/apply-host-tuning.sh)"
fi
if grep -q '^FastConnectable = true$' /etc/bluetooth/main.conf 2>/dev/null; then
    ok "BlueZ FastConnectable=true configured"
else
    warn "BlueZ FastConnectable=true not configured (run scripts/apply-host-tuning.sh)"
fi
if [[ "$(id -u)" -eq 0 ]] && command -v btmgmt >/dev/null 2>&1 && bluetoothctl show 2>/dev/null | grep -q 'Powered: yes'; then
    if btmgmt --index 0 info 2>/dev/null | grep -q 'current settings:.*fast-connectable'; then
        ok "BlueZ fast-connectable active"
    else
        warn "BlueZ fast-connectable not active (restart bluetooth.service or run scripts/apply-host-tuning.sh)"
    fi
fi
hp_sensor=""
for h in /sys/class/hwmon/hwmon*; do
    if [[ "$(cat "$h/name" 2>/dev/null)" == hp_wmi_sensors ]]; then hp_sensor="$h"; break; fi
done
if [[ -n "$hp_sensor" ]]; then
    fan_rpm="$(cat "$hp_sensor/fan1_input" 2>/dev/null || true)"
    if [[ "$fan_rpm" =~ ^[0-9]+$ && "$fan_rpm" -gt 0 ]]; then ok "HP WMI fan sensor active (${fan_rpm} RPM)"; else warn "HP WMI sensors present, fan RPM=${fan_rpm:-unavailable}"; fi
else
    bad "hp-wmi-sensors hwmon missing (run scripts/apply-host-tuning.sh)"
fi

for mod in amdgpu snd_hda_intel iwlwifi btusb nvme zram k10temp hp_wmi hp_wmi_sensors; do
    if lsmod | awk '{print $1}' | grep -qx "$mod"; then ok "module loaded: $mod"; else bad "module not loaded: $mod"; fi
done

if vainfo 2>/dev/null | grep -q 'Driver version'; then ok "VA-API works"; else bad "VA-API check failed"; fi
if aplay -l 2>/dev/null | grep -q 'ALC897 Analog'; then ok "ALC897 analog audio present"; else bad "ALC897 audio missing"; fi
wifi_ifaces="$(iw dev 2>/dev/null | awk '$1 == "Interface" {print $2}')"
if [[ -n "$wifi_ifaces" ]]; then ok "Wi-Fi interface present"; else bad "Wi-Fi interface missing"; fi
wifi_connected=0
for iface in $wifi_ifaces; do
    if iw dev "$iface" link 2>/dev/null | grep -q '^Connected'; then wifi_connected=1; break; fi
done
if ((wifi_connected)); then ok "Wi-Fi connected"; else warn "Wi-Fi not connected"; fi
if command -v bluetoothctl >/dev/null && bluetoothctl show 2>/dev/null | grep -q 'Powered: yes'; then ok "Bluetooth powered"; else warn "Bluetooth not powered/verified"; fi

btrfs_stats="$(btrfs device stats / 2>/dev/null || true)"
btrfs_errors="$(printf '%s\n' "$btrfs_stats" | awk -F'[.[:space:]]+' '/_errs/ && $0 !~ / 0$/')"
if [[ -z "$btrfs_errors" ]]; then
    ok "Btrfs device stats clean"
else
    bad "Btrfs reports device errors: $(printf '%s' "$btrfs_errors" | tr '\n' ';' | sed 's/;*$//')"
fi
if zramctl 2>/dev/null | grep -q '/dev/zram0'; then ok "zram swap present"; else bad "zram swap missing"; fi
for timer in koon-storage-health.timer koon-btrfs-scrub.timer; do
    if systemctl is-enabled --quiet "$timer" 2>/dev/null && systemctl is-active --quiet "$timer" 2>/dev/null; then
        ok "timer active: $timer"
    else
        warn "timer not active: $timer (run scripts/apply-host-tuning.sh)"
    fi
done

if systemctl --failed --no-legend --no-pager 2>/dev/null | grep -q .; then
    bad "failed systemd units: $(systemctl --failed --no-legend --no-pager 2>/dev/null | awk '{print $1}' | paste -sd, -)"
else
    ok "no failed systemd units"
fi
if journalctl -k -b --no-pager 2>/dev/null | grep -Eq 'Kernel panic|Oops:|BUG: unable|general protection fault|Call Trace:'; then
    bad "kernel oops/panic found in journal"
else
    ok "no kernel oops/panic in current boot"
fi
if journalctl -k -b --no-pager 2>/dev/null | grep -q 'sched_ext: Failed to register kfunc sets'; then
    bad "sched_ext kfunc registration failed in journal"
else
    ok "no sched_ext kfunc registration failure in current boot"
fi

if ((failures)); then
    printf '==> Verification FAILED (%d checks)\n' "$failures" >&2
    exit 1
fi
printf '==> Verification PASSED\n'
