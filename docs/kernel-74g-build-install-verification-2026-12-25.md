# Kernel `.koon.hp.74g` build, install, and boot verification — 2026-12-25

## Build

Command:

```sh
KOON_BUILDID=.koon.hp.74g KOON_BORE_VERSION=7.0.6 ./scripts/build-7.4.sh
```

Build inputs (from repo scripts/config):

- Fedora Linux 7.4.0-59, pinned commit `31d20d1a1e0ddceee8aafa6519821a9fc486b746`
- Stable **BORE 7.0.6** (`patches/stable/0001-linux7.4-rc7-bore-7.0.6.patch`);
  testing BORE 7.1.0r2 remains quarantined with removed `.74f`
- `KOON_CPU=znver2` (`-march=znver2 -mtune=znver2`), `KOON_O3=0`
- Linux-tkg 7.4 patches `0001-pci-pme-wakeups`,
  `0002-evdev-use-call-rcu-detach`,
  `0003-sched-always-inline-finish-task-switch`
- Zen kernel 7.4 backports `0001`-`0007` (zswap/swap fixes, ftrace speedup,
  zram-zcomp-v7, optional BBRv3 selectable; default TCP CC remains `bbr`)
- NVMe P41 Plus quirk patch
  `0001-nvme-pci-add-dmapool-align-512-quirk-for-solidigm-p41-plus.patch`
- `ryzen_smu` 0.1.7 with local native-sysfs locking compatibility patch
- `configs/koon-overrides-7.4.config` including:
  - `CONFIG_SCHED_BORE=y`, `CONFIG_MIN_BASE_SLICE_NS=2000000`
  - `CONFIG_PREEMPT=y`, `CONFIG_HZ=1000`, `CONFIG_CMDLINE="threadirqs"`
  - `CONFIG_SCHED_CLASS_EXT=y`, `CONFIG_NTSYNC=y`, `CONFIG_LRU_GEN_ENABLED=y`
  - `CONFIG_TCP_CONG_BBR3=y`, default `CONFIG_DEFAULT_TCP_CONG="bbr"`
  - `# CONFIG_BT_HCIBTUSB_POLL_SYNC is not set` (new compile-time default
    for direct btusb ACL path)
  - `CONFIG_MODULE_COMPRESS_ZSTD=y`, `CONFIG_MODULE_SIG_SHA512=y`
- Build tooling: `ccache` enabled; zstd module compression; debuginfo/BTF kept

Result: exit code `0`. Log:
`/home/tvtuan/kernel-dev/zen-audit/build-74g.log`.

Artifacts:

- SRPM:
  `output-7.4/kernel-7.4.0-59.koon.hp.74g.fc46.src.rpm`
- 14 RPMs under `~/rpmbuild-7.4/RPMS/x86_64/` (12 non-debuginfo + debuginfo
  + debuginfo-common)
- Build assertions passed: BTF, BORE, sched_ext, `threadirqs`, HP drivers,
  zstd modules, and `# CONFIG_BT_HCIBTUSB_POLL_SYNC is not set`
- Built package config confirmed:
  - `# CONFIG_BT_HCIBTUSB_POLL_SYNC is not set`
  - `CONFIG_TCP_CONG_BBR3=y`, `CONFIG_DEFAULT_TCP_CONG="bbr"`
  - `CONFIG_SCHED_BORE=y`, `CONFIG_CMDLINE="threadirqs"`
  - `CONFIG_DEBUG_INFO_BTF=y`

## Install

Pre-install backup of boot metadata:
`/home/tvtuan/koon-74g-backup-20261225/` (cmdline, BLS entries, ESP Linux
listing, `efibootmgr -v`, `.74e` config).

Installed all non-debuginfo `.74g` RPMs with
`dnf install -y --setopt=installonly_limit=4` so `.74d`/`.74e` fallbacks were
preserved during the install. Posttrans results:

- New `/boot/vmlinuz-...74g...`, `/boot/System.map-...74g...`,
  `/boot/config-...74g...`, `/boot/initramfs-...74g...img`
- New BLS entry
  `/boot/loader/entries/e0a68009983647e49dd9e6ed998fab61-7.4.0-59.koon.hp.74g.fc46.x86_64.conf`
- New UKI on ESP:
  `/boot/efi/EFI/Linux/e0a68009983647e49dd9e6ed998fab61-7.4.0-59.koon.hp.74g.fc46.x86_64.efi`
  (113 MiB, layout `uki`, boot entry `Boot0003`)
- maccel 0.6.0.1 DKMS built and signed for the new kernel; `ryzen_smu.ko.zst`
  present in `extra/koon/`; `grubby --default-kernel` = `.74g`
- UEFI BootOrder set to `0003,0005,0006,0004,0007,0002` (`BootNext: 0003`)
- Quarantined `.74f` packages (9 packages) removed after confirming the
  original `.74f` artifacts are backed up in
  `/home/tvtuan/koon-crash-backup-20261224-1025/`; this restored the 3-kernel
  installonly limit with `.74g` default, `.74e` first fallback, `.74d` second
  fallback, and removed `.74f` `Boot0004`/UKI.
- Final BootOrder after cleanup: `0003,0005,0006,0007,0002`

Install/cleanup logs:
`/home/tvtuan/kernel-dev/zen-audit/install-74g.log`,
`/home/tvtuan/kernel-dev/zen-audit/remove-74f.log`.

## Boot verification

Rebooted via `systemctl reboot --no-block`. Boot results:

- `uname -a`: `Linux fedora 7.4.0-59.koon.hp.74g.fc46.x86_64 #1 SMP
  PREEMPT_DYNAMIC Fri Dec 25 14:59:14 +07 2026 x86_64 GNU/Linux`
- `efibootmgr`: `BootCurrent: 0003`;
  `BootOrder: 0003,0005,0006,0007,0002`
- Actual kernel command line:
  `threadirqs root=UUID=6614e2d4-bab5-4bf6-b0bd-a2e6506bca88 ro rootflags=subvol=root rhgb quiet nmi_watchdog=0 nvme.quirks=025e:f1ab:dmapool_align_512`
- Boot entry `Boot0003` LoadOptions includes the root/NVMe quirk cmdline;
  BLS `.74g` entry also includes `nvme.quirks=025e:f1ab:dmapool_align_512`
- `/sys/class/nvme/nvme0/quirks` = `dmapool_align_512`;
  `/sys/module/nvme/parameters/quirks` = `025e:f1ab:dmapool_align_512`
- `/proc/sys/net/ipv4/tcp_available_congestion_control` includes `bbr3`;
  current `tcp_congestion_control=bbr`
- `ryzen_smu` loaded, version `0.1.7`; `koon-bt-poll-sync.service` active;
  `force_poll_sync=N`; keyboard `FC750RBT` connected (`BREDR.Connected:yes`);
  Bluetooth current settings include `fast-connectable`, `wide-band-speech`,
  `ll-privacy`
- Display/VRR/monitor checks all pass on `.74g` (2560x1440@144, DP 4-lane
  HBR2, 8 bpc sRGB, DCC modifier, VRR range 48-144, monitor config variable)
- `scripts/verify-kernel.sh`: **PASSED — 105 OK, 0 WARN, 0 FAIL**
  (`/home/tvtuan/kernel-dev/zen-audit/verify-post-74g-clean.txt`)
- No failed systemd units; no kernel Oops/panic; `IO_PAGE_FAULT` count for
  current boot = `0`; no GPU/Bluetooth/Wi-Fi/NVMe reset or fault errors
- Expected existing noise remains: HP/WMI ACPI firmware messages, amdgpu PSP
  `LOAD_TA` informational error, maccel DKMS module taint (MOK-signed
  out-of-tree module), and the SfP/WsP HCI LE Coded PHY quirk warning.

## Post-install soak and all-adjustments verification (2026-12-25 16:37-16:40)

On the booted `.74g` kernel, after 34 minutes uptime:

- Btrfs scrub on `/` completed in **1m58s** over **161.04 GiB** at
  **1.36 GiB/s**, **no errors found**; `btrfs device stats /` all zero
  (write/read/flush/corruption/generation errors).
- NVMe SMART: overall health **PASSED**, `Critical Warning=0`,
  `Media and Data Integrity Errors=0`, `Percentage Used=37%`,
  `Error Information Log Entries=114` unchanged; temporary peak during scrub
  74 C, cooled to 49 C.
- Current boot `IO_PAGE_FAULT` count: **0**; no Oops/panic; no failed system
  or user units.
- `scripts/verify-kernel.sh`: **105 OK, 0 WARN, 0 FAIL**.
- Detailed live audit (`/home/tvtuan/kernel-dev/zen-audit/verify-all-adjustments-20261225.txt`):
  **86 pass, 0 fail**, covering:
  - kernel/boot `.74g`, BootCurrent `0003`, BootOrder
    `0003,0005,0006,0007,0002`, `.74e`/`.74d` fallbacks, `.74f` backup present
  - kernel config (BORE, BBR3/default bbr, poll_sync disabled, BTF, sched_ext,
    NTSYNC, `threadirqs`, HZ=1000, zstd modules)
  - all host tuning files and live module/sysfs parameters (HDA, amdgpu,
    iwlwifi/iwlmvm, btusb, Wi-Fi power save off)
  - sysctls, noatime mounts, THP, zram, PipeWire quantum 256
  - active services, loaded modules (maccel, ryzen_smu, amdgpu, iwlwifi,
    iwlmvm, btusb, nvme, zram), stale/duplicate cleanup
  - Bluetooth `FC750RBT` connected, `force_poll_sync=N`, fast-connectable
    active; Wi-Fi connected (`-60 dBm`, RX 526.6 Mb/s NSS2 VHT80)
  - Display: DP-2 connected, VRR 48-144, 8 bpc sRGB, 4-lane HBR2, active
    2560x1440@144, DCC modifier, GNOME variable/scale 1.0
  - NVMe quirk active, Btrfs stats zero, SMART healthy, IO_PAGE_FAULT=0,
    BBR3 available with default `bbr`
  - User IBus GNOME session service masked; no failed user units

## Cleanup / backups

- Original `.74e`/`.74d` packages/UKIs/entries remain available as fallbacks.
  `.74f` was removed from the installed kernel set after confirming its
  artifacts remain backed up in
  `/home/tvtuan/koon-crash-backup-20261224-1025/`.
- Pre-install boot metadata backup:
  `/home/tvtuan/koon-74g-backup-20261225/`.
- Source/build/SRPM/RPM output:
  `build-7.4/`, `output-7.4/`, `~/rpmbuild-7.4/RPMS/x86_64/`.
- Verification logs under `/home/tvtuan/kernel-dev/zen-audit/`:
  `build-74g.log`, `install-74g.log`, `remove-74f.log`,
  `verify-post-74g-clean.txt`, `verify-all-adjustments-20261225.txt`.
