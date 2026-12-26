# Kernel `.koon.hp.74h` build, install, and boot verification — 2026-12-26

Integrates the current Zen Linux 7.4 patch updates and verifies the rebuilt
kernel on the HP EliteDesk 405 G6. Keeps `.koon.hp.74g` and `.koon.hp.74e` as
installed fallbacks; `.koon.hp.74f` remains removed/quarantined with its
backup retained.

## Zen 7.4 updates integrated

- `patches/zen-kernel/7.4/0001-mm-zswap-drop-stale-zero-folio-entry.patch`
  synced with Zen `7.4/fixes` `23a5c5b630f7`: captures
  `swp_entry_t entry = folio->swap` before `swap_zeromap_folio_set()` and
  passes that entry to `zswap_invalidate()`.
- `patches/zen-kernel/7.4/0007-net-tcp-add-bbr3-congestion-control.patch`
  synced with Zen `7.4/bbr3` `10fbba8dbfc5` + `0451bf49c498`: adds
  `u32 mss_now` and the `mss_now == 0` guard in the BBR3 TSO kfunc, retaining
  the local `bbr3_*` / `tcp_bbr3_check_kfunc_ids` BTF-collision rename.
- `patches/zen-kernel/README.md` provenance updated to the 7.4 branches
  (`7.4/fixes` `9ebf785e3c`, `7.4/bbr3` `0451bf49c4`).
- `scripts/build-7.4.sh` default build ID updated to `.koon.hp.74h`.

## Build

Command:

```sh
KOON_BUILDID=.koon.hp.74h KOON_BORE_VERSION=7.0.6 ./scripts/build-7.4.sh
```

Build inputs (unchanged base/profile from `.74g` plus the Zen updates above):

- Fedora Linux 7.4.0-59, pinned commit `31d20d1a1e0ddceee8aafa6519821a9fc486b746`
- Stable **BORE 7.0.6**; testing BORE 7.1.0r2 remains quarantined with `.74f`
- `KOON_CPU=znver2`, `KOON_O3=0`
- Linux-tkg 7.4 patches `0001`-`0003`
- Zen kernel 7.4 backports `0001`-`0007` with the two updates above
- NVMe P41 Plus quirk patch
- `ryzen_smu` 0.1.7 with native-sysfs locking patch
- `configs/koon-overrides-7.4.config` unchanged (BORE, BBR3 selectable/default
  BBR, btusb `poll_sync` disabled, zstd modules, BTF/sched_ext, threadirqs)

Result: exit code `0`, `START 2026-12-26T16:06:41+07:00`,
`END 2026-12-26T16:40:26+07:00`. Log:
`/home/tvtuan/kernel-dev/zen-audit/build-74h.log`.

Artifacts:

- SRPM: `output-7.4/kernel-7.4.0-59.koon.hp.74h.fc46.src.rpm` (165 MiB)
- 14 RPMs under `~/rpmbuild-7.4/RPMS/x86_64/` (12 non-debuginfo + debuginfo +
  debuginfo-common)
- Build assertions passed: BTF, sched_ext, BORE, `threadirqs`, HP drivers,
  zstd modules, and `# CONFIG_BT_HCIBTUSB_POLL_SYNC is not set`
- Fresh `%prep` simulation applied all patches cleanly; SRPM inspection
  confirmed the updated `0001` entry capture and `0007` mss guard are present
  in the built source, along with Patch1004/Patch1010 entries.

## Install

Pre-install backup of boot metadata (plus previous `.74g` config and SRPM):
`/home/tvtuan/koon-74h-backup-20261226/`
(`cmdline.before`, `efibootmgr.before`, `efi-linux-list.before`,
`loader-entries.before`, `config-74g.before`, `config-74d.before`). The `.74g`
SRPM was also copied to `/home/tvtuan/koon-74g-backup-20261225/`.

- Installed 12 non-debuginfo `.74h` RPMs with
  `dnf install -y --setopt=installonly_limit=4`:
  `/home/tvtuan/kernel-dev/zen-audit/install-74h.log`.
- Posttrans created `/boot/vmlinuz-...74h...`, initramfs, BLS entry, and UKI
  `/boot/efi/EFI/Linux/e0a68009983647e49dd9e6ed998fab61-7.4.0-59.koon.hp.74h.fc46.x86_64.efi`
  (new UKI boot entry `Boot0000`).
- `grubby --default-kernel` = `/boot/vmlinuz-7.4.0-59.koon.hp.74h.fc46.x86_64`;
  BLS `.74h` cmdline includes `nvme.quirks=025e:f1ab:dmapool_align_512`.
- maccel 0.6.0.1 DKMS rebuilt and signed for `.74h`; `ryzen_smu.ko.zst`
  present; both modules loaded and signed (`sha512`) on boot.
- Removed the 9 old `.74d` RPMs with `dnf remove -y` to return to the
  3-kernel installonly limit:
  `/home/tvtuan/kernel-dev/zen-audit/remove-74d.log`.
  DNF removed `.74d` boot files, BLS entry, UKI, and `Boot0006` automatically.
  Final installed kernels: `.74e`, `.74g`, `.74h` (default).
