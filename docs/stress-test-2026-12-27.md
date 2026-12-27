# System stress and health verification — 2026-12-27

Target: `7.4.0-59.koon.hp.74i.fc46.x86_64` (BORE 7.1.0r2, HP EliteDesk 405 G6,
BIOS S27 02.24.01, 2×16 GB unknown-SPD DDR4-3200, Renoir ES CPU, Solidigm P41
Plus NVMe, Btrfs root, zram zstd swap).

This repeats the 2026-12-24 `.koon.hp.74e` stress suite on the BORE 7.1.0r2
`.74i` kernel. Session `20:35:38–20:58:08 +07:00`. A temporary 2-minute
SP5100 TCO hardware watchdog (`RuntimeWatchdogUSec=2min`) was active during
the max-all and per-class runs; it was removed and restored to `0` after each
phase and at session end. BORE remained active throughout
(`kernel.sched_bore=1`, `/proc/bore` header `# bore 7.1.0 enabled=1 offset=24
scale=1536 smoothness=1`).

## 1. Maximum all-stressor run (20:35:40–20:47:59)

Command run as `tvtuan` inside a protected transient cgroup:

```bash
systemd-run --wait --collect --unit=koon-maxall \
  -p User=tvtuan -p Group=tvtuan \
  -p MemoryHigh=16G -p MemoryMax=20G -p MemorySwapMax=8G -p TasksMax=8192 \
  /usr/bin/stress-ng --all -1 --maximize --aggressive --timeout 180s \
  --metrics-brief --temp-path /home/tvtuan/stress-ng-tmp \
  --vm-bytes 16G --hdd-bytes 512M --fallocate-bytes 1G
```

Result:

- Ran **12m 19.6s**, consuming **3h 2m 27.7s CPU time**; memory peak
  **16.7 GiB RAM + 7.9 GiB swap**.
- Ended with `result=oom-kill`: at 20:47:58 `systemd-oomd` killed
  `koon-maxall.service` after `/system.slice` memory pressure reached
  **81.14% > 80% for >20s with reclaim activity** (top candidate
  `koon-maxall.service`, 514 processes killed, main process status
  `9/KILL`). This was the configured safety guard (`MemoryHigh=16G` /
  `MemoryMax=20G` / `MemorySwapMax=8G`), not a host failure.
- Host stayed responsive; no other failed units and no leftover `stress-ng`
  processes after termination.
- Monitor maxima: **Tctl 73.1°C**, GPU edge 61.0°C, NVMe Composite 50.9°C,
  fan 2799–2839 RPM, max 1-min load average 7576.78, host used memory
  26087/31381 MiB, swap 8191/8191 MiB.
- Swap traffic: `pswpin` 50 → 1,030,134; `pswpout` 467 → 3,987,486
  (≈3.9 GiB read / ≈15.2 GiB written at 4 KiB pages).
- After max-all: host used memory 5236 MiB, zram swap 7.5 MiB; `sched_bore=1`
  and `/proc/bore` still live; SMART unchanged (`media_errors=0`,
  `num_err_log_entries=114`, `unsafe_shutdowns=1119`, `percentage_used=37%`).
- No kernel Oops, panic, MCE/EDAC, thermal trip, lockup, RCU stall, or pstore
  record.

Logs: `~/kernel-dev/zen-audit/stress-max-all-74i.log`,
`stress-max-all-monitor-74i.log`, `stress-max-all-74i-post.log`.

## 2. Per-class kernel subsystem suite (20:48:08–20:54:57)

Ran every major stress-ng class separately, each with `--all 1 --timeout 20s`
inside a cgroup (`MemoryHigh=12G`, `MemoryMax=16G`, `MemorySwapMax=6G`,
`TasksMax=4096`) with the temporary hardware watchdog active. Service result:
success, runtime **6m 48.4s**, CPU time **1h 17m 30.5s**, memory peak 12 GiB
+ 2.1 GiB swap.

