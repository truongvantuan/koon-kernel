# Device crash investigation — 2026-12-24

## Summary / current disposition

The HP EliteDesk 405 G6 has an intermittent pre-OS power-on/no-POST/fan-max
condition since 2026-12-15 (see cross-session context below).  Three
experimental `.koon.hp.74f` boots also ended with no graceful shutdown and no
captured kernel panic/Oops trace (2026-12-23 18:39 and 2026-12-24 08:48 /
09:36). The remaining `.74f` boots
after 09:38 ended with normal systemd reboot paths because they were manually
rebooted during mitigation; they are **not** counted as crashes. The `.74e`
kernel has only clean shutdowns in its recorded history.

**Root cause assessment (updated 2026-12-24 ~11:02):** the crashes/resets are
not established as a `.koon.hp.74f` kernel regression and are best explained by
hardware / early-POST power-EC instability plus unsafe diagnostic probing:
- The user's long-standing symptom (since 2026-12-15, tracked in session
  `ses_d8bb...`) is an intermittent **pre-OS** failure: power-on gives fan at
  full speed, no video, no LED blink, and only unplugging AC (or reseating RAM)
  recovers. The CPU is an **AMD engineering sample** unsupported by HP
  firmware, RAM is 2×16 GB with **unknown SPD**, and the **CMOS/RTC battery is
  dead/weak** (RTC resets to 2010 and BIOS settings reset to defaults). The
  machine also showed physical ESD/power-button sensitivity (touching chassis
  while pressing power reproduces failure; plastic works).
- The 2026-12-23 18:39 and 2026-12-24 09:36 crashes directly followed raw
  Super-I/O/EC/HMIF/port-I/O probing from the parallel BIOS/fan session in the
  same boots: ITE Super-I/O config-mode entry on `0x2e/0x2f` (one script also
  failed to properly exit config mode), LDN/register sweeps, custom
  `hpwmi_probe.ko`/`ec_probe.ko`, `/dev/mem` SHM mmap, EC-window dumps, raw
  HMIF writes (`0x3da/0x3d9/0xfa7/0xf02`) that changed 39 HMIF bytes, and SMFI
  mailbox writes on `0x200-0x203`.  The third crash (08:48) had no probes, but
  reset reason on the following boot was `0x00200800` (ACPI power-state
  transition / power cycle), not a CF9 panic reset, consistent with a hard
  hang/power fault rather than a recorded kernel panic.
- To test `.74f` directly, the original `.74f` kernel was booted with
  `nmi_watchdog=1 hardlockup_panic=1 softlockup_panic=1 panic_on_rcu_stall=1`
  and `efi_pstore.pstore_disable=0` (`pstore: Registered efi_pstore as
  persistent store backend`, NMI watchdog enabled).  Under this instrumented
  boot it passed:
  - normal login + `kiri` container startup,
  - 150 s `stress-ng` (16 CPU matrixprod, futex, yield, 8 GB VM flip) with
    0 failures,
  - 60 s heavy compressible `zram1` randrw (34.1M reads / 14.6M writes,
    13.3 GiB/s read, 5.8 GiB/s write, zstd),
  - 60 s cgroup-limited swap stress reaching 3 GB swap (pswpin +832,137,
    pswpout +1,612,336),
  with **zero** kernel warnings, Oops, panic, pstore records, or resets.
- The `.74f` code delta vs stable `.74e` is smaller than initially described:
  BORE 7.0.5 -> 7.1.0r2 is mostly refactoring (the sleep/futex/credit logic
  already existed in 7.0.5; 7.1.0r2 mainly adds `/proc/bore`, tightens
  `DEQUEUE_THROTTLE`/`TASK_RTLOCK_WAIT` handling, and moves one
  `update_curr_eevdf` call).  The larger runtime delta is the Zen backports
  (zram-zcomp-v7 + swap/zswap fixes + ftrace module-enable binary search +
  inactive BBRv3); all exercised paths above were clean on original `.74f`.
- A BORE 7.1.0r2 + BBR3-only variant (Zen `0001`-`0006` removed) was built
  successfully for bisection if needed, but is not needed for the primary
  conclusion.

