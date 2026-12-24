# Host-tuning benchmarks and decisions — 2026-12-20

System: HP EliteDesk 405 G6, AMD Renoir 8C/16T, 30 GiB RAM, Solidigm P41 Plus
NVMe, Radeon Vega iGPU, ALC897, Intel 8265 Wi-Fi/BT. Kernel:
`7.4.0-0.rc7.261218g93204efc930b.57.koon.hp.74.fc46.x86_64` (O2 + znver2,
BORE 7.0.3, full preemption, HZ=1000). Benchmark package tools installed for
testing: `fio`, `stress-ng`, `rt-tests`, `iperf3`.

Scheduler decision (separate report): BORE retained over `scx_*`; see
`sched-ext-vs-bore-benchmark.md`.

## 1. PipeWire quantum — 256 frames selected and implemented

Method: playback to the real ALC897 sink (muted) through PipeWire 1.6.12,
while `stress-ng --cpu 16 --cpu-method matrixprod` plus a 4×512 MiB
`--vm` and 4 `--io` workers saturated the machine. Graph quantum was forced
with `pw-metadata -n settings 0 clock.force-quantum N`; `pw-top -b -n 8`
sampled the sink node ERR column and wait/busy load. Three trials per quantum
at 1024, 512, 256; 128 was also run once under the CPU-only stress.

| Quantum | Buffer at 48 kHz | Xruns (`ERR`) | Max W/Q | Max BUSY (µs) |
|---:|---:|---:|---:|---:|
| 1024 | 21.33 ms | 0, 0, 0 | 0.01 | 176.9–227.6 |
| 512 | 10.67 ms | 0, 0, 0 | 0.01 | 75.4–168.4 |
| 256 | 5.33 ms | 0, 0, 0 | 0.01–0.02 | 75.9–85.3 |
| 128 | 2.67 ms | `ERR=2` under stress | — | — |

Decision: **256 frames** is the lowest tested quantum with zero xruns under
full CPU+VM+IO stress, reducing graph latency from 21.3 ms to 5.33 ms.
Persisted in `/etc/pipewire/pipewire.conf.d/99-koon-lowlatency.conf`:

```ini
context.properties = {
    default.clock.quantum = 256
    default.clock.max-quantum = 256
}
```

`max-quantum=256` prevents clients that request a 100 ms buffer from raising
the graph back to 2048 frames; verified after PipeWire restart:
`clock.quantum=256`, `clock.max-quantum=256`, and a playback stream shows
`QUANT=256` in `pw-top` with `ERR=0`.

## 2. Transparent Huge Pages — `always` selected and implemented

Method: `thp_bench` allocated 4 GiB anonymous memory, touched every 4 KiB
(sequential fault cost), then performed 2,000,000 random 4 KiB accesses.
`/proc/self/smaps_rollup` recorded RSS and AnonHugePages. Three trials per
mode.

| THP mode / advice | Touch 4 GiB | Random 2M | AnonHugePages |
|---|---:|---:|---:|
| `madvise` default app (no madvise) | 1.747 s | 0.073 s | 0 MiB |
| `madvise` + `MADV_HUGEPAGE` | 0.459 s | 0.035 s | 4096 MiB |
| `always` default app | **0.456 s** | **0.033 s** | **4096 MiB** |
| `always` + `MADV_NOHUGEPAGE` (4 KiB) | 1.747 s | 0.070 s | 0 MiB |

`stress-ng --vm 8 --vm-bytes 1G --vm-method all --timeout 10s`: madvise
gave ~4.29–4.61M bogo ops, always gave ~4.56–4.80M bogo ops (~5–10% higher),
with no failed workers and the same ~4098 MiB RSS.

Decision: **`always`** eliminates the penalty for normal applications that
never call `madvise`, with ~3.8× faster first touch and ~2.1× faster random
4 KiB access. Persisted in `/etc/tmpfiles.d/99-koon-thp.conf`, keeping
`defrag=defer+madvise` so fallback compaction stays in the background:

```
w /sys/kernel/mm/transparent_hugepage/enabled - - - - always
w /sys/kernel/mm/transparent_hugepage/defrag - - - - defer+madvise
```

Verified live: `enabled=[always] defrag=[defer+madvise]`.

## 3. Btrfs/ext4 `noatime` — implemented

Method: 20,000 files under `/home` (Btrfs, `compress=zstd:1`,
`discard=async`, `space_cache=v2`) with atimes reset to 2020-01-01 before
each trial; a C reader opened and read every file. Five trials per mode.
Mount option was changed live with `mount -o remount,noatime /home`.

