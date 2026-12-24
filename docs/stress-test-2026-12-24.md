# System stress and health verification — 2026-12-24

Target: `7.4.0-59.koon.hp.74e.fc46.x86_64` on HP EliteDesk 405 G6
(BIOS S27 02.24.01, fan floor 60%, 2×16 GB unknown-SPD DDR4-3200,
Renoir ES CPU, Solidigm P41 Plus NVMe, Btrfs root, zram zstd swap).

## 1. Maximum all-stressor run (12:24–12:34)

Command run as `tvtuan` inside a protected transient cgroup
(`MemoryHigh=16G`, `MemoryMax=20G`, `MemorySwapMax=8G`, `TasksMax=8192`,
temp path `/home/tvtuan/stress-ng-tmp`, temporary 2-minute SP5100 hardware
watchdog):

```bash
stress-ng --all -1 --maximize --aggressive --timeout 180s --metrics-brief \
  --temp-path /home/tvtuan/stress-ng-tmp \
  --vm-bytes 16G --hdd-bytes 512M --fallocate-bytes 1G
```

Result:
- Ran **9m 51.8s**, **2h 19m 38s CPU time**; peak cgroup **20 GiB RAM +
  7.9 GiB swap**.
- Ended via **cgroup OOM kill** of `koon-maxall.service` at the configured
  20 GiB safety limit (`result=oom-kill`); rest of the host stayed responsive
  and no other service failed.
- Monitor maxima: **Tctl 76.9°C**, GPU edge 66.0°C, NVMe 49.9°C, fan
  ~2409–2421 RPM, max 1-min load average 7555.38 (extreme all-stressor load).
- Swap traffic: `pswpin 203 → 630,108`, `pswpout 435 → 4,065,883`
  (~2.4 GiB read / ~15.5 GiB written at 4 KiB pages).
- No kernel Oops, panic, MCE/EDAC error, thermal trip, lockup, RCU stall, or
  pstore record. Only `stress-ng-cap` deprecated v2 capability warnings.
- NVMe SMART unchanged (`media_errors=0`, `num_err_log_entries=114`,
  `percentage_used=37%`, `unsafe_shutdowns=1119`).
- Cleanup complete: temp files removed, watchdog config removed and runtime
  watchdog restored to 0, no stress processes left.

Logs: `~/kernel-dev/zen-audit/stress-max-all-74e.log`,
`~/kernel-dev/zen-audit/stress-max-all-monitor.log`.

## 2. Per-class kernel subsystem suite (12:46–12:53)

Ran every major stress-ng class separately, each with `--all 1 --timeout 20s`
inside a cgroup (`MemoryHigh=12G`, `MemoryMax=16G`, `MemorySwapMax=6G`,
`TasksMax=4096`) and temporary watchdog:

| class | passed | skipped | failed | notes |
|---|---:|---:|---:|---|
| cpu | 83 | 11 | 0 | all CPU/vector/instruction methods |
| cpu-cache | 45 | 0 | 0 | cacheline, LLC, membarrier, prefetch, etc. |
| compute | 31 | 6 | 0 | math/hash/crypto/compress |
| fp | 20 | 2 | 0 | floating-point/double/math |
| integer | 9 | 3 | 0 | bitops/hash/vector |
| ipc | 14 | 2 | 0 | futex, sem, shm, pipe, msg, socket |
| io | 9 | 1 | 0 | aio, io-uring, hdd, readahead, sync-file |
| filesystem | 55 | 5 | 0 | 55 FS/syscall stressors |
| memory | 61 | 1 | 0 | vm/mmap/malloc/mlock/rmap/stack/tlb |
| network | 14 | 9 | 0 | udp/tcp/sctp/epoll/sock/sockmany |
| os | 231 | 43 | 0 | syscalls, signals, fork/exec, namespaces, files |
| pipe | 8 | 0 | 0 | pipe/splice/tee/sendfile |
| scheduler | 41 | 4 | 1 | `spawn` failed under extreme contention only |
| search | 11 | 0 | 0 | tree/hash/bsearch/lsearch |
| signal | 25 | 0 | 0 | all signal/raise/stop/trap paths |
| sort | 8 | 0 | 0 | all sort algorithms |
| tlb | 2 | 0 | 0 | TLB shootdown/NUMA |
| vector | 6 | 0 | 0 | SIMD vector operations |
| vm | 39 | 6 | 1 | `readpages` failed under contention only |
| interrupt | 16 | 0 | 0 | timers, nanosleep, timerfd, itimer, fault |

Totals: **728 passed, 93 skipped, 2 failed across 20 classes**.
The 93 skips are unavailable libraries/privileged stressors
(e.g., no libacl/GMP/MPFR, non-root lacks CAP_SYS_ADMIN/CAP_NET_RAW/CAP_BPF/etc.
and `cyclic/softlockup/workload` need privileges). The two failures were
resource-contention cases:
- `spawn`: `posix_spawn` returned `EAGAIN` under concurrent all-stressor load;
- `readpages`: failed in concurrent VM class;
- also `kvm: KVM_RUN errno=11 EAGAIN` and `vm-rw: Broken pipe` appeared as
  transient stressor errors during the OS class.

**Isolated reruns:** `readpages`, `kvm`, `spawn`, and `vm-rw` each passed
15 s with **0 failures** immediately afterward, confirming these were
concurrency/resource-limit effects rather than kernel defects.

Monitor maxima during class suite: **Tctl 71.9°C**, GPU edge 59.0°C,
NVMe 54.9°C, host memory ~19.4 GiB, no kernel errors/warnings.
Post-suite `systemctl --failed`: none; no EFI pstore dumps.

Logs: `~/kernel-dev/zen-audit/stress-class-suite-74e.log`,
`~/kernel-dev/zen-audit/stress-class-suite-monitor.log`.

## 3. Storage / filesystem verification (12:54–12:58)

- **Btrfs scrub** on `/dev/nvme0n1p3` (142.68 GiB): finished in **1m46s**
  at **1.35 GiB/s**, **Error summary: no errors found**.
- `btrfs device stats /`: `write_io_errs 0`, `read_io_errs 0`,
  `flush_io_errs 0`, `corruption_errs 0`, `generation_errs 0`.
- **NVMe short self-test** submitted and completed: `Current operation 0`,
  `Current Completion 0%`, latest result `Operation Result 0` / short-test
  code 1 at POH `0x1b17` (success).
- NVMe SMART after all stress: temperature 51°C, `media_errors 0`,
  `num_err_log_entries 114` unchanged, `percentage_used 37%`,
  `unsafe_shutdowns 1119` unchanged, no warning/critical temperature time.
- One known secondary `NVMe AMD-Vi IO_PAGE_FAULT` event occurred at 12:52:51
  during I/O-heavy class stress (same recurring quirk documented in
  `crash-investigation-2026-12-24.md`); no I/O or Btrfs errors followed.

Log: `~/kernel-dev/zen-audit/btrfs-scrub-nvme-selftest-74e.log`.

## Conclusion

All software/kernel subsystems exercised here are healthy on `.koon.hp.74e`:
CPU/FP/vector/cache, memory including heavy zram swap, scheduler/IPC/signals,
20-class syscall/filesystem/network/IO paths, Btrfs scrub, and NVMe self-test.
The remaining observed issues are:
1. the known **pre-OS hardware/CMOS/power-EC failure** (cannot be tested by OS
   stress; still requires CR2032 replacement, DIMM/power/grounding checks), and
2. the secondary **NVMe AMD-Vi IO_PAGE_FAULT** quirk under I/O load, with zero
   NVMe media errors and zero Btrfs errors.