**Disposition:** keep `.koon.hp.74e` as default and `.koon.hp.74d` as fallback;
keep `.74f` quarantined until a longer soak test, but **do not treat the
earlier resets as proof of a kernel bug**.  First fix the hardware/firmware
causes: replace CR2032 CMOS battery, check power adapter/chassis grounding/
front-panel ESD path, clean/reseat or replace the unknown-SPD DIMMs (single-DIMM
tests), and never run raw Super-I/O/EC/HMIF `/dev/port` probing on this machine.
For panic capture if a reset recurs, boot with `efi_pstore.pstore_disable=0`
(registered successfully) and `nmi_watchdog=1`.

**Mitigation applied:** UEFI boot order was restored to put the stable
`.koon.hp.74e` UKI first, `.koon.hp.74d` second (fallback), and `.koon.hp.74f`
third (experimental, quarantined):

```
BootCurrent: 0005
BootOrder: 0005,0006,0004,0007,0002
Boot0005* ... 7.4.0-59.koon.hp.74e.fc46.x86_64 (UKI)
Boot0006* ... 7.4.0-59.koon.hp.74d.fc46.x86_64 (UKI)
Boot0004* ... 7.4.0-59.koon.hp.74f.fc46.x86_64 (UKI)
```

`uname -r` now reports `7.4.0-59.koon.hp.74e.fc46.x86_64`.
`scripts/verify-kernel.sh` on `.74e`: **PASSED — 82 OK, 0 WARN, 0 FAIL**.

## Crash evidence

`journalctl --list-boots` (2026-12-24; boot numbering shifted after the
firmware reordered entries):

```
Dec 23 16:41:12 - 18:39:17  .74f  UNCLEAN (no shutdown messages; next boot reported corrupted journal)
Dec 24 ~08:46 (RTC fake Nov 5 07:00) - 08:48:01  .74f  UNCLEAN
Dec 24 08:49:39 - 09:36:54  .74f  UNCLEAN
Dec 24 09:38:10 - 09:44:40  .74f  CLEAN reboot (normal systemd-shutdown/Plymouth reboot; mitigation)
Dec 24 09:45:02 - 09:46:48  .74f  CLEAN reboot (normal systemd-shutdown/Plymouth reboot; mitigation)
Dec 24 10:01:04 - 10:05:23  .74e  CLEAN reboot (normal systemd-shutdown/Plymouth reboot)
Dec 24 10:05:44 - running   .74e  current stable boot
```

The three unclean `.74f` boots were each followed by
`systemd-journald: File ... corrupted or uncleanly shut down, renaming and
replacing`.  The `.74e` boots (including Dec 23 12:30-16:40 and the Dec 24
10:01 and 10:05 boots) ended with normal `systemd-shutdown`,
`Reached target reboot.target`, `Plymouth Reboot` and journal stop messages.

The three crashes died at variable uptimes (~118 min, ~1-2 min, ~47 min).
The last logged messages before each crash were ordinary periodic
`systemd-resolved`/`nextdns` lines; there were no:

- kernel panic / Oops / BUG / general protection faults (except harmless
  userspace `ioport_read` segfaults from a diagnostic helper)
- MCE / EDAC / thermal trip / watchdog expiry lines
- `soft lockup` / `rcu stall` / `blocked for more than ...`
- kernel messages after the crash (journal simply stops)
- `pstore` entries (`/sys/fs/pstore` empty)

This is consistent with an abrupt hard freeze/hang/reset rather than a
catchable kernel panic, or a hardware/power fault.

## Difference between working `.74e` and crashing `.74f`

`/boot/config-7.4.0-59.koon.hp.74e.fc46.x86_64` vs `.74f`: the only functional
config delta is BBRv3 (`CONFIG_TCP_CONG_BBR3=y`); default remains `bbr`.
The code deltas introduced in `.74f` are:

1. **BORE 7.1.0r2 (upstream `testing` branch)** instead of BORE 7.0.5.
   This is a large scheduler rewrite vs 7.0.6 (753 vs 569 lines in `bore.c`;
   new futex-wait/sleep-credit logic, yield/reweight changes, `/proc/bore`).
