# Intel 8265 Wi-Fi + Bluetooth driver analysis and latency/performance tuning

> **Update 2026-12-25:** `.koon.hp.74g` was built, installed, booted, and
> verified with `# CONFIG_BT_HCIBTUSB_POLL_SYNC is not set` compiled into the
> kernel (BORE 7.0.6 stable) plus all selected Linux 7.4/Zen/NVMe changes. See
> [kernel-74g-build-install-verification-2026-12-25.md](kernel-74g-build-install-verification-2026-12-25.md).

Date: 2026-12-25  
Host profile: HP EliteDesk 405 G6, Linux 7.4.0-59.koon.hp.74e.fc46.x86_64  
Hardware:

- Wi-Fi: Intel Wireless-AC 8265 / 8275, PCI `0000:03:00.0`, ID `8086:24fd`,
  driver `iwlwifi` + `iwlmvm`, firmware `36.c8e8e144.0 8265-36.ucode`
- Bluetooth: Intel combo radio on USB `1-5` (`0000:01:00.0` xHCI, full speed
  12 Mbps), ID `8087:0a2b`, driver `btusb` + `btintel`
- BlueZ 5.88, PipeWire 1.6.12, WirePlumber 0.5.19
- Paired Bluetooth HID keyboard `FC750RBT` (`20:73:10:01:25:49`)

Reviewed Linux 7.4 driver source under `/home/tvtuan/kernel-dev/7.4/linux`
(`drivers/net/wireless/intel/iwlwifi/` and `drivers/bluetooth/`), and
cross-checked every conclusion against the running `.74e` kernel via
`debugfs`, `sysfs`, `/proc/interrupts`, `iw`, `btmgmt`, and `bluetoothctl`.
The quarantined `.74f` boot entry was not used. Existing NVMe P41 Plus
`dmapool_align_512` fix remains active and untouched.

## Executive summary

The host was already using the correct performance/latency Wi-Fi settings
(CAM/no power save, U-APSD disabled, hardware crypto, BT coexistence enabled,
VHT enabled), so no speculative Wi-Fi module-parameter changes were made.

One concrete Linux 7.4 Bluetooth latency bug/default was found and fixed:
`CONFIG_BT_HCIBTUSB_POLL_SYNC=y` caused `btusb` to hold received bulk ACL
packets for one USB interrupt interval (1 ms = 1 jiffy at `CONFIG_HZ=1000`)
before passing them to HCI. That directly delays HID input, A2DP, RFCOMM, and
GATT ACL traffic from the Intel 8265. Disabling `force_poll_sync` removes the
extra batching delay and restores the direct bulk-to-HCI path.

Also enabled BlueZ `FastConnectable` for faster incoming page-scan reconnect
of the paired keyboard (native BlueZ feature; small idle-power tradeoff
accepted on this AC-powered desktop).

| Item | Decision | Result |
|---|---|---|
| `btusb` `poll_sync` (1 ms ACL batching) | Disabled per radio via debugfs, persisted before `bluetooth.service` | `force_poll_sync=N` live and after power cycles |
| BlueZ `FastConnectable` | Enabled in `/etc/bluetooth/main.conf` and live | `fast-connectable` in current settings |
| Wi-Fi CAM/no PS, U-APSD off, HW crypto, BT coex, VHT | Kept current settings | Verified active; no regression |
| Wi-Fi A-MSDU/RX buffer size, low-latency debugfs | Left default (no measured benefit) | Avoids memory/throughput tradeoff |
| BT USB autosuspend | Already disabled (kept) | USB `power/control=on`, active |
| Intel BT firmware/quirks | Kept native operational firmware path | Expected LE Coded warning only |
| `scripts/verify-kernel.sh` | Extended with Wi-Fi/BT checks | PASSED |

## Wi-Fi implementation

### Stack and data path

The 8265 uses the `iwlwifi` PCIe transport with the `iwlmvm` firmware offload
op-mode:

