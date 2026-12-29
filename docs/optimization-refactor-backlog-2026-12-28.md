# Optimization and refactor backlog — 2026-12-28

Synthesis of the recent audits and benchmarks into a ranked list of
additional optimization and refactoring work. Sources reviewed:

- [kernel-74i-adjustments-review-2026-12-28.md](kernel-74i-adjustments-review-2026-12-28.md)
  (full `.74i` build + host tuning review and findings F1–F12)
- [upstream-update-audit-2026-12-28.md](upstream-update-audit-2026-12-28.md)
  and [upstream-update-audit-2026-12-26.md](upstream-update-audit-2026-12-26.md)
  (pins: kernel 7.4.0-59, BORE 7.1.0r2, Zen 7.4 branches, Fedora rawhide)
- [optimization-roadmap.md](optimization-roadmap.md) (2026-12-20 deferred items)
- [zen-kernel-audit-2026-12-23.md](zen-kernel-audit-2026-12-23.md)
- [host-tuning-benchmarks-2026-12-20.md](host-tuning-benchmarks-2026-12-20.md)
- [sched-ext-vs-bore-benchmark.md](sched-ext-vs-bore-benchmark.md)
- [wifi-bluetooth-driver-analysis-2026-12-25.md](wifi-bluetooth-driver-analysis-2026-12-25.md)
- [monitor-display-analysis-2026-12-25.md](monitor-display-analysis-2026-12-25.md)
- [nvme-timeout-incident-2026-12-28.md](nvme-timeout-incident-2026-12-28.md)
  (new storage event found during this pass)

No kernel rebuild, installed package, boot entry, or sysctl was changed in
this pass. The two host-script refactors below were implemented and tested.

## Implemented refactors (this pass)

1. **Shared build helper** — added `scripts/lib/koon-common.sh` with the
   duplicated `log`/`die` helpers and the duplicated ccache auto-enable block
   used by `build-rpm.sh` and `kernel-dev-7.4.sh`. `build-7.4.sh` and
   `build-srpm.sh` now source the same helper. `KOON_CCACHE` modes, mask,
   `NOHASHDIR`, `SLOPPINESS`, and strict `KOON_CCACHE=1` behavior are
   unchanged (unit-tested `auto` and `0`; shellcheck clean).
2. **`verify-kernel.sh` display/host hardening** —
   - DPMS-off/standby now reports `Display DP-2 idle (DPMS off; active-mode
     checks skipped)` instead of 7 misleading display warnings. While the
     monitor is asleep the script now reports clean display state rather than
     treating DPMS as a failure.
   - The DRM debugfs directory is derived from the connector's PCI BDF
     (`/sys/class/drm/card*-DP-2/device`) instead of hardcoded
     `0000:06:00.0`.
   - GNOME `monitors.xml` home selection uses `SUDO_USER` / `HOME` instead of
     hardcoded `/home/tvtuan`, and Wi-Fi checks discover the interface from
     `iw dev` instead of hardcoding `wlp3s0`.
   - Btrfs failures now print the exact nonzero device-stat line(s), making
     `read_io_errs 1` actionable instead of a bare failure.

## P0 — Storage reliability (new, investigate before further tuning)

The Dec 28 audit run found **9 NVMe controller resets / timeouts between
13:22:52 and 13:34:39** on the running `.74i` boot, with
`num_err_log_entries 114 → 349` and Btrfs `read_io_errs = 1`. Full evidence
and recommendations: [nvme-timeout-incident-2026-12-28.md](nvme-timeout-incident-2026-12-28.md).
Actions to take before any further performance experiments:

- Btrfs scrub (193.66 GiB) and NVMe short self-test were re-run at 19:34–19:37
  and both passed with no errors; after documenting the event, `btrfs device
  stats -z /` reset the historical `read_io_errs 1` counter at 21:02 so future
  errors are detected cleanly (`btrfs-stats-reset-20261228.log`).
- Check Solidigm P41 Plus firmware (`11117005`) and update if a newer release
  exists through `fwupdmgr`/vendor tooling.
- A/B test APST disabled (`nvme_core.default_ps_max_latency_us=0` on cmdline)
  if resets recur under I/O load; the 2026-12-20 decision to keep APST enabled
  assumed a 93 µs idle wake penalty, not 30 s command timeouts.
- If resets continue after firmware/APST isolation, compare next boot on the
  installed `.74h` fallback; verify seating, power, and controller/NVMe
  temperature. Keep backups current.

## P1 — Implemented in `.koon.hp.74j` (2026-12-28)

The slimming build was implemented, built, installed, booted, and verified
without waiting for a 7.4.y/Fedora trigger (see
[kernel-74j-build-install-verification-2026-12-28.md](kernel-74j-build-install-verification-2026-12-28.md)):

