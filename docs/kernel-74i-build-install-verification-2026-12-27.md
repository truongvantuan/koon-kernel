# Kernel `.koon.hp.74i` build, install, and boot verification — 2026-12-27

Integrates upstream **BORE 7.1.0r2 (testing)** into the verified Linux 7.4
kernel profile and verifies the rebuilt kernel on the HP EliteDesk 405 G6.
Keeps `.koon.hp.74h`, `.koon.hp.74g`, and `.koon.hp.74e` as installed
fallbacks. The earlier `.koon.hp.74f` build remains removed/quarantined and is
not reinstalled; its crash investigation is documented in
[crash-investigation-2026-12-24.md](crash-investigation-2026-12-24.md).

## BORE 7.1.0r2 integration

- `scripts/build-7.4.sh` now defaults to `KOON_BUILDID=.koon.hp.74i` and
  `KOON_BORE_VERSION=7.1.0r2` (set `KOON_BORE_VERSION=7.0.6` for the upstream
  stable patch).
- The build selected the exact upstream testing patch:
  `bore/patches/testing/0001-linux7.4-rc7-bore-7.1.0r2.patch`
  (SHA-256 `53bda10613adc73789baa056f4de18c34ce48b0e24388afc737e0bc420ce9e7c`,
  BORE repository commit `09d41733c49a`).
- The built `koon-bore.patch` matches that upstream file byte-for-byte.
- `scripts/verify-kernel.sh` now detects the amdgpu DP-2 connector across
  `card[0-9]*-DP-2` instead of assuming `card1-DP-2` (amdgpu enumerated as
  `card0` on this boot).

No other kernel configuration change was introduced: the `.74h` → `.74i`
`/boot/config` diff contains only the version header and `CONFIG_BUILD_SALT`.

## Build

Command:

```sh
JOBS=16 ./scripts/build-7.4.sh
```

Build inputs (unchanged from `.74h` except BORE):

- Fedora Linux 7.4.0-59, pinned commit `31d20d1a1e0ddceee8aafa6519821a9fc486b746`
- **BORE 7.1.0r2** (upstream testing patch)
- `KOON_CPU=znver2`, `KOON_O3=0`
- Linux-tkg 7.4 patches `0001`-`0003`
- Zen kernel 7.4 backports `0001`-`0007` (including the 2026-12-26 sync)
- NVMe P41 Plus quirk patch
- `ryzen_smu` 0.1.7 with native-sysfs locking patch
- `configs/koon-overrides-7.4.config` unchanged

Result: exit code `0`, `START 2026-12-27T19:36:30+07:00`,
`END 2026-12-27T20:06:36+07:00`. Log:
`/home/tvtuan/kernel-dev/zen-audit/build-74i.log`.

Artifacts:

- SRPM: `output-7.4/kernel-7.4.0-59.koon.hp.74i.fc46.src.rpm` (165 MiB)
- 14 RPMs under `~/rpmbuild-7.4/RPMS/x86_64/` (12 non-debuginfo + debuginfo +
  debuginfo-common)
- Build assertions passed: BTF, sched_ext, BORE, `threadirqs`, HP drivers,
  zstd modules, and btusb `poll_sync` disabled.
- SRPM inspection confirmed `Patch1000: koon-bore.patch` contains the
  7.1.0r2 patch.

## Install

Pre-install backup of boot metadata and previous configs:
`/home/tvtuan/koon-74i-backup-20261227/` (`cmdline.before`,
`efibootmgr.before`, `efi-linux-list.before`, `loader-entries.before`,
`config-74e.before`, `config-74g.before`, `config-74h.before`).

- Installed 12 non-debuginfo `.74i` RPMs with
  `dnf install -y --setopt=installonly_limit=4`:
  `/home/tvtuan/kernel-dev/zen-audit/install-74i.log`.
- Posttrans created `/boot/vmlinuz-7.4.0-59.koon.hp.74i.fc46.x86_64`,
  initramfs, BLS entry, and UKI
  `/boot/efi/EFI/Linux/e0a68009983647e49dd9e6ed998fab61-7.4.0-59.koon.hp.74i.fc46.x86_64.efi`
  (new UKI boot entry `Boot0004`).
- `grubby --default-kernel` =
  `/boot/vmlinuz-7.4.0-59.koon.hp.74i.fc46.x86_64`; the BLS entry includes
  `nvme.quirks=025e:f1ab:dmapool_align_512`.
- DKMS rebuilt and signed `maccel` 0.6.0.1 for `.74i`; `ryzen_smu.ko.zst` is
  present under `extra/koon/`. Both modules load and report `sha512`.