1. `iwlwifi` loads `8265-36.ucode` (`iwlwifi-mvm-firmware-20261124-1.fc45`)
   and creates the `wlp3s0` mac80211 device.
2. PCIe service requests a threaded MSI IRQ (`IRQ 82`, PCIe link
   `2.5 GT/s x1`, `LnkCtl: ASPM Disabled`). On this host `threadirqs` and
   IRQ affinity place it on CPU 14; the received path uses NAPI
   (`iwl_pcie_napi_poll` / `iwl_pcie_rx_handle`) and the TX path hands frames
   to firmware via PCIe TX/RX rings. The device is single-MSIX/MSI-vector
   here (one `iwlwifi` IRQ line), so there is no multi-queue RSS tuning knob
   to expose.
3. `iwlmvm` handles association, firmware rate scaling (`rs_fw`), aggregation
   (A-MPDU/A-MSDU), power policy, BT coexistence, scan, and crypto offload.
   Station debugfs showed the AP and station negotiated 80 MHz VHT with
   2-stream support and 3895-byte A-MSDU limit; rate control dynamically
   selected SISO MCS7 292.5 Mbps and sometimes NSS2 RX 351 Mbps as RSSI moved
   between about -56 and -61 dBm.
4. `iwlmvm` uses firmware crypto when `swcrypto=0`, and `bt_coex_active=1`
   lets firmware arbitrate the shared 2.4 GHz antenna path with Bluetooth
   (`BT_CONFIG`/coex schema and SMPS decisions in `mvm/coex.c`).

### Module parameters and current values

Current values from `/sys/module/{iwlwifi,iwlmvm}/parameters`:

| Parameter | Value | Code effect / assessment |
|---|---|---|
| `iwlmvm.power_scheme` | `1` (CAM) | `IWL_POWER_SCHEME_CAM`: `ps_disabled=true`, firmware device power-save flag not set (`mvm/power.c`); lowest wake latency, highest idle power. Keep. |
| `iwlwifi.power_save` | `N` | Interface power save disabled; `iw dev get power_save` is `off`; `phy0/power=0`, `smps used=off`. Keep. |
| `iwlwifi.uapsd_disable` | `3` | Disables U-APSD for BSS and P2P client; avoids trigger-frame/buffering latency. Keep. |
| `iwlwifi.bt_coex_active` | `Y` | Required native coexistence for this combo radio; source warns disabling it ignores BT activity and can break BT. Keep. |
| `iwlwifi.swcrypto` | `0` | Hardware/firmware crypto offload. Keep. |
| `iwlwifi.disable_11ac` | `N` | VHT retained; 8265 max is VHT 2x2. |
| `iwlwifi.11n_disable` | `0` | HT/aggregation retained. |
| `iwlwifi.disable_11ax` / `disable_11be` | `N` | No effect on 8265 (no HE/EHT hardware), harmless default. |
| `iwlwifi.amsdu_size` | `0` | Maps to 4 KiB RX buffers for this non-multi-queue 8000-family device; AP advertises 3895-byte A-MSDU, so 8K/12K buffers would not increase negotiated A-MSDU and would cost memory. Keep. |
| `iwlwifi.fw_restart` | `Y` | Native firmware recovery enabled. Keep. |
| `iwlwifi.enable_ini` | `16` | Default debug-INI setting; 8000-family `iwl_dbg_tlv_load_bin` skips the external yoyo debug binary. No performance path changed. |
| `iwlwifi.power_level` | `0` | Inactive with CAM/PS off. |
| `iwlwifi.remove_when_gone` | `N` | Avoid removing an inaccessible PCIe device. |
| `iwlwifi.nvm_file` | `(null)` | Uses OTP/NVM; no override. |

### Wi-Fi latency / low-latency path