1. **Config footprint slimming — implemented**:
   - `CONFIG_NR_CPUS=64`, `# CONFIG_MAXSMP is not set`, no off-stack cpumasks
     (range 2–512); `/sys/devices/system/cpu/possible` is `0-15`.
   - KUnit and all 155 enabled KUnit test module symbols disabled;
     `kernel-modules-internal` dropped from 220 modules/11 MiB RPM to 18
     modules/898 KiB RPM.
   - Rust disabled (`# CONFIG_RUST is not set`) with its helper/test symbols;
     no Rust-backed feature is used on this host.
   - `CONFIG_KFENCE_SAMPLE_INTERVAL=0` (compiled for diagnostics, no sampling
     by default).
   - All hardware/BTF/sched_ext/signing assertions preserved and verified in
     the booted kernel (`verify-kernel.sh` PASSED).
2. **Runtime-debug overhead trim** (remaining, measure first):
   - `KFENCE` sampling is now off by default (`sample_interval=0`).
     `SCHEDSTATS`/`LATENCYTOP`/`DEBUG_LIST`/`RCU_TRACE` remain for
     diagnostics; only disable in a labeled test build after
     `cyclictest`/`perf` comparison.
3. **BORE runtime tuning with data**:
   - Install upstream `borestat` (root TTY) and capture `/proc/bore` burst
     distribution under compile/game/audio load before touching
     `sched_burst_penalty_scale/offset`, `smoothness`, `cache_lifetime`, or
     `inherit_type`. Current values are all upstream defaults.
4. **Timer slack 0 (Zen-sauce) A/B**:
   - Measure sub-50 µs timer precision with `cyclictest`/PipeWire xrun count
     against current slack before carrying the patch; not integrated today.

## P2 — Host runtime A/B experiments (no kernel rebuild)

1. **Network sysctl matrix** (currently BBR + fq, Wi-Fi CAM, U-APSD off):
   - Candidate batch: `net.core.netdev_max_backlog=5000`, `rmem_max/wmem_max`
     16/32 MB, `tcp_autocorking=0`, `tcp_notsent_lowat=131072`,
     `tcp_slow_start_after_idle=0`, `tcp_fastopen=3`, `busy_poll=50`.
   - Measure with `iperf3` over the 8265 Wi-Fi link and ping/jitter before
     adopting; do not apply blindly. Keep BBR/fq and Bluetooth coexistence.
2. **IRQ / scheduler latency**:
   - Current state is clean (41 IRQ threads FIFO-50, zero xruns in 256-frame
     PipeWire, stress-ng pass). Only pursue IRQ affinity/priority separation
     if `cyclictest` or frame-time spikes show a problem.
3. **CPU power/profile alternative**:
   - Optional `tuned` profile A/B lowering `min_perf_pct` / EPP
     `balance_performance` to quantify idle heat/power vs latency. No
     cpuidle states exist (`cpuidle driver: none`), so BIOS/firmware is the
     bigger lever.
4. **`maccel` decision**:
   - Keep the DKMS module (mouse acceleration) or remove it to drop the
     unsigned OOT taint/DKMS rebuild work. The taint is from `maccel`
     (bits 12+13), not `ryzen_smu` (signed with kernel key).

## P3 — Maintenance automation

- **Implemented (2026-12-29):** `koon-storage-health.timer` daily checks Btrfs
  error counters, NVMe SMART (`critical_warning`, `media_errors`,
  `num_err_log_entries` baseline), and current-boot NVMe/Btrfs error lines;
  `koon-btrfs-scrub.timer` runs a weekly low-priority scrub. Installed by
  `scripts/apply-host-tuning.sh` and verified by `scripts/verify-kernel.sh`
  (currently 107 OK / 0 WARN / 0 FAIL).
- **Still open:** decide whether `nvme_core.default_ps_max_latency_us=0`
  should be added to `/etc/kernel/cmdline` and UKI load options, or kept as a
  test-only kernel argument if resets recur.

## Explicitly rejected / do not adopt

Keep the decisions from [optimization-roadmap.md](optimization-roadmap.md) and
[zen-kernel-audit-2026-12-23.md](zen-kernel-audit-2026-12-23.md):
O3 + `znver2` (GCC 16 BTF/sched_ext breakage), `_debugdisable`/
`_ftracedisable`, PRJC (conflicts with BORE), MGLRU-fg-v4 (needs 7.4 rebase),
zswap-contention-v4/zswap-over-zram, Kyber/BFQ default, ACS override, VHBA,
userns sysctl weakening, `mitigations=off`, global `iommu=pt`/IOMMU disable,
and blind network tuning without measurement.

## Still-open code refactor ideas (lower priority)

- `apply-host-tuning.sh` is a 396-line monolithic installer; split into
  per-subsystem functions with a `--check` (dry-run) mode so it can verify
  host drift without rewriting files.
- `build-rpm.sh` duplicates config assertions already expressed in
  `configs/koon-overrides-7.4.config`; generate or share the required-line
  list to reduce drift (keep BTF/sched_ext/signing assertions explicit).
- `verify-kernel.sh` remains a single-host acceptance test by design (hardcoded
  monitor/GNOME profile); a `--profile`/env switch could separate generic
  desktop checks from HP 405 G6 checks.
- Add shellcheck + `bash -n` as a CI check for `scripts/*.sh` and
  `scripts/lib/*.sh`.