2. **Zen backports** in `patches/zen-kernel/7.4/`:
   - zram-zcomp v7 redesign (separate R/W streams, shared decompression, bounce
     buffer, singleton recompression context)
   - swap/zswap accounting+correctness fixes (`0001`-`0004`)
   - ftrace module-enable binary search (`0005`)
   - BBRv3 (not the active congestion-control default; `0007`)
3. Local build adaptations documented in `patches/zen-kernel/README.md`
   (notably zram 7.4 conflict resolution and zswap 7.4 range API).

Most likely suspects for a no-trace hard hang are the testing BORE 7.1.0r2
scheduler changes and/or the large zram-zcomp-v7 swap-path backport.  BBRv3
was only used in an explicit live test for one loopback connection and the
default remained `bbr`; it is lower probability.

## Secondary hardware findings (not the direct crash cause)

- **CMOS/RTC battery:** boot on 2026-11-05 (after overnight full power-off)
  logged `PM: RTC time: 12:04:31, date: 2010-01-01`; systemd advanced the
  clock to its built-in epoch (2026-11-05), then `chronyd` stepped it forward
  by 4,239,995 seconds to 2026-12-24 08:46:48.  The RTC reads current time
  while AC-powered/NTP-synced.  This indicates a weak/dead coin-cell battery;
  replace the CR2032/CMOS battery and verify BIOS clock after unplugging AC.
  It does not explain the hard hangs, but should be fixed.
- **AMD-Vi NVMe IO_PAGE_FAULT:** e.g. `nvme 0000:05:00.0: AMD-Vi: Event
  logged [IO_PAGE_FAULT domain=0x0003 address=0xb6853000 flags=0x0000]` was
  logged on `.74f` but also repeatedly on stable `.74e` boots on Dec 22-23
  (`address=...`), so it predates `.74f`.  NVMe SMART: media_errors 0,
  num_err_log_entries 114, percentage_used 37%, temperature 38 C; Btrfs
  device stats show 0 write/read/corruption errors.  Keep monitoring; test
  `amd_iommu=off` or NVMe ASPM/firmware only if instability persists.
- **Thermals/power:** at check time CPU ~63 C, GPU ~51 C, NVMe ~39 C, fan
  ~1576 RPM; no thermal trip logs.  Repeated unsafe shutdowns counter on
  NVMe is elevated; ensure reliable power/backups.

## Next troubleshooting steps

1. **Stay on `.koon.hp.74e`** (already default in BootOrder).  Observe for
   several hours/days.  If crashes recur on `.74e`, focus on hardware:
   MemTest86, BIOS update, CMOS battery replacement, reseating RAM/NVMe,
   PSU/AC adapter, and IOMMU/NVMe tests.
2. **If `.74e` remains stable**, bisect the `.74f` regression before
   reinstalling it:
   - Variant A build (`BORE 7.1.0r2 + BBR3`, Zen `0001`-`0006` removed) is
     already built under `~/rpmbuild-7.4-variant-zen-off/RPMS/x86_64/` with
     `~/kernel-dev/zen-audit/variant-74zen-off.log`; install/test only if a
     kernel-specific failure is reproduced with pstore evidence.
   - Original `.74f` passed pstore-armed CPU/futex/zram/swap stress, so focus
     first on hardware/power/CMOS/DIMM root causes above.
   - Keep `nmi_watchdog=0` noted: it reduces crash-trace capture; for a debug
     build remove `nmi_watchdog=0`/enable kdump+pstore to capture hard lockups.
3. Do not re-enable `.74f` as default until the offending patch is isolated
   and verified.

## Follow-up findings (2026-12-24 ~10:35)

### 1. The resets are consistent with automatic panic reboot, and panic traces were being lost

`/proc/sys/kernel/panic_on_oops = 1` and `/proc/sys/kernel/panic = 10` are active on
this host.  Therefore a kernel Oops/panic causes an automatic reset 10 seconds
later through the x86 emergency restart path (`software wrote 0x6 to reset
control register 0xCF9`), matching the firmware reset-reason line seen on the
next boot after crash #1:

```
x86/amd: Previous system reset reason [0x00080800]: software wrote 0x6 to reset control register 0xCF9
```