| class | passed | skipped | failed | notes |
|---|---:|---:|---:|---|
| cpu | 83 | 11 | 0 | all CPU/vector/instruction methods |
| cpu-cache | 45 | 0 | 0 | cacheline, LLC, membarrier, prefetch, etc. |
| compute | 31 | 6 | 0 | math/hash/crypto/compress |
| fp | 20 | 2 | 0 | floating-point/double/math |
| integer | 9 | 3 | 0 | bitops/hash/vector |
| ipc | 15 | 1 | 0 | futex, sem, shm, pipe, msg, socket |
| io | 9 | 1 | 0 | aio, io-uring, hdd, readahead, sync-file |
| filesystem | 55 | 5 | 0 | 55 FS/syscall stressors (see note) |
| memory | 61 | 1 | 0 | vm/mmap/malloc/mlock/rmap/stack/tlb |
| network | 14 | 9 | 0 | udp/tcp/sctp/epoll/sock/sockmany |
| os | 230 | 43 | 1 | `spawn` EAGAIN under contention |
| pipe | 8 | 0 | 0 | pipe/splice/tee/sendfile |
| scheduler | 43 | 2 | 1 | `spawn` EAGAIN under contention |
| search | 11 | 0 | 0 | tree/hash/bsearch/lsearch |
| signal | 25 | 0 | 0 | all signal/raise/stop/trap paths |
| sort | 8 | 0 | 0 | all sort algorithms |
| tlb | 2 | 0 | 0 | TLB shootdown/NUMA |
| vector | 6 | 0 | 0 | SIMD vector operations |
| vm | 39 | 6 | 1 | `readpages` failed under contention |
| interrupt | 16 | 0 | 0 | timers, nanosleep, timerfd, itimer, fault |

Totals: **730 passed, 90 skipped, 3 failed across 20 classes**.
The 90 skips are unavailable libraries/privileged stressors (no
libacl/GMP/MPFR, non-root lacks CAP_SYS_ADMIN/CAP_NET_RAW/CAP_BPF/etc., and a
few no-resource cases such as `rofs` which has no read-only test mount).
The three failures were resource-contention cases:
- `spawn`: `posix_spawn` returned `EAGAIN` under concurrent `os` and
  `scheduler` class load;
- `readpages`: failed during the concurrent `vm` class (cgroup pids limit and
  memory pressure);
- `kvm` logged a transient `KVM_RUN errno=11 (EAGAIN)` during `os` class but
  was counted as passed; `workload` was skipped due to message-queue limits
  (`errno=28`).

**Isolated reruns:** `spawn`, `readpages`, `kvm`, and `vm-rw` each passed 15 s
with **0 failures** immediately afterward, confirming the class-suite failures
were concurrency/resource-limit effects rather than kernel defects.

Monitor maxima during class suite: **Tctl 79.5°C**, GPU edge 60.0°C, NVMe
Composite 59.9°C, fan 2790–2839 RPM, max 1-min load average 1002.98, host
used memory 18724 MiB, swap 1840 MiB. After class suite:
`pswpin=1,312,802`, `pswpout=4,924,334`; `sched_bore=1` and `/proc/bore`
still live; no failed units or leftover stress processes.

Notes:
- The `filesystem` class's stress-ng exit status was 3 because of its
  `rofs` warning (`aborted early, no system resources`), while all 55 runnable
  filesystem stressors passed and `failed: 0`.
- One non-fatal kernel timekeeping warning occurred at 20:51:54 during the
  `os` class: `NOHZ tick-stop error: local softirq work is pending, handler
  #200!!!` (`pr_warn` from `kernel/time/tick-sched.c:report_idle_softirq()`,
  which prevents stopping the idle tick). It was not an Oops/panic/lockup/RCU
  stall, did not recur, and is the only occurrence in the journal. The
  `systemd-coredump` entries during `os`/`signal` are expected intentional
  crashes/signals from stressors (`seccomp`, `bad-address`, `sigabrt`,
  `vm-segv`, etc.).

Logs: `~/kernel-dev/zen-audit/stress-class-suite-74i.log`,
`stress-class-suite-monitor-74i.log`, `stress-class-suite-74i-systemd.log`,
`stress-isolated-reruns-74i.log`.