`iwlmvm` has a per-vif low-latency state (`mvm/utils.c`, `iwl_mvm_update_low_latency`)
that can be triggered automatically after enough VO/VI packets
(`IWL_MVM_TCM_LOWLAT_ENABLE_THRESH = 100` packets/10 s) or forced via debugfs
`.../iwlmvm/low_latency`. It sends `LOW_LATENCY_CMD` only when firmware
reports `IWL_UCODE_TLV_CAPA_DYNAMIC_QUOTA`, and on multi-binding cases affects
quota/coex/SMPS selection. On this single-station host the readback was all
zero (`traffic=0 dbgfs=0 actual=0`) and it is not naturally triggered by
ordinary ping/browsing traffic.

A reversible A/B ping test forcing debugfs `low_latency=1` gave:

- baseline (150 pings to 1.1.1.1 at 50 ms): min 2.130 / avg 2.653 / max 9.648 / mdev 0.865 ms
- forced low-latency (120 pings, same target/interval): min 2.109 / avg 2.583 / max 10.410 / mdev 0.793 ms

The difference is within noise, so forcing the debugfs flag permanently would
add complexity for no demonstrated gain; it was reverted to `0`.

### Wi-Fi measurements and observations

- Associated to `TC1_1208_5G` (`84:74:60:11:e8:1c`), channel 36 (5180 MHz),
  80 MHz, WMM/WME and short-slot-time enabled, MFP off, DTIM 1, beacon 100 ms.
- AP advertised VHT 2x2 MCS 0-9 (780 Mbps max PHY) and 3895-byte A-MSDU.
- Station reported RX/TX bitrates varying with RF quality; at one sample:
  RX `351.0 MBit/s VHT-MCS 4/8 80MHz VHT-NSS 1/2`, TX
  `292.5 MBit/s VHT-MCS 7 80MHz VHT-NSS 1`, expected throughput
  `251.312 Mbps`, signal about -56 to -61 dBm, `tx failed: 0`,
  `beacon loss: 0`, `rx drop misc: 89`, about 4.5-5% retries. Debugfs
  `rate_scale_table` and `drv_tx_stats` show firmware did probe MIMO2 rates but
  usually fell back to SISO MCS7 under current RF conditions; this is firmware
  rate control responding to RF/retries, not a module-parameter restriction.
- Internet latency was stable: 100-150 pings to 1.1.1.1 at 50 ms interval had
  0% loss and about 2.6 ms average, min about 2.1 ms. Initial gateway ping
  (`192.168.1.1`, 20 at 200 ms) had 0% loss, min 0.789 / avg 1.043 ms. A
  high-rate 200-packet@50 ms gateway test hit gateway ICMP rate limiting
  (loss on gateway only while 1.1.1.1 stayed 0% loss), so it is not a Wi-Fi
  fault.
- Informal internet download (25 MB Cloudflare endpoint) sustained
  about 9.2 MB/s (~74 Mbps) over the tunnel/Internet path; this is not a
  controlled LAN throughput benchmark, but confirms there is no gross Wi-Fi
  throughput failure. The AP/radio settings and RF link are the limiting
  factors for raw PHY throughput.
- `ethtool -k wlp3s0` shows no checksum offload (fixed off), GSO/GRO on,
  TSO fixed off, scatter-gather on -- normal for `iwlwifi`, no tuning needed.
- PCIe ASPM is already disabled by the device/link (`LnkCtl: ASPM Disabled`),
  so no global `pcie_aspm`/cmdline change is warranted.

### Wi-Fi conclusion

No Wi-Fi driver or module-parameter change is justified beyond the existing
profile. In particular:

- Do not disable `bt_coex_active`: it would trade Wi-Fi stability for broken
  Bluetooth coexistence on this combo radio.
- Do not set `swcrypto=1`: software crypto would consume CPU and reduce
  throughput/latency.
- Do not enable U-APSD or power save: both add buffering/wake latency.
- `amsdu_size` larger than default does not help because the AP caps A-MSDU
  at 3895 bytes; `low_latency` debugfs force gave no measurable improvement.
- For higher Wi-Fi throughput/NSS2, use RF/AP-side improvements (placement,
  antenna orientation, less congested 5 GHz channel; VN regulatory rules allow
  23 dBm in UNII-1 and up to 30 dBm in 5725-5850 MHz if the AP supports it)
  rather than unsupported driver overrides.

