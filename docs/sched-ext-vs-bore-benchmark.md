# sched_ext vs BORE — Scheduler Benchmark Results

**Date:** 2026-12-20  
**System:** Fedora Linux 45 Workstation, HP EliteDesk 405 G6 Desktop Mini PC  
**Kernel:** `7.4.0-0.rc7.261218g93204efc930b.57.koon.hp.74.fc46.x86_64`  
**CPU:** AMD Eng Sample 100-000000149-40_40/30_Y, 8 cores / 16 threads  
**Memory:** 30.6 GB  
**Kernel support:** `CONFIG_SCHED_CLASS_EXT=y`, `CONFIG_SCHED_BORE=y` (BORE 7.0.3)  
**Final result:** **BORE selected** (persisted)

## Background: sched_ext vs BORE

- **BORE** is a patch to the kernel's built-in fairness scheduler (`fair.c`). It biases CPU scheduling toward bursty/interactive tasks, is always present, and adds no userspace loader or BPF scheduling overhead.
- **sched_ext (`scx_*`)** is a kernel framework that lets an eBPF scheduler replace the fairness scheduler while loaded. When an `scx` scheduler exits, crashes, or is unloaded, the kernel falls back to the built-in fairness scheduler — **BORE** on this kernel.

`sched_ext` and BORE are not stacked: an active `scx` scheduler runs instead of BORE; BORE resumes automatically when the `scx` scheduler stops.

## Tested schedulers

| Label | Binary and arguments |
|---|---|
| BORE | Kernel built-in fairness scheduler (`/proc/sys/kernel/sched_bore = 1`) |
| `scx_lavd --performance` | `/usr/bin/scx_lavd --performance` |
| `scx_lavd` (auto) | `/usr/bin/scx_lavd` (default autopilot mode) |
| `scx_bpfland` | `/usr/bin/scx_bpfland` (defaults) |
| `scx_flash` | `/usr/bin/scx_flash` (defaults) |
| `scx_rusty` | `/usr/bin/scx_rusty` (defaults) |

Scx scheduler package: `scx-scheds 1.1.5-1.fc45.x86_64`.  
CPU governor / EPP: `performance` / `performance`.

## Benchmark methodology

All runs were performed sequentially on the live desktop with the same background applications. Results below are medians. Because this is a live desktop, some compile-wall measurements showed variance; the raw trial logs are retained in `/tmp/opencode/bench/results/`.

- **CPU throughput:** 16 parallel CPU-bound workers, each running 800,000,000 iterations; 3 trials per scheduler.
- **Idle latency:** 1 ms timer wakeup probe (`latbench`) without artificial load; 2 trials × 2 s.
- **Loaded latency (synthetic):** 16 CPU hogs + 1 ms timer wakeup probe; 3 trials × 4 s.
- **Messaging:** `perf bench sched messaging -g 8 -l 2000` (320 processes); 3 trials.
- **Pipe IPC:** `perf bench sched pipe -l 100000`; 3 trials.
- **Compile:** 192 generated C files compiled with `gcc -O2 -c` using `xargs -P16`; 5 trials.
- **Compile + wakeup probe:** same 192-file parallel compile overlapped with a 1 ms wakeup-latency probe; 3 trials.

## Results

Lower latency and time are better; higher `CPU Gops` is better.

| Scheduler | CPU Gops | Idle p99 | Loaded p50 / p99 | Msg bench | Pipe bench | Compile 192 files | Compile + probe p50 / p99 |
|---|---:|---:|---:|---:|---:|---:|---:|
| **BORE** | 5.73 | 9.1 µs | **6.6 / 109 µs** | 1.867 s | 0.380 s | **4.09 s** | 31 µs / 470 µs |
| `scx_bpfland` | 4.80 | 13.7 µs | **10.4 / 107 µs** | 1.800 s | 0.445 s | 4.74 s | 61 µs / 276 µs |
| `scx_lavd --performance` | **7.25** | 14.1 µs | 662 / 2673 µs | 1.851 s | **0.285 s** | 5.65 s | 410 µs / 3084 µs |
| `scx_lavd` (auto) | 6.13 | 17.1 µs | 903 / 2906 µs | 1.718 s | 0.264 s | 5.92 s | 493 µs / 2971 µs |
| `scx_flash` | 6.66 | 9.8 µs | 321 / 1331 µs | 2.999 s | 0.436 s | 5.64 s | 536 µs / 1462 µs |
| `scx_rusty` | 6.71 | 14.8 µs | 696 / 10705 µs | 3.008 s | 0.550 s | 4.51 s | 768 µs / 10679 µs |

## Analysis for backend development

**Winner: BORE.**

- **BORE** produced the fastest median compile time, the best wakeup responsiveness under heavy load, and has no BPF scheduler overhead or service to maintain. It is the best fit for a backend development workstation running an IDE/browser/terminal alongside builds, tests, containers, and local services.
- **`scx_bpfland`** is the best `scx` choice if a sched_ext scheduler is specifically desired: its loaded latency is close to BORE's, and its compile+probe p99 was slightly better in the mixed test. However, it was slower on the standalone compile test, lower on raw CPU throughput, and slower on pipe IPC, so it does not clearly beat BORE overall.
- **`scx_lavd`** gives the highest long-running CPU throughput and best pipe ping-pong latency, but parallel compile was slower and wakeup latency under full CPU saturation was much worse. It fits a dedicated batch/compute system better than an interactive development desktop.
- **`scx_flash`** has good raw throughput but much worse loaded wakeup latency and noticeably slower messaging.
- **`scx_rusty`** is designed for multi-domain/server-style load balancing; it showed the worst loaded wakeup latency (about 10 ms p99) and the slowest messaging and pipe results.

## Persistence and current state

BORE was persisted as the selected scheduler:

- Created `/etc/sysctl.d/99-sched-bore.conf`:

  ```ini
  # Selected scheduler: BORE (built into the fairness scheduler).
  # Keep BORE enabled at boot; if a sched_ext scheduler is manually loaded,
  # BORE is automatically restored by the kernel when that scheduler exits.
  kernel.sched_bore = 1
  ```

- Applied `kernel.sched_bore = 1` immediately.
- `/sys/kernel/sched_ext/state` is `disabled` (no sched_ext scheduler loaded).
- `scx_loader.service` is **disabled and inactive**.
- The existing custom `scx-lavd.service` remains **disabled and inactive**.
- No `scx` scheduler service is enabled.
- Temporary sudo credential/helper files used during testing were removed.

## Manual fallback / experimentation

BORE remains the kernel's automatic fallback whenever no `scx` scheduler is loaded. To try a scheduler manually without persisting it:

```bash
sudo scx_bpfland
```

Press `Ctrl-C` to stop it and return to BORE. Only create/enable a dedicated systemd unit if you want that scheduler to persist across reboots.

Raw benchmark logs: `/tmp/opencode/bench/results/`
