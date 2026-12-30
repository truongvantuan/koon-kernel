# System report audit — 2026-12-30

Verified the latest system report produced by OpenCode session
`ses_d5494c44effeyPiwcD5y9t5qup`:

- Report file: `/home/tvtuan/device-os-log-analysis-2026-12-30.md`
- Audit time: 2026-12-30 15:44–15:55 +07
- Running kernel: `7.4.0-59.koon.hp.74j.fc46.x86_64`
- Current boot: `791cad0f…` (started 12:27; the report was taken on the
  earlier `791cad0f` boot at 11:12)

The report's findings match live state. Two new actionable items were
confirmed and fixed (DRM panic-screen config, KVM MSR reporting); storage
monitoring from the previous audit was already active and a fresh scrub was
run to confirm health.

## Verification of key claims

| Report claim | Verification result |
|---|---|
| NVMe SMART unchanged: `num_err_log_entries=349`, `media_errors=0`, `critical_warning=0`, 37% used, 1119 unsafe shutdowns | **Confirmed** at 15:48: entries 349, media 0, critical 0, 37%, unsafe 1119, power_cycles 4202 |
| Btrfs device stats clean | **Confirmed**: all five counters zero |
| `CONFIG_DRM_PANIC_SCREEN="qr_code"` unsupported, falls back to `user` | **Confirmed** in `/boot/config` and `dmesg`; root cause is `DRM_PANIC_SCREEN_QR_CODE` depending on `RUST`, which `.74j` disables |
| KVM `ignore_msrs=1 report_ignored_msrs=0` unsupported warning | **Confirmed** in `/etc/modprobe.d/kvm-macos.conf`; `ignore_msrs=1` is required by the macOS guest (`OSX-KVM` scripts), so keep it and enable reporting |
| Storage health/scrub timers | **Active**: daily health ran 07:12 clean (baseline 349), weekly scrub next scheduled Sun 03:43; report's "no scrub since Dec 28" was accurate before this audit |
| No new NVMe/Btrfs/`IO_PAGE_FAULT` or crash since Dec 28 | **Confirmed**: current-boot journal has none; no failed system/user units |
| High I/O PSI from macOS QEMU guest | **Confirmed as workload** during the report window; QEMU not running at audit time |
| 3 kernels (`.74h/.74i/.74j`), ESP 60%, `/boot` 38% | **Confirmed** |
| `verify-kernel.sh` | Re-run: **PASSED — 112 OK, 0 WARN, 0 FAIL** |

## Actions applied

1. **DRM panic-screen config fixed for the next build**:
   - `configs/koon-overrides-7.4.config`: set `CONFIG_DRM_PANIC_SCREEN="user"`
     (with `CONFIG_RUST` off, the QR-code screen is unavailable; the runtime
     already fell back to `user`, so this only removes the boot warning).
   - `scripts/build-rpm.sh`: assert `CONFIG_DRM_PANIC_SCREEN="user"` in the
     built `kernel-core` config so a future rebuild cannot regress it.
2. **KVM MSR warning fixed without breaking the macOS guest**:
   - `/etc/modprobe.d/kvm-macos.conf` changed to
     `options kvm ignore_msrs=1 report_ignored_msrs=1` (backup:
     `kvm-macos.conf.bak-20261230`), and the live parameter was set to `Y`.
   - The unsupported-configuration warning stops; ignored MSR accesses are
     now reported so guest issues stay visible. Note: the upstream copy at
     `/home/tvtuan/Github/macos-font-rendering/OSX-KVM/kvm.conf` still has
     `report_ignored_msrs=0` and should be updated if reused.
3. **Storage health check enhanced**:
   - `files/storage-health/koon-storage-health.sh` now also flags
     `IO_PAGE_FAULT` in the current boot (the AMD-Vi fault signature seen with
     the NVMe quirk issue), alongside NVMe timeout/reset and Btrfs errors.
   - Updated script installed to `/usr/local/libexec/koon-storage-health.sh`;
     manual root run passed (Btrfs clean, SMART 349 baseline, no error lines).
4. **Fresh Btrfs scrub run via the timer's service unit**:
   - `systemctl start koon-btrfs-scrub.service` completed successfully
     (264.14 GiB, 3m24s, 1.29 GiB/s, **no errors**), validating the oneshot
     unit. SMART/Btrfs counters unchanged; NVMe self-test remains the clean
     2026-12-28 run.

## Remaining items (not changed)

- **NVMe incident root cause** still open (no recurrence in ~21 h of `.74j`
  use). Keep the daily health timer baseline check; if a reset/timeout
  recurs, test `nvme_core.default_ps_max_latency_us=0` under comparable load
  and regenerate the UKI.
- **I/O pressure from the macOS QEMU VM** is workload-driven; if desktop
  responsiveness matters while it runs, throttle its I/O/CPU or move the
  guest image to another drive.
- **Security posture** (SELinux disabled, Secure Boot off, firewalld
  `1025-65535/tcp|udp` on Wi-Fi, LAN dev listeners) remains an explicit
  policy decision.
- **Low-priority observations**: IDEA shutdown timeout / zram exit-code
  noise, one `gsd-smartcard` segfault on Dec 29, `maccel` early initramfs
  "Failed to find module" (module loads later; unsigned OOT taint), and
  `watchdog did not stop` on shutdown (`sp5100_tco` loaded; systemd runtime
  watchdog is 0). No functional fault; left unchanged.