The reset-reason decoder bits (`arch/x86/kernel/cpu/amd.c`) include:
- bit 0 / bit 9: thermal trip (not set on any crash recovery boot)
- bit 19: software wrote 0x6 to 0xCF9
- bit 21: ACPI power-state transition
- bit 25: hardware watchdog timer expired (not set)

After crash #2 the next boot reported bit 21 (`ACPI power state transition`),
which is a manual power/button recovery rather than a watchdog reset.  After
crash #1 the next boot reported bit 19 (CF9), consistent with the 10-second
panic reboot or a manual reset.  No thermal or hardware-watchdog reset bit has
ever been set.

Because journald only consumes `/dev/kmsg` while userspace runs, the panic text
printed after the Oops is never flushed to `/var/log/journal`.  The kernel has
`CONFIG_PSTORE=y`, `CONFIG_EFI_VARS_PSTORE=y`, but
`CONFIG_EFI_VARS_PSTORE_DEFAULT_DISABLE=y`, and `efi_pstore.pstore_disable=Y`
currently, and `/sys/fs/pstore` is empty.  `CONFIG_RAMOOPS=m` is available too.
For the diagnostic boot, add `efi_pstore.pstore_disable=0` to the kernel
command line (plus `nmi_watchdog=1 hardlockup_panic=1 softlockup_panic=1` to
convert hard-lockups into panics) so the Oops/panic trace is stored in EFI
variables and survives the reset.

### 2. Crash timing vs. hardware probing and normal container startup

Reconstructing sudo commands in the crash boots:
- Crash #1 (Dec 23 18:39, boot 16:41-18:39): 40-50 s before the crash the
  assistant ran custom hardware probes `hpwmi_probe.ko`, `ec_probe.ko`,
  `sio_dump.py`, `sio_ldn_dump.py`, and `io_dump.py` (direct GPIO/Super-I/O/EC
  access).
- Crash #3 (Dec 24 09:36, boot 08:49-09:36): 4 min before the crash the
  assistant ran `read_shm.py`, `/dev/mem` reads, `i2ec_read*`, `ecwin_rw`,
  `fanctl` raw port writes (`0x3da`, `0x3d9`, `0xfa7`, `0xf02`), `ioport_read`,
  `sio_probe`, `sio_dump_ldn`, and `smfi_read`.
- Crash #2 (Dec 24 08:48, boot 08:46:48-08:48:01, the short 73 s boot): **no**
  sudo/hardware probes.  It died about 10 s or less after `kiri` started its
  k3s container and created a veth/bridge interface, while the desktop session
  and `opencode` were starting.

The prior `.74d` boot (Dec 22 12:38-13:50) ran only 43 `ryzen_smu` module
probe commands and ended with a clean shutdown; it did not run the direct
Super-I/O/EC/port-write probes.  Two of three unclean `.74f` boots therefore
had potentially dangerous direct hardware probes immediately before failure,
so the probe correlation remains a competing explanation to a `.74f` kernel
regression.  The probe-free crash #2 keeps a kernel regression (or a hardware
fault triggered by a normal container/desktop workload) alive.

### 3. `.74f` build deconstruction

Verified from the installed binaries/configs:
- `.74e` extracted vmlinux has BORE `7.0.5` symbols (`effective_prio_bore`,
  `restart_burst_bore`); `.74f` has BORE `7.1.0` symbols (`bore_prio`,
  `bore_seq_*`, `bore_sleep`) and `/proc/bore` code.
- Config diff `.74e` -> `.74f` is only `CONFIG_TCP_CONG_BBR3=y`,
  `# CONFIG_DEFAULT_BBR3 is not set`, and `CONFIG_BUILD_SALT`.
- BORE 7.0.5 -> 7.1.0r2 source delta is much smaller than first thought:
  7.0.5 -> 7.0.6 only tightened `dequeue_task_fair` sleep handling
  (`DEQUEUE_THROTTLE`, `TASK_RTLOCK_WAIT`) and dropped `reset_task_bore()` in
  `switched_to_fair`; 7.0.6 -> 7.1.0r2 is mainly a rename/refactor, adds
  `/proc/bore` (never read; mode 0400), and unconditionally runs
  `update_curr_eevdf()` when the current entity is dequeued.
