# Kernel `.koon.hp.74j` build, install, and boot verification — 2026-12-28

Implements the `.koon.hp.74j` slimming profile on the verified 7.4.0-59 /
BORE 7.1.0r2 baseline, installs it alongside three fallbacks, and verifies the
booted kernel on the HP EliteDesk 405 G6.

## Changes in `.koon.hp.74j`

- Build defaults updated to `KOON_BUILDID=.koon.hp.74j` (`scripts/build-7.4.sh`).
- `configs/koon-overrides-7.4.config` slimming profile:
  - `CONFIG_NR_CPUS=64`, `# CONFIG_MAXSMP is not set` (previously `NR_CPUS=8192`
    with `MAXSMP=y` and `CPUMASK_OFFSTACK=y`); resulting range 2–512, no
    off-stack cpumasks.
  - `# CONFIG_KUNIT is not set` plus 155 enabled KUnit test symbols explicitly
    disabled (so Fedora's strict config checks see the exact olddefconfig
    result).
  - `# CONFIG_RUST is not set` plus Rust helper/test symbols disabled (no Rust
    driver is used on this host).
  - `CONFIG_KFENCE_SAMPLE_INTERVAL=0` (KFENCE compiled for diagnostics but no
    sampling by default).
- `scripts/build-rpm.sh` now asserts `CONFIG_NR_CPUS=64`,
  `# CONFIG_MAXSMP is not set`, `# CONFIG_KUNIT is not set`,
  `# CONFIG_RUST is not set`, and `CONFIG_KFENCE_SAMPLE_INTERVAL=0` in the
  built `kernel-core` config.
- `scripts/verify-kernel.sh` fixed DRM debugfs resolution: the connector's
  `device` symlink resolves to `<pci-bdf>/drm/cardN`, so the BDF is now taken
  two directories up instead of using the final path component.
- BORE remains **7.1.0r2** (exact upstream testing patch, SHA-256
  `53bda10613adc73789baa056f4de18c34ce48b0e24388afc737e0bc420ce9e7c`);
  Fedora base remains `31d20d1` (7.4.0-59); all patches and the `ryzen_smu`
  bundle are unchanged.

## Build

- Command: `JOBS=16 ./scripts/build-7.4.sh`
- Started 2026-12-28 19:59:04 +07:00; all 14 RPMs (12 non-debuginfo) written
  20:56–20:58; log `/home/tvtuan/kernel-dev/zen-audit/build-74j.log`.
- Note: the background wrapper hit its 1-hour timeout at 20:59 during final
  post-steps (before writing the optional END/exit marker); the kernel and all
  RPMs completed successfully. Config assertions were re-run manually against
  `kernel-core-...74j` and all passed. The build log contains
  `koon-kmods: 1 modules signed with the kernel's module key (sha512)`.
  `build-74j.exit` was not created because of the wrapper timeout.
- Artifacts: SRPM
  `output-7.4/kernel-7.4.0-59.koon.hp.74j.fc46.src.rpm` (165 MiB) and 12
  non-debuginfo RPMs under `~/rpmbuild-7.4/RPMS/x86_64/`.
- Slimming result: `kernel-modules-internal` went from **220 modules /
  11 MiB RPM** (`.74i`) to **18 modules / 898 KiB RPM** (`.74j`).
- Built config verified in RPM: `BUILD_SALT="7.4.0-59.koon.hp.74j.fc46.x86_64"`,
  `CONFIG_SCHED_BORE=y`, `CONFIG_MIN_BASE_SLICE_NS=2000000`,
  `CONFIG_SCHED_CLASS_EXT=y`, `CONFIG_DEBUG_INFO_BTF=y`, `CONFIG_NTSYNC=y`,
  `CONFIG_TCP_CONG_BBR3=y`, `CONFIG_DEFAULT_TCP_CONG="bbr"`,
  `CONFIG_BT_HCIBTUSB_POLL_SYNC` unset, `CONFIG_MODULE_SIG_SHA512=y`,
  `CONFIG_NR_CPUS=64`, `CONFIG_MAXSMP` unset, `CONFIG_KUNIT` unset,
  `CONFIG_RUST` unset, `CONFIG_KFENCE_SAMPLE_INTERVAL=0`.

## Install

- Pre-install backup: `/home/tvtuan/koon-74j-backup-20261228/` (`cmdline`,
  `efibootmgr`, `efi-linux-list`, `loader-entries`, `config-74g/74h/74i`,
  `fstab`).
- ESP is 599 MiB total with 113 MiB per UKI; before install it had 128 MiB
  free. `.koon.hp.74e` (oldest kernel, already superseded by verified `.74i`)
  was removed to free its 113 MiB UKI (`/home/tvtuan/kernel-dev/zen-audit/remove-74e.log`).
- Installed 12 non-debuginfo `.74j` RPMs with
  `dnf install -y --setopt=installonly_limit=4`; log
  `/home/tvtuan/kernel-dev/zen-audit/install-74j.log`, exit 0.
- DKMS rebuilt and signed `maccel` 0.6.0 for `.74j`; `ryzen_smu` 0.1.7 present
  at `extra/koon/`.