## Bluetooth implementation

### USB and driver topology

`/sys/bus/usb/devices/1-5` is a full-speed (12 Mbps) Intel combo Bluetooth
device behind xHCI `0000:01:00.0` (`IRQ 38`, affinity CPU 12-13):

- interface `1-5:1.0` (wireless class): interrupt IN endpoint `ep_81`
  (`bInterval=1`, 1 ms), bulk endpoints `ep_02`/`ep_82` (64-byte max packet)
- interface `1-5:1.1`: isochronous endpoints for SCO/eSCO voice
- `btusb` matches `8087:0a2b` with `BTUSB_INTEL_COMBINED`. Probe allocates
  `btintel_data`, overrides event/bulk RX with Intel wrappers
  (`btintel_recv_event`, `btusb_recv_bulk_intel`), sets
  `hdev->send = btusb_send_frame_intel`, `hdev->reset = btusb_intel_reset`,
  and calls `btintel_configure_setup()`.

The Bluetooth stack is `btusb` (USB transport, interrupt events + bulk ACL +
isoc SCO) -> `btintel` (Intel setup/quirks/DDC/firmware/coredump/WBS) ->
generic `bluetooth` HCI/L2CAP core -> BlueZ `bluetoothd` -> PipeWire/audio/HID.

### Intel setup, firmware, and quirks

`btintel_setup_combined()` reads the Intel version via `HCI_Intel_Read_Version`
(0xfc05 with parameter 0xff). This 8265 reports:

- Intel hardware platform `0x37`, operational firmware (`fw_variant=0x23`),
  `Firmware revision 0.1 build 19 week 44 2021`
- SfP/WsP hardware variants (`0x0b`/`0x0c`), which `btintel` handles with the
  legacy bootloader path. For a controller already running operational SfP/WsP
  firmware, `btintel_download_fw()` intentionally returns early and does not
  replace it with `ibt-11-5.sfi`; `btintel` also sets
  `HCI_QUIRK_WIDEBAND_SPEECH_SUPPORTED`, MSFT opcode/extension support, and
  `HCI_QUIRK_BROKEN_LE_CODED` (these SfP/WsP variants do not support LE Coded
  PHY).
- Kernel firmware files present: `ibt-11-5.sfi/ddc`, `ibt-12-16.sfi/ddc` from
  `linux-firmware-20261124-1.fc45`; they are available for bootloader-mode
  recovery, not forced on the operational device.
- `HCI LE Coded PHY feature bit is set, but its usage is not supported.` in
  dmesg is the expected generic core warning for `HCI_QUIRK_BROKEN_LE_CODED`
  (`hci_broken_table` in `net/bluetooth/hci_sync.c`), not a fault. Keep it;
  do not force firmware flashing or remove the quirk.
- `btintel` also sets `HCI_QUIRK_STRICT_DUPLICATE_FILTER`,
  `HCI_QUIRK_SIMULTANEOUS_DISCOVERY`, and `HCI_QUIRK_NON_PERSISTENT_DIAG` for
  this device. Wide-band speech (mSBC/HFP) is advertised and active
  (`wide-band-speech` in `btmgmt info` current settings).

`btusb` parameters in use:

| Parameter | Value | Assessment |
|---|---|---|
| `enable_autosuspend` | `N` | Configured by `99-koon-bluetooth.conf`; USB device `power/control=on`, `runtime_status=active`. Avoids USB suspend/resume wake latency and remote-wakeup hazards. |
| `reset` | `Y` | Default HCI reset during init; required for clean controller state for this Intel part. |
| `disable_scofix` / `force_scofix` | `N` / `N` | No SCO MTU fixup needed for `8087:0a2b`; `btusb_work()` selects proper isoc alt settings for CVSD/mSBC. |
| `bluetooth.disable_ertm` | `N` | L2CAP ERTM allowed; native/default. |
| `bluetooth.disable_esco` | `N` | eSCO allowed; lower-latency voice link. |
| `bluetooth.enable_ecred` | `Y` | Enhanced Credit L2CAP enabled; native/default. |