## 3. Storage / filesystem verification (20:55:07–20:58:08)

- **Btrfs scrub** on `/dev/nvme0n1p3` (167.91 GiB): finished in **2m 22s**
  at **1.18 GiB/s**, **Error summary: no errors found**.
- `btrfs device stats /`: `write_io_errs 0`, `read_io_errs 0`,
  `flush_io_errs 0`, `corruption_errs 0`, `generation_errs 0`.
- **NVMe short self-test**: submitted 20:57:29, completed 20:58:08 with
  `Operation Result: 0`, `Self Test Code: 1` at POH `0x1b3c` (previous result
  `0x1b17` moved to `Result[1]`).
- **NVMe SMART** after stress: `critical_warning=0`, `media_errors=0`,
  `num_err_log_entries=114` unchanged, `unsafe_shutdowns=1119` unchanged,
  `percentage_used=37%`, `power_on_hours=6972`, warning/critical
  temperature time 0. Temperature reached 63°C after the scrub (baseline
  48°C), well below the 82.8°C composite high threshold.
- No `IO_PAGE_FAULT` events in the current boot during the stress session.

Log: `~/kernel-dev/zen-audit/btrfs-scrub-nvme-selftest-74i.log`.

## 4. Post-stress verification and cleanup

- `scripts/verify-kernel.sh`: **PASSED — 98 OK, 7 WARN, 0 FAIL**
  (`verify-post-74i-stress.txt`). All 7 warnings were display/DRM checks
  because the monitor had entered DPMS idle (`card0-DP-2 status=disconnected
  enabled=disabled` after the 5-minute GNOME idle timeout); the clean
  boot-time check in
  [kernel-74i-build-install-verification-2026-12-27.md](kernel-74i-build-install-verification-2026-12-27.md)
  was 105 OK / 0 WARN / 0 FAIL.
- Cleanup completed: `/home/tvtuan/stress-ng-tmp` empty, temporary
  `99-stress-watchdog.conf` removed, `RuntimeWatchdogUSec=0`, no failed units,
  no leftover `stress-ng` processes, `/sys/fs/pstore` and
  `/var/lib/systemd/pstore` empty, no `dump-type*` EFI variables.
- BORE checks after stress: `kernel.sched_bore=1`, `/proc/bore` readable as
  root with the 7.1.0 header, `bore_prio`/`bore_sleep` runtime intact.

## Conclusion

The complete `.koon.hp.74i` stress battery — max-all mixed load with heavy
zram swap, all 20 stress-ng classes including scheduler/futex/IPC/signals/VM,
Btrfs scrub, and NVMe self-test — completed without a kernel Oops, panic,
MCE/EDAC error, thermal trip, lockup, RCU stall, or filesystem/SSD error.
The max-all run ended only via the configured `systemd-oomd` memory-pressure
guard, and the three class-suite failures (`spawn` ×2, `readpages`) passed in
isolated reruns as resource-contention artifacts. The sole kernel diagnostic
was one non-fatal NOHZ idle-tick `pr_warn` during OS-class stress, with no
recurrence or crash. NVMe SMART counters and Btrfs stats remained clean, and
BORE 7.1.0r2 stayed active throughout.

## Logs / scripts

- Session/baseline/final: `~/kernel-dev/zen-audit/stress-74i-session.log`,
  `stress-74i-baseline.log`, `stress-74i-final.log`.
- Max-all: `stress-max-all-74i.log`, `stress-max-all-monitor-74i.log`,
  `stress-max-all-74i-post.log`.
- Class suite: `stress-class-suite-74i.log`,
  `stress-class-suite-monitor-74i.log`, `stress-class-suite-74i-systemd.log`,
  `stress-class-suite-74i-post.log`, `stress-isolated-reruns-74i.log`.
- Storage: `btrfs-scrub-nvme-selftest-74i.log`.
- Post-stress verify: `verify-post-74i-stress.txt`.
- Host-side stress scripts: `~/kernel-dev/zen-audit/run-full-stress-74i.sh`,
  `monitor-stress.sh`, `run-class-suite-74i.sh`.