- New UKI: `/boot/efi/EFI/Linux/e0a68009983647e49dd9e6ed998fab61-7.4.0-59.koon.hp.74j.fc46.x86_64.efi`
  (Boot0005). `grubby --default-kernel` points to `.74j`; BLS entry includes
  `nvme.quirks=025e:f1ab:dmapool_align_512`.
- UEFI BootOrder set to `0005,0004,0000,0003,0007,0002`:
  `.74j`, `.74i`, `.74h`, `.74g`, Fedora shim, USB.
- Btrfs historical `read_io_errs 1` from the 13:22–13:34 NVMe timeout event
  was reset with `btrfs device stats -z /` at 21:02 after the clean scrub and
  NVMe self-test documented in
  [nvme-timeout-incident-2026-12-28.md](nvme-timeout-incident-2026-12-28.md)
  (`btrfs-stats-reset-20261228.log`).

## Boot verification

- Running kernel: `7.4.0-59.koon.hp.74j.fc46.x86_64`, built
  `Mon Dec 28 20:07:25 +07 2026`; booted 21:02:35.
- Boot entry: `BootCurrent: 0005`; `BootNext` cleared; order
  `0005,0004,0000,0003,0007,0002`.
- Cmdline: `threadirqs` (built-in) + `root=UUID=... rootflags=subvol=root ro
  rhgb quiet nmi_watchdog=0 nvme.quirks=025e:f1ab:dmapool_align_512`.
- CPU possible/online: `0-15` (NR_CPUS=64 kernel; 16 threads online).
- Config live: `CONFIG_NR_CPUS=64`, `MAXSMP` unset, `KUNIT` unset, `RUST`
  unset, `CONFIG_KFENCE_SAMPLE_INTERVAL=0`, `CONFIG_SCHED_BORE=y`,
  `CONFIG_MIN_BASE_SLICE_NS=2000000`, `CONFIG_SCHED_CLASS_EXT=y`,
  `CONFIG_TCP_CONG_BBR3=y`, default BBR, btusb poll_sync unset.
- BORE active: `sched_bore=1`, kernel log
  `BORE CPU Scheduler modification 7.1.0 by Masahito Suzuki`, `/proc/bore`
  header `# bore 7.1.0 enabled=1 offset=24 scale=1536 smoothness=1`.
- Modules: `ryzen_smu` 0.1.7 and `maccel` 0.6.0 loaded and signed SHA-512;
  `ryzen_smu` signed with Fedora kernel key, `maccel` DKMS key (expected OOT
  taint 12288 — only maccel's OOT+unsigned bits). No failed system units.
- NVMe `dmapool_align_512` quirk active; no `IO_PAGE_FAULT` in boot journal.
- `scripts/verify-kernel.sh`: **PASSED — 98 OK, 0 WARN, 0 FAIL**
  (`verify-post-74j-clean.txt`); at that moment the monitor was DPMS-off
  (`Display DP-2 idle ... active-mode checks skipped`), so the display debug
  checks were skipped; the DRM debugfs BDF lookup fix was verified against
  `/sys/kernel/debug/dri/0000:06:00.0` (DP-2 debugfs nodes present).
- Quick 60 s `stress-ng` CPU/futex/yield (16 CPU matrixprod, 8 futex, 8 yield):
  **32 passed, 0 failed**, exit 0 (`stress-74j-quick.log`).
- Btrfs device stats all zero; NVMe SMART `critical_warning=0`,
  `media_errors=0`, temperature 46 °C, `num_err_log_entries=349` unchanged,
  `unsafe_shutdowns=1119`, `percentage_used=37%`.
- No Oops/panic/lockup/RCU stall/MCE/thermal error; pstore and
  `/var/lib/systemd/pstore` empty. Existing benign firmware/ACPI/amdgpu
  messages unchanged.

## Follow-up (2026-12-29): old-kernel rotation

The 2026-12-29 system-report audit found ESP at 79% (472/599 MiB) with four
7.4 kernels (`.74g/.74h/.74i/.74j`) installed while DNF's default
`installonly_limit` is 3. The oldest `.74g` package set was removed
(`/home/tvtuan/kernel-dev/zen-audit/remove-74g-20261229.log`), restoring the
intended 3-kernel set (`.74j` default, `.74i`/`.74h` fallbacks), freeing 113
MiB of ESP (now 359/599 MiB, 60%), and leaving UEFI BootOrder
`0005,0004,0000,0007,0002`. `verify-kernel.sh` then passed **105 OK / 0 WARN /
0 FAIL**. Details:
[system-report-audit-2026-12-29.md](system-report-audit-2026-12-29.md).

## Logs

- Build: `~/kernel-dev/zen-audit/build-74j.log`
- Install/remove: `install-74j.log`, `remove-74e.log`
- Verification: `verify-post-74j-clean.txt`, `stress-74j-quick.log`,
  `btrfs-stats-reset-20261228.log`
- NVMe follow-up: `nvme-incident-scrub-selftest-20261228.log`,
  [nvme-timeout-incident-2026-12-28.md](nvme-timeout-incident-2026-12-28.md)
- Pre-install backup: `/home/tvtuan/koon-74j-backup-20261228/`