- Set UEFI BootOrder to `0000,0003,0005,0007,0002` and `BootNext=0000`
  (`Boot0000` `.74h`, `Boot0003` `.74g`, `Boot0005` `.74e`, `Boot0007` GRUB,
  `Boot0002` USB); rebooted with `systemctl reboot --no-block`.

## Boot verification

- Running kernel: `7.4.0-59.koon.hp.74h.fc46.x86_64`
  (`#1 SMP PREEMPT_DYNAMIC Sat Dec 26 16:11:07 +07 2026`).
- `efibootmgr`: `BootCurrent: 0000`; `BootNext` cleared after boot;
  `BootOrder: 0000,0003,0005,0007,0002`; 3 UKIs and 3 kernel BLS entries on
  disk (plus rescue).
- Cmdline: `threadirqs root=UUID=6614e2d4-bab5-4bf6-b0bd-a2e6506bca88 ro
  rootflags=subvol=root rhgb quiet nmi_watchdog=0
  nvme.quirks=025e:f1ab:dmapool_align_512`.
- NVMe quirk active: `/sys/class/nvme/nvme0/quirks` =
  `dmapool_align_512`; `/sys/module/nvme/parameters/quirks` =
  `025e:f1ab:dmapool_align_512`.
- `scripts/verify-kernel.sh`: **PASSED — 105 OK, 0 WARN, 0 FAIL**
  (`/home/tvtuan/kernel-dev/zen-audit/verify-post-74h-clean.txt`).
- Detailed live audit:
  **pass=110, fail=0** (`/home/tvtuan/kernel-dev/zen-audit/verify-all-adjustments-20261226.txt`),
  including:
  - kernel config: BORE, BBR3 available/default `bbr`, btusb `poll_sync`
    disabled, BTF, sched_ext, NTSYNC, threadirqs, HZ=1000, zstd modules,
    module signing SHA-512
  - host tuning files, live driver params, sysctls, noatime mounts, THP, zram
  - modules/services: `maccel`, `ryzen_smu` 0.1.7 signed, amdgpu, iwlwifi,
    iwlmvm, btusb, nvme, zram; bluetooth, koon-bt-poll-sync, colord active
  - BBR3 live test: selected `bbr3`, looped 64 KiB TCP loopback successfully,
    restored default `bbr` (`reno bbr bbr3 cubic`)
  - Wi-Fi connected (`TC1_1208_5G`, `-60 dBm`, RX 585.0 Mb/s VHT-MCS7 80 MHz
    NSS2, TX 780.0 Mb/s VHT-MCS9)
  - Display: DP-2 connected, VRR 48-144, 8 bpc sRGB, 4-lane HBR2, active
    2560x1440@144, DCC modifier, GNOME variable/scale 1.0
  - Bluetooth: powered, fast-connectable active, `btusb force_poll_sync=N`;
    `FC750RBT` remains paired/trusted but not connected at audit time
    (keyboard is active through its wired USB `FC750R` interface; an explicit
    BT reconnect attempt returned `Host is down`, remote asleep/unavailable,
    not a host/controller fault)
  - no failed system/user units, no kernel Oops/panic,
    `IO_PAGE_FAULT` count = 0
  - Btrfs scrub: **165.74 GiB in 2m04s at 1.34 GiB/s, no errors**;
    `btrfs device stats /` all zero
  - NVMe SMART: **PASSED**, `critical_warning=0`, `media_errors=0`,
    `percentage_used=37%`, `num_err_log_entries=114` unchanged; scrub peak
    temperature 79 °C, cooled to 45 °C at audit end

## Expected noise / notes

- Existing firmware/driver noise remains: HP ACPI/WMI/`hp_bioscfg` errors,
  amdgpu PSP `LOAD_TA` informational error, maccel DKMS module taint, and the
  SfP/WsP HCI LE Coded PHY quirk warning. `ata5: failed to resume link` /
  `SATA link down` is also present on the prior boot (unused SATA port).
- The parallel `maccel-patched` Fedora install recreated the unowned
  `/usr/lib/modules-load.d/maccel.conf` at 16:11 during the kernel build.
  Because it existed when `.74h` was packaged, the current UKI emits the known
  benign early-initramfs `Failed to find module 'maccel'` line, then loads the
  signed DKMS `maccel` module from the real root; mouse acceleration connected
  to both Logitech input devices. The file was left intact because it belongs
  to the other project's active installation; remove it before the next
  kernel/UKI rebuild if a clean initramfs is wanted.

## Logs / backups

- Build/install/cleanup logs: `build-74h.log`, `install-74h.log`,
  `remove-74d.log` under `/home/tvtuan/kernel-dev/zen-audit/`.
- Verification logs: `verify-post-74h-clean.txt`,
  `verify-all-adjustments-20261226.txt`.
- Pre-install boot backup: `/home/tvtuan/koon-74h-backup-20261226/`.
- Previous `.74g` backup/SRPM: `/home/tvtuan/koon-74g-backup-20261225/`.
- `.74f` quarantine backup: `/home/tvtuan/koon-crash-backup-20261224-1025/`.