- The dominant new runtime code in `.74f` is therefore the Zen backports:
  zram-zcomp-v7 (`0006`) plus swap/zswap fixes, ftrace module-enable speedup, and BBR3.

### 4. Bisection build in progress

Built a variant with **BORE 7.1.0r2 + BBR3 only**, removing Zen patches
`0001-0006` (swap/zswap accounting, ftrace module-enable speedup,
zram-zcomp-v7).  It reuses `.koon.hp.74f` buildid and the identical config so
ccache hits unchanged `.74f` objects.  Artifacts/logs:
`~/koon-variant-output-74zen-off/`, `~/rpmbuild-7.4-variant-zen-off/`,
`~/kernel-dev/zen-audit/variant-74zen-off.log`.  Original `.74f` UKI, vmlinuz,
initramfs, config, SRPM and RPMs were backed up to
`~/koon-crash-backup-20261224-1025/`.

Interpretation:
- If this BORE+BBR3-only variant crashes identically -> culprit is in BORE
  7.1.0r2 (tiny dequeue/switch delta) or inactive BBR3 code, not Zen backports.
- If it stays stable -> culprit is one of Zen patches `0001-0006`; next build
  will restore `0001-0005` and remove only zram `0006` to isolate it.

Still pending: boot and test the variant with EFI pstore + NMI watchdog enabled
and keep `.74e` first in BootOrder as automatic fallback.


### 5. Cross-session context from `ses_d8bb165ebffeEtd7Vidv5GA286` (HP BIOS / fan / no-POST history)

The other OpenCode session (`ses_d8bb...`, “HP BIOS update without Windows”) contains
the pre-existing hardware symptom history:
- Since 2026-12-15 the user reported intermittent **pre-OS boot failures**: pressing
  power yields **fan at full speed, no video, no LED blink**; only unplugging AC
  (sometimes reseating RAM) restores boot. On 2026-12-17 the user reported that
  touching the metal chassis while pressing the power button reproduces the
  failure, while pressing with plastic works — pointing to ESD/grounding/power
  button/EC sequencing rather than Linux.
- Platform caveats: CPU is an **AMD engineering sample**
  `100-000000149-40_40/30_Y` (Renoir ES, microcode `0x0860010F`) unsupported by
  HP firmware; memory is **2×16 GB with unknown SPD** (`[0xF785]`); `amdgpu`
  logs `psp gfx command LOAD_TA(0x1) failed response 0x7` every boot.
- The **CMOS/RTC battery is weak/dead**: RTC resets to 2010 after AC removal,
  BIOS settings reset to defaults (user observed this on 2026-12-24), and
  `Clear BIOS Passwords on RTC Battery Removal` is enabled. A CR2032 replacement
  is required before attributing BIOS-setting resets to software.
- The **fan-max** seen after the Dec 24 reboot was deliberately produced by the
  other session: it set `Increase Idle Fan Speed(%)` to `100` (then `0`) to test
  the HP `hp-bioscfg` interface; it is not a crash symptom. At 10:19–10:21 the
  other session restored BIOS “best” settings and set fan 60%; that script's
  delayed `systemctl reboot` caused the clean reboot at 10:19:51 that restarted
  this session (not a crash). Current BIOS state is documented in
  `docs/bios-config-2026-12-24.md`.
- The other session's own post-mortem of the 2026-12-23/24 crashes identifies
  **direct Super-I/O / EC / `/dev/port` probing** done in that session at
  18:30-18:38 and 09:13-09:32 (SIO config mode entry on `0x2e/0x2f`, ITE
  LDN probing, `ec_read` via `ec_probe.ko`, `hpwmi_probe.ko`, `sensors-detect`,
  and raw `hp-bioscfg` fan writes) as the riskiest operations immediately
  preceding crashes #1 and #3.  Those probes are the strongest competing root
  cause to the `.74f` kernel regression, especially because crash #2 had no
  probes and the machine has a documented pre-OS power/EC/ESD fault history.

Consequently the `.74f` quarantine and bisection are still useful to rule out a
kernel regression, but **the balance of evidence no longer points to `.74f` as
the sole root cause**: the crashes coincide with hardware probes and a known
intermittent power/EC/POST + dead-CMOS/ESD fault on an ES-CPU/unknown-SPD board.
The variant boot with EFI pstore + NMI watchdog remains the decisive test for
whether any kernel Oops/panic exists; if it is clean while the physical fault
recurs or can be provoked, the root cause is hardware/firmware/probing.