### Critical finding: btusb poll_sync adds 1 ms ACL delay

The running 7.4 kernel is compiled with `CONFIG_BT_HCIBTUSB_POLL_SYNC=y`
(verified in `/boot/config-7.4.0-59.koon.hp.74e.fc46.x86_64`), and the Kconfig
default is `y`. In this mode (`btusb_main.c`):

- `enable_poll_sync = IS_ENABLED(CONFIG_BT_HCIBTUSB_POLL_SYNC)` is true for
  the legacy-protocol path (`data->proto == BTUSB_PROTO_LEGACY`);
  probe sets `data->poll_sync = enable_poll_sync` (line ~4813-4818).
- On `open()`/resume, `btusb_submit_intr_urb()` initializes
  `data->intr_interval` from the interrupt endpoint interval. The 8265
  endpoint is full-speed `bInterval=1` (1 ms), so with `CONFIG_HZ=1000`,
  `msecs_to_jiffies(1) == 1` jiffy = 1 ms (lines ~1704-1722).
- `btusb_recv_acl()` (lines ~1394-1406) then does **not** pass received ACL
  packets directly to HCI: it queues them on `data->acl_q` and schedules
  `rx_work` after `data->intr_interval` (1 ms). Events flush the queue
  immediately, but otherwise ACL packets wait for the next interrupt poll
  interval.

That path affects every ACL payload direction from the controller: HID
input reports (keyboard/mouse), A2DP/HFP audio if present, RFCOMM, GATT, and
other L2CAP traffic. It does not affect HCI event command responses (events
are delivered through the interrupt URB and flush queued ACL), but for an
idle/input device it can add up to a full 1 ms plus workqueue scheduling
latency to each packet burst.

The debugfs file `/sys/kernel/debug/bluetooth/hci0/force_poll_sync` reports and
controls this state. Writing is intentionally rejected while `HCI_UP` is set
or for non-legacy protocol, so the fix has two parts:

1. `/usr/local/libexec/koon-bt-poll-sync.sh`, installed by
   `scripts/apply-host-tuning.sh`, waits briefly for the debugfs node and
   writes `N` while `hci0` is still down.
2. `/etc/systemd/system/koon-bt-poll-sync.service` (oneshot, `WantedBy=bluetooth.service`,
   `Before=bluetooth.service`, `After=sys-kernel-debug.mount`) runs before
   `bluetoothd` powers/opens the adapter, so `poll_sync` is already disabled
   when the HCI device comes up.

Live validation performed:

- Initial state: `force_poll_sync=Y`, `btusb enable_autosuspend=N`.
- Powered `hci0` off with `bluetoothctl power off`, wrote `N` while down,
  powered on; verified `force_poll_sync=N`, `btmgmt info` still showed
  powered/SSP/BR-EDR/LE/secure-conn/wide-band-speech/ll-privacy.
- Tested the service script with `hci0` down and file forced back to `Y`:
  script changed it to `N` and logged
  `koon-bt-poll-sync: disabled btusb poll_sync (removes 1 ms ACL batching)`.
- Restarted `bluetooth.service`; `force_poll_sync` remained `N`, and
  `btmgmt info` confirmed `fast-connectable` plus all previous settings.
- Enabled service symlink exists in
  `/etc/systemd/system/bluetooth.service.wants/koon-bt-poll-sync.service`.

`force_poll_sync` is a per-device kernel debugfs override, not a custom driver
patch, so the running kernel and future kernels keep standard upstream
behavior for other Bluetooth USB devices while this host's Intel radio gets
the direct ACL path. No kernel rebuild or `.74e`/`.74f` boot entry change was
required.

### BlueZ policy: FastConnectable