- Final installed kernel set: `.74e`, `.74g`, `.74h`, `.74i` (default).
- Set UEFI `BootOrder` to `0004,0000,0003,0005,0007,0002` and `BootNext=0004`,
  then rebooted with `systemctl reboot --no-block`.

## Boot verification

- Running kernel: `7.4.0-59.koon.hp.74i.fc46.x86_64`
  (`#1 SMP PREEMPT_DYNAMIC Sun Dec 27 19:40:19 +07 2026`).
- `efibootmgr`: `BootCurrent: 0004`; `BootNext` cleared after boot;
  `BootOrder: 0004,0000,0003,0005,0007,0002`.
- Cmdline matches the verified profile: `threadirqs`, `rootflags=subvol=root`,
  `nmi_watchdog=0`, `nvme.quirks=025e:f1ab:dmapool_align_512`.
- BORE 7.1.0r2 is active:
  - kernel log: `BORE CPU Scheduler modification 7.1.0 by Masahito Suzuki`
  - `/proc/sys/kernel/sched_bore = 1`
  - `/proc/bore` exists (root-only `0400`) with header
    `# bore 7.1.0 enabled=1 offset=24 scale=1536 smoothness=1`
  - live symbols include `bore_prio`, `bore_sleep`, and `bore_seq_*`
- `scripts/verify-kernel.sh` (run with root access for DRM debugfs): **PASSED
  — 105 OK, 0 WARN, 0 FAIL**
  (`/home/tvtuan/kernel-dev/zen-audit/verify-post-74i-clean.txt`).
- NVMe `dmapool_align_512` quirk active; `ryzen_smu` 0.1.7 and `maccel`
  loaded and signed with SHA-512; amd-pstate performance/EPP performance,
  boost enabled, idle ~4.09 GHz.
- No failed system units, no kernel Oops/panic, pstore empty.
- Btrfs device stats all zero; Btrfs scrub of 167.90 GiB finished in 2m06s at
  1.33 GiB/s with no errors.
- NVMe SMART: overall **PASSED**, `critical_warning=0`, `media_errors=0`,
  `percentage_used=37%`, `num_err_log_entries=114` (unchanged).

## Extra validation

- BBR3 live test: selected `bbr3`, transferred 64 KiB over loopback
  successfully, then restored default `bbr`
  (`reno bbr bbr3 cubic`).
- 60 s `stress-ng` with 16 CPU `matrixprod`, 8 futex, and 8 yield workers:
  all 32 stressors passed, 0 failed, exit code 0.
- Post-stress kernel log: no Oops, BUG, kernel panic, lockup, or RCU stall.
  `/proc/bore` remained readable and `kernel.sched_bore=1`.
- Log: `/home/tvtuan/kernel-dev/zen-audit/verify-74i-extra.log`.

## Full post-boot stress suite

The same stress battery run on `.koon.hp.74e` on 2026-12-24 was repeated on
`.74i` later the same day (20:35–20:58): max-all mixed load inside a
cgroup with temporary SP5100 hardware watchdog, all 20 stress-ng classes,
Btrfs scrub (167.91 GiB, no errors), and NVMe short self-test (passed at
POH `0x1b3c`). Result: no Oops/panic/MCE/thermal trip/lockup/RCU stall,
SMART counters unchanged, BORE stayed active (`sched_bore=1`, `/proc/bore`
readable), and all three class-suite contention failures (`spawn` ×2,
`readpages`) passed in isolated reruns. One non-fatal NOHZ idle-tick
`pr_warn` occurred once during the OS class. Full details and logs:
[docs/stress-test-2026-12-27.md](stress-test-2026-12-27.md).

## Expected noise / notes

- Existing firmware/driver noise remains: HP ACPI/WMI/`hp_bioscfg` errors,
  amdgpu PSP `LOAD_TA` informational error, maccel DKMS module taint, SfP/WsP
  HCI LE Coded PHY quirk warning, `ata5`/`ata6` unused-port link messages, and
  the known benign early-initramfs `Failed to find module 'maccel'` caused by
  the unowned `/usr/lib/modules-load.d/maccel.conf` from the parallel
  maccel-patched installation. The real signed DKMS `maccel` module loads
  afterward and attaches to both Logitech input devices.
- `.74f` remains removed and was not modified. `.74i` is a fresh build and does
  not reuse `.74f` artifacts.

## Logs / backups

- Build/install logs: `build-74i.log`, `install-74i.log` under
  `/home/tvtuan/kernel-dev/zen-audit/`.
- Verification logs: `verify-post-74i-clean.txt`, `verify-74i-extra.log`.
- Pre-install boot backup: `/home/tvtuan/koon-74i-backup-20261227/`.
- `.74f` quarantine backup: `/home/tvtuan/koon-crash-backup-20261224-1025/`.