## Completed diagnostic boot on original `.74f` (2026-12-24 10:52–11:04)

- Boot entry `0008` (`Koon 74f diag pstore`) booted the original `.74f` UKI
  with cmdline `... nmi_watchdog=1 efi_pstore.pstore_disable=0`; `BootOrder`
  was kept `0005,0006,0004,0007,0002` (`.74e` first).
- Logs confirmed: `NMI watchdog: Enabled. Permanently consumes one hw-PMU
  counter.`, `pstore: Using crash dump compression: deflate`,
  `pstore: Registered efi_pstore as persistent store backend`, and
  `efi_pstore/parameters/pstore_disable = N`. `panic_on_oops=1`, `panic=10`,
  `hardlockup_panic=1`, `softlockup_panic=1`, `panic_on_rcu_stall=1` were
  active after sysctl applied.
- The same `kiri` container startup completed normally at 10:52:06–10:52:12.
- `stress-ng` 150 s (16 CPU `matrixprod`, futex, yield, 2×VM flip; 26
  stressors) passed with **0 failed**.
- Temporary `/dev/zram1` 60 s fio compressible randrw (`0x41424344` pattern,
  zstd, 8 jobs × iodepth 32, 128 MiB): 34,176,900 reads / 14,643,786 writes,
  13.3 GiB/s read, 5.8 GiB/s write; no errors; device removed cleanly.
- Cgroup-limited swap stress (`MemoryHigh=1G`, `MemoryMax=1536M`,
  `MemorySwapMax=4G`, 1×VM 4 GiB flip, 60 s): service succeeded; `pswpin`
  increased from 122 to 834,259 (+834,137) and `pswpout` from 843 to
  1,623,179 (+1,622,336) — ~3 GiB real zram swap traffic through the patched
  swap/zram paths.
- `pstore` and `/var/lib/systemd/pstore` remained empty; no `dump-type*` EFI
  variables; no kernel warnings/Oops/panic/lockup/stall/error in `journalctl -k`
  other than the pre-existing benign BIOS/ACPI/AMD-Vi/amdgpu messages.
- Uptime at final check: 12 min on original `.74f`; no reset/crash.
- Cleanup completed: original `.74f` UKI was not modified; diagnostic Boot0008
  was deleted; temporary `99-crash-debug.conf`, `99-crash-test-watchdog.conf`
  and `koon-boot-marker.service` were removed; `RuntimeWatchdogUSec` restored
  to 0; `.koon.hp.74e` booted cleanly at 11:05 (`BootCurrent 0005`,
  `BootOrder 0005,0006,0004,0007,0002`) and `scripts/verify-kernel.sh` PASSED
  (no kernel oops/panic, all drivers/services OK).  Variant A artifacts remain
  under `~/rpmbuild-7.4-variant-zen-off/RPMS/x86_64/` and
  `~/koon-variant-output-74zen-off/`.


## Additional read-only hardware evidence (2026-12-24 ~11:08)

- **DIMM identification (`dmidecode -t memory`):** two 16 GiB DDR4-3200
  **single-rank** SO-DIMMs (`Rank: 1`), part number **`J642GU44J2320NL`**,
  manufacturer reported as `Unknown - [0xF785]` (bank 6, module ID `0xF7`),
  configured 1.2 V / 3200 MT/s.  These are not HP-qualified/recognized modules;
  the earlier “dual-rank” assumption was wrong.  Both slots (`DIMM1` channel A
  and `DIMM3` channel B) report the same part.
- **HP EFI audit/diagnostic variables:** `HpBiosAuditLog` contains ~40 binary
  event records; many records are dated **2010-01-01** (further RTC/CMOS loss
  evidence), with a few records dated 2025/2026.  `SysDiagsBiosData2010` only
  contains `20230511`; no decoded POST-error log is present.  `FirmwareUpdate`
  lists prior update components (USB-C controller front, System BIOS, HP
  System Firmware) with `BiosUpdateCmdSts=0x0d00` / `FwUpdateCmdSts=4`;
  no evidence of a pending capsule causing repeated POST.