`/etc/bluetooth/main.conf` had all policy values commented (defaults), so
`fast-connectable` was supported by the 8265 but not active. BlueZ documents
this option as faster incoming connections at the cost of higher power
consumption. Because this is an AC-powered desktop and the paired FC750RBT
keyboard reconnects as a paging device, it was enabled:

```ini
[General]
FastConnectable = true
```

- Live-tested with `btmgmt --index 0 fast-conn on`; current settings changed
  from
  `powered ssp br/edr le secure-conn wide-band-speech ll-privacy`
  to
  `powered fast-connectable ssp br/edr le secure-conn wide-band-speech ll-privacy`.
- After restarting `bluetooth.service` with the edited `main.conf`, current
  settings still included `fast-connectable`, proving the config applies at
  adapter power-on.
- Backup: `/etc/bluetooth/main.conf.koon.bak` and
  `/home/tvtuan/koon-optional-fix-backup-20261225/bluetooth-main.conf.before-wifi-bt-tuning`.

No other BlueZ policy was changed: `ControllerMode=dual`, SSP, secure
connections, LE, BR/EDR, LE privacy, and wide-band speech all remain native
supported defaults.

### Audio / PipeWire path

- BlueZ 5.88 + PipeWire 1.6.12 + WirePlumber 0.5.19 register A2DP endpoints
  for SBC, AAC, LDAC, faststream, and Opus variants (seen in bluetoothd
  journal). No Bluetooth audio sink/source was connected during this audit,
  so A2DP/HFP end-to-end latency was not measured; no speculative codec
  blacklist was added.
- The existing host PipeWire low-latency profile (`default.clock.quantum=256`
  and `max-quantum=256`, ~5.3 ms at 48 kHz) is already verified by
  `scripts/verify-kernel.sh` (`PipeWire quantum=256`) and applies to Bluetooth
  audio graphs as well.
- Intel WBS/mSBC support is active (`wide-band-speech`) and `disable_esco=N`;
  keep these for lower-latency voice when a headset is used.

### Bluetooth conclusion

The key controllable latency issue was `poll_sync` ACL batching; it is now
disabled live and persisted across boot via a standard systemd ordering hook.
FastConnectable improves page-scan reconnect latency for the paired HID
keyboard. Firmware/quirks and audio/SCO paths are healthy and should not be
overridden without a concrete headset/audio latency measurement.

## Applied changes

1. Wi-Fi: no new module/config changes; existing
   `/etc/modprobe.d/99-koon-wifi.conf` and NetworkManager power-save config
   retained and verified.
2. Bluetooth low-latency service:
   - `/usr/local/libexec/koon-bt-poll-sync.sh`
   - `/etc/systemd/system/koon-bt-poll-sync.service`
   - enabled via `WantedBy=bluetooth.service` with `Before=bluetooth.service`
   - live `force_poll_sync=N`
3. BlueZ:
   - `/etc/bluetooth/main.conf`: `FastConnectable = true`
   - live `btmgmt --index 0 fast-conn on` (confirmed active after service
     restart)
4. Kernel build configuration for future custom kernels:
   - `configs/koon-overrides.config` and
     `configs/koon-overrides-7.4.config` now set
     `# CONFIG_BT_HCIBTUSB_POLL_SYNC is not set`, making the low-latency
     direct ACL path the compile-time default for btusb. The running `.74e`
     kernel is not rebuilt/rebooted; it already has the equivalent runtime
     `force_poll_sync=N` override via the service above.
5. Repository:
   - `scripts/apply-host-tuning.sh`: installs/enables the poll-sync service,
     edits `main.conf` idempotently, applies live `force_poll_sync` and
     `btmgmt fast-conn on` where possible.
   - `scripts/verify-kernel.sh`: verifies Wi-Fi `bt_coex_active`, `uapsd_disable`,
     `swcrypto`, `disable_11ac`, Intel USB `power/control=on`,
     `force_poll_sync=N`, service enabled, `FastConnectable=true`, and active
     `fast-connectable`.
   - This report.

Backups made before the host Bluetooth edits:

- `/etc/bluetooth/main.conf.koon.bak`
- `/home/tvtuan/koon-optional-fix-backup-20261225/bluetooth-main.conf.before-wifi-bt-tuning`
- Existing NVMe/UKI/maccel backups remain in
  `/home/tvtuan/koon-optional-fix-backup-20261225/`.

## Verification

`sudo ./scripts/verify-kernel.sh` **PASSED** with all existing checks plus:

```text
OK   iwlwifi power_save=N
OK   iwlmvm power_scheme=1 (active/CAM)
OK   iwlwifi bt_coex_active=Y
OK   iwlwifi uapsd_disable=3
OK   iwlwifi swcrypto=0
OK   iwlwifi disable_11ac=N
OK   Wi-Fi wlp3s0 power save off
OK   btusb autosuspend disabled
OK   Intel BT USB power/control=on
OK   btusb force_poll_sync=N (no 1 ms ACL batching)
OK   koon-bt-poll-sync.service enabled
OK   BlueZ FastConnectable=true configured
OK   BlueZ fast-connectable active
OK   Wi-Fi connected
OK   Bluetooth powered
OK   no failed systemd units
OK   no kernel oops/panic in current boot
```

Additional live checks:

- `btmgmt --index 0 info`:
  `current settings: powered fast-connectable ssp br/edr le secure-conn wide-band-speech ll-privacy`
- `cat /sys/kernel/debug/bluetooth/hci0/force_poll_sync` -> `N`
- `cat /sys/bus/usb/devices/1-5/power/control` -> `on`,
  `runtime_status` -> `active`
- `systemctl is-enabled koon-bt-poll-sync.service` -> `enabled`
- `systemctl show koon-bt-poll-sync.service` -> `Result=success`,
  `ExecMainStatus=0`
- No new kernel Bluetooth warnings or failed units; NVMe quirk and clean
  Btrfs stats remain unchanged.

## Guardrails and things intentionally not changed

- Do not disable `iwlwifi.bt_coex_active` on this combo radio: it would break
  Wi-Fi/BT coexistence arbitration and harm Bluetooth reliability.
- Do not enable Wi-Fi software crypto (`swcrypto=1`), U-APSD, or power save;
  they increase latency/CPU or wake time.
- Do not force-download Intel BT `.sfi` over operational firmware or remove
  `HCI_QUIRK_BROKEN_LE_CODED`; the current operational firmware/quirks are
  working and the LE Coded warning is expected for SfP/WsP.
- Do not disable `bluetooth` ERTM/eSCO/eCRED or `btintel` WBS without a
  specific failure; they are native capabilities for lower-latency links.
- Do not disable PCIe ASPM globally: Wi-Fi PCIe ASPM is already disabled on
  this device, and changing global ASPM could regress NVMe/power behavior.
- Do not use `iommu=pt` or disable IOMMU; unrelated to Wi-Fi/BT and contrary to
  prior NVMe stability/profile requirements.
- `.74f` remains quarantined and was not booted.

## Next validation / optional follow-ups

1. On the next normal boot, confirm the new unit ran before bluetoothd:
   `journalctl -b -t koon-bt-poll-sync` (if it wrote) and
   `cat /sys/kernel/debug/bluetooth/hci0/force_poll_sync` should be `N`.
   `verify-kernel.sh` checks this automatically.
2. For raw Wi-Fi throughput or NSS2, optimize RF/AP side (5 GHz channel
   occupancy, AP placement, antenna orientation; VN allows higher power in
   UNII-3 channels) rather than forcing unsupported driver settings.
3. If a Bluetooth headset/speaker is added, measure A2DP/HFP latency and
   verify codec negotiation in PipeWire/BlueZ; the host already has WBS/eSCO
   and 256-frame PipeWire quantum, so only add a codec policy if measurements
   show a problem.
4. Keep the existing `99-koon-wifi.conf`, `99-koon-bluetooth.conf`, and
   `koon-bt-poll-sync.service` in future image/install profiles; no kernel
   source patch is needed for the Wi-Fi or Bluetooth improvements.
