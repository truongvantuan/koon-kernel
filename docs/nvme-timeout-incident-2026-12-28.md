# NVMe timeout and Btrfs read-error incident — 2026-12-28

Running kernel: `7.4.0-59.koon.hp.74i.fc46.x86_64` (BORE 7.1.0r2).
Host: HP EliteDesk 405 G6, Solidigm P41 Plus 512 GB (`025e:f1ab`,
firmware `11117005`, serial `BTEH32230SJD512F`), Btrfs root on
`/dev/nvme0n1p3`.

Found while running the post-review `scripts/verify-kernel.sh` check on
2026-12-28 around 19:32 +07:00:

```text
FAIL Btrfs reports device errors: [/dev/nvme0n1p3].read_io_errs 1
```

## Evidence

Current boot started 2026-12-28 09:04:52. Kernel log shows nine
`nvme nvme0: ... timeout, reset controller` events between 13:22:52 and
13:34:39 local time:

- 13:22:52.971 — first timeout: `I/O tag 0 ... opcode 0x1 (WRITE) QID 1
  timeout, reset controller`; many following read aborts and
  `nvme0n1: I/O Cmd(0x2) ... I/O Error (sct 0x3 / sc 0x71)`.
- 13:23:59.449 — second reset.
- 13:27:39.173, 13:28:42.022 — further resets.
- 13:34:39.725–13:34:39.799 — five resets in quick succession; after that no
  further NVMe errors through 19:33.
- Kernel log includes `systemd-udevd: nvme0: Worker ... taking a long time`
  and `kiri` guest-agent timeouts during the same window.
- At 13:34:39 kernel logged `BTRFS error (device nvme0n1p3): bdev
  /dev/nvme0n1p3 errs: wr 0, rd 1, flush 0, corrupt 0, gen 0`.

Current state (19:33 +07:00):

- `btrfs device stats /`: `write_io_errs 0`, `read_io_errs 1`,
  `flush_io_errs 0`, `corruption_errs 0`, `generation_errs 0`.
- `nvme smart-log /dev/nvme0`: `critical_warning 0`, temperature 44 °C,
  `percentage_used 37%`, `media_errors 0`, `num_err_log_entries 349`
  (was 114 on 2026-12-27, so +235 from this event), `unsafe_shutdowns 1119`,
  `power_on_hours 6985`, `power_cycles 4199`; warning/critical temperature
  time 0.
- `nvme error-log /dev/nvme0`: no nonzero error_count entries were parsed
  from the current ring, so the device log itself did not retain additional
  endpoint status details.
- Previous Btrfs scrub (2026-12-27 20:55): clean, 167.91 GiB, 0 errors,
  2m22s. Previous NVMe short self-test (2026-12-27 20:57): passed at POH
  `0x1b3c`.
- APST is enabled (`nvme get-feature -f 0x0c`: APSTE enabled, idle 100 ms →
  PS4); `nvme.quirks=025e:f1ab:dmapool_align_512` is active in `/proc/cmdline`
  and `/sys/class/nvme/nvme0/quirks`. No PCIe AER/IOMMU/page-fault entries in
  the current boot.

## Assessment

This is a new, storage-critical event distinct from the earlier AMD-Vi
`IO_PAGE_FAULT` issue that the P41 Plus dmapool quirk addressed. The drive
stopped completing I/O (including a write) for the 30-second timeout window
and the controller was reset nine times; Btrfs recorded one recovered read
error. SMART still reports media_errors 0 and critical_warning 0, and the
device has been quiet since 13:34, but `read_io_errs 1` and the 235 additional
error-log entries need follow-up. Possible causes to separate: drive
firmware/QLC power-state or APST hang, heavy concurrent VM/desktop I/O
(`kiri` activity was present), PCIe/power/thermal/connector fault, or a
kernel/NVMe path regression on this 7.4 build.

## Follow-up diagnostics (2026-12-28 19:34–19:37)

- **Btrfs scrub** (`btrfs scrub start -Bd /`): **finished, no errors**
  (193.66 GiB, 2m29s, 1.30 GiB/s, `status: 0`). `btrfs device stats` still
  shows the single historical `read_io_errs 1` (counters were not reset).
- **NVMe short self-test**: submitted 19:36:48, completed 19:37:25 with
  `Operation Result: 0`, `Self Test Code: 1`, POH `0x1b4a`; no media errors.
- SMART after diagnostics: `critical_warning 0`, `media_errors 0`,
  `num_err_log_entries 349` (unchanged), temperature peaked at 60 °C during
  the scrub, no new kernel NVMe/Btrfs errors after 13:34.
- Full output: `~/kernel-dev/zen-audit/nvme-incident-scrub-selftest-20261228.log`.

The scrub and self-test confirm the filesystem data and drive media are
currently intact; the timeout/reset root cause is still unresolved (firmware,
APST/power management, workload, or hardware), so the remaining follow-ups
below stay relevant. After these clean results, the historical Btrfs counter
was reset with `btrfs device stats -z /` at 21:02 on 2026-12-28 to keep new
error detection meaningful (`btrfs-stats-reset-20261228.log`).

## Recommended next steps

1. **Verify data now:** run a fresh Btrfs scrub (`btrfs scrub start -Bd /`)
   and an NVMe short self-test (`nvme device-self-test /dev/nvme0 -s 1`).
   Do **not** clear `btrfs device stats` (`btrfs device stats -z`) until a
   clean scrub and backup confirm health.
2. **Check firmware:** query `fwupdmgr get-devices`/`get-updates` or the
   Solidigm tool for a newer P41 Plus firmware than `11117005`; back up first.
3. **APST isolation if it recurs:** `APST` was kept enabled after the
   2026-12-20 benchmark because of a ~93 µs PS4 wake cost, not because of any
   stability requirement. Test `nvme_core.default_ps_max_latency_us=0` on the
   kernel cmdline (and BLS/UKI load options) under the same I/O workload.
4. **Kernel/boot comparison:** if timeouts recur, boot the installed
   `.koon.hp.74h` fallback under comparable load and check whether the same
   NVMe resets appear. This isolates the `.74i` change set from hardware.
5. **Hardware hygiene:** confirm M.2 seating, airflow/temperature (currently
   modest), power/PSU stability, and make sure backups are current; the host
   already has known pre-OS hardware/CMOS/ESD history documented in
   [crash-investigation-2026-12-24.md](crash-investigation-2026-12-24.md).
6. Re-run `sudo ./scripts/verify-kernel.sh` after the scrub/self-test; it now
   reports the exact nonzero Btrfs device-stat line if errors remain.

Logs/evidence to retain: `journalctl -b -k --since '2026-12-28 13:20:00'`,
`nvme smart-log /dev/nvme0`, `nvme error-log /dev/nvme0`,
`btrfs device stats /`, and the output of the scrub/self-test run.