- **AMD-Vi NVMe faults are load-related and also occur on stable `.74e`:**
  recurring `nvme 0000:05:00.0: AMD-Vi: Event logged [IO_PAGE_FAULT
  domain=0x0003 ...]` appears intermittently at boot and **40 times during the
  30-minute `.74e` kernel build** on 10:20–10:51 boot (and ~38 on an earlier
  `.74e` build boot).  That build completed with Btrfs stats clean, NVMe SMART
  `media_errors=0`, `num_err_log_entries=114`, no MCE/EDAC uncorrected errors,
  and PCIe ASPM disabled; the NVMe link is 8 GT/s x4 (platform PCIe 3.0 limit).
  This is a secondary NVMe/IOMMU quirk, not a pre-OS POST cause; if I/O
  instability recurs, test NVMe firmware or `amd_iommu=off` separately.
- **BIOS current state after cleanup:** `.koon.hp.74e` booted at 11:05 with
  `BootCurrent 0005`, `BootOrder 0005,0006,0004,0007,0002`, all BIOS best
  settings + fan 60% persisted, `verify-kernel.sh` PASSED, CPU/fan at idle
  ~45 °C / ~2405 RPM.  Debug sysctl/watchdog/marker overrides and diagnostic
  Boot0008 were removed; RuntimeWatchdogUSec restored to 0.


## Max-all stress test on stable `.74e` (2026-12-24 12:24–12:34)

Ran `stress-ng --all -1 --maximize --aggressive --timeout 180s --metrics-brief`
inside a protected transient cgroup (`MemoryHigh=16G`, `MemoryMax=20G`,
`MemorySwapMax=8G`, `TasksMax=8192`; non-root user; temp path on NVMe;
temporary 2-minute SP5100 hardware watchdog active during test).

Result:
- Service ran **9m 51.8s**, consuming **2h 19m 38s CPU time** and peaking at
  **20 GiB memory + 7.9 GiB swap** before being terminated by the cgroup OOM
  killer (`result=oom-kill`, main PID killed status 9). No other failed units;
  shell/OpenCode remained responsive throughout.
- Host peak from 5-second monitor: **Tctl 74.5°C max**, `edge` ~63°C max,
  NVMe ~49°C, fan ~2409–2421 RPM (no thermal trip; CPU cooled to ~66°C
  immediately after service termination). Host memory reached ~30.2/31.4 GiB
  and zram swap ~7.9 GiB.
- Zram swap traffic: `pswpin` 203 -> 630,108; `pswpout` 435 -> 4,065,883
  (~2.4 GiB read / ~15.5 GiB written at 4 KiB pages) with no error.
- Kernel log: no Oops/panic/MCE/EDAC/thermal/lockup/RCU-stall; only the
  expected `stress-ng-cap` deprecated-v2 capability warning. No EFI pstore
  dumps. `systemctl --failed`: none.
- NVMe SMART unchanged: media_errors 0, num_err_log_entries 114, power cycles,
  unsafe_shutdowns 1119, percentage_used 37%; temp 47°C.
- Cleanup complete: stress-ng processes gone, temp dir empty, temporary
  `99-stress-watchdog.conf` removed, `RuntimeWatchdogUSec` back to 0.
- Logs: `~/kernel-dev/zen-audit/stress-max-all-74e.log`,
  `~/kernel-dev/zen-audit/stress-max-all-monitor.log`.

This is a clean bill of health for CPU/RAM/zram/swap/scheduler/kernel
subsystems under extreme mixed load on `.74e`; the service OOM-kill was the
intentional 20 GiB cgroup safety limit, not a host failure.

## Artifacts/logs

- `/boot/config-7.4.0-59.koon.hp.74e.fc46.x86_64`
- `/boot/config-7.4.0-59.koon.hp.74f.fc46.x86_64`
- `journalctl --list-boots`, `journalctl -b -1/-2/-3`
- `~/kernel-dev/zen-audit/` build logs and baseline SRPM
- `patches/zen-kernel/README.md`, `docs/zen-kernel-audit-2026-12-23.md`