| Mount option | Median read-time | atime after read |
|---|---:|---|
| `relatime` | 0.10 s | updated to 2026-12-20 |
| `noatime` | **0.08 s** | stayed 2020-01-01 |

Decision: add `noatime` to `/` and `/home` Btrfs plus `/boot` ext4 and
`/boot/efi` vfat in `/etc/fstab`; live-remounted all four. Verified
`/proc/mounts` shows `rw,noatime,...` on all four filesystems, including root
(`rootflags=subvol=root`). This removes atime metadata updates with no effect
on file-data semantics.

## 4. NVMe APST and readahead — measured; defaults kept

`fio` on a 512 MiB random file with `direct=1`, `runtime=8`, `time_based`:

| APST | randread 4K QD1 | randread 4K QD32 | seq 1M QD4 |
|---|---:|---:|---:|
| Enabled (default) | 14,448 IOPS / 59 MB/s, p50 62.7 µs | 91,161 IOPS / 373 MB/s, p50 333.8 µs | 3,391 MB/s |
| Attempted disabled | `nvme set-feature` returned Permission denied | — | — |

Idle latency probe (`O_DIRECT` 4 KiB pread on `/dev/nvme0n1`):

- APST enabled + 400 ms idle: current power state confirmed **PS4**;
  p50 **111.6 µs**, p95 114.0 µs, p99 116.8 µs.
- Active (no idle sleep): p50 **18.0 µs**, p95 29.0 µs, p99 29.9 µs.
- Difference attributable to PS4 wake-up: **~93 µs** per first read after idle.

Buffered sequential read of the 512 MiB file after `POSIX_FADV_DONTNEED`
with `read_ahead_kb` values 64, 128, 256, 512, 1024 (4 trials each):
all ~2.39–2.47 GB/s with no systematic difference; Btrfs/Kernel behavior
is insensitive to this device-queue value across that range.

Decision: **keep APST enabled and `read_ahead_kb=128`**. Sustained
throughput is unaffected by APST, and the measured PS4 wake penalty is under
0.1 ms per post-idle read, which does not justify the idle power/heat cost of
disabling APST on a desktop mini PC. No NVMe config change made.

## 5. USB wakeup udev rule and duplicate amdgpu override — cleaned up

- `/etc/udev/rules.d/90-disable-usb-wakeup.rules` previously matched every
  USB device and logged `Could not chase sysfs attribute .../power/wakeup`
  for USB interfaces that lack the attribute. Replaced with:
  `ACTION=="add", SUBSYSTEM=="usb", ATTR{power/wakeup}=="enabled", ATTR{power/wakeup}="disabled"`.
- Removed stale `/etc/modprobe.d/99-amdgpu-overdrive.conf`
  (`ppfeaturemask=0xFFF7FFFF`); only managed `99-koon-gpu.conf`
  (`ppfeaturemask=0xfff7bfff`) remains. Active parameter verified
  `0xfff7bfff`, no overdrive taint.

## 6. Kernel configuration candidates — deferred

- `CONFIG_NR_CPUS=8192`/`MAXSMP` trim to 32–64 would require a full kernel
  rebuild (~45+ min here) and reboot for a small boot/memory footprint change;
  no interactive workload benefit was demonstrated. Current verified 7.4
  kernel kept unchanged.
- Debug/KUnit trim (`SCHEDSTATS`, `SLUB_DEBUG`, `KFENCE`, `DEBUG_LIST`,
  `LATENCYTOP`, `RCU_TRACE`, 220 KUnit modules) is a build-time / diagnostics
  tradeoff with minimal runtime impact; kept for now to preserve debugging
  and BTF/sched_ext checks.
- O3+znver2 remains rejected (GCC 16 BTF regression); generic O3 loses znver2
  targeting. `nohz_full`/`RCU_LAZY` have no effect on the default desktop
  without CPU isolation. Network sysctls were not applied because no
  representative Wi-Fi throughput/jitter A/B test showed a win; existing
  BBR+fq and CAM Wi-Fi settings are retained.

## Persistence and verification

All implemented host changes are installed by `scripts/apply-host-tuning.sh`
and checked by `scripts/verify-kernel.sh` (`Verification PASSED`):
THP `always` + `defer+madvise`, `/`, `/home`, `/boot`, `/boot/efi` noatime,
PipeWire config present and runtime quantum 256, no stale amdgpu override,
and existing sysctl/module/IRQ/BTF/sched_ext checks all pass.
