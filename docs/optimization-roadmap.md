# Additional optimization and improvement roadmap

Audit date: 2026-12-20 (current boot: Linux 7.4.0-rc7 `.koon.hp.74.fc46`, fixed O2 + `znver2` build).

## Current baseline (measured)

- **Kernel:** `7.4.0-0.rc7.261218g93204efc930b.57.koon.hp.74.fc46.x86_64`
  - `CONFIG_PREEMPT=y`, `CONFIG_PREEMPT_DYNAMIC=y`, runtime
    `/sys/kernel/debug/sched/preempt = (full) lazy` (full is active)
  - `CONFIG_SCHED_BORE=y`, `CONFIG_HZ=1000`, `CONFIG_SCHED_CLASS_EXT=y`,
    `CONFIG_DEBUG_INFO_BTF=y`, `CONFIG_NTSYNC=y`, `CONFIG_LRU_GEN_ENABLED=y`
  - Linux-tkg patches active: PCI PME timeout 4s, evdev `call_rcu`,
    `finish_task_switch()` always-inline
  - O2 build with `-march=znver2 -mtune=znver2` injected into the kernel
    Makefile; `CONFIG_MODULE_COMPRESS_ZSTD=y` (4,912 `.ko.zst` modules)
  - `sched_ext` interface present, state `disabled`; sched_ext schedulers
    were benchmarked against BORE on 2026-12-20 and **BORE was selected and
    persisted** (`/etc/sysctl.d/99-sched-bore.conf`, `kernel.sched_bore=1`).
    See `docs/sched-ext-vs-bore-benchmark.md`.
- **Hardware:** HP EliteDesk 405 G6, AMD Renoir 8C/16T (16 logical CPUs,
  engineering sample), 30 GiB RAM, Solidigm P41 Plus 512 GB NVMe, Radeon Vega
  iGPU with 512 MB UMA VRAM, ALC897, Intel 8265 Wi-Fi/BT, RTL8168 Ethernet.
  BIOS S27 Ver. 02.24.01 (11/05/2026). No dm-crypt/LUKS devices.
- **CPU power:** `amd_pstate=active`, `amd-pstate-epp`, governor `performance`,
  EPP `performance`, platform profile `performance`, boost enabled; tuned
  `desktop-performance` has `min_perf_pct=100`, so `scaling_min_freq ==
  scaling_max_freq == 4114275 kHz`. Boot reports **no cpuidle states**.
- **Scheduler/IRQs:** BORE enabled; 41 threaded IRQs (`irq/*`, SCHED_FIFO
  priority 50); `irqbalance` active (thermal event initialization warning is
  benign because no ACPI thermal zone).
- **Host runtime tuning:** `threadirqs`; swappiness 10; `vfs_cache_pressure=50`;
  `sched_rt_runtime_us=980000`; `page-cluster=0`; THP `always` with defrag
  `defer+madvise`; root/home/boot/efi mounted `noatime`; PipeWire quantum
  256 frames (5.33 ms) clamped with `default.clock.max-quantum=256`; `fq` +
  BBR; HDA `power_save=0`; iwlwifi power save off / `iwlmvm power_scheme=1` /
  U-APSD disabled; `btusb` autosuspend off; amdgpu `ppfeaturemask=0xfff7bfff`
  and DPM `high`; udev wakeup rule guarded; stale
  `/etc/modprobe.d/99-amdgpu-overdrive.conf` removed. See
  `docs/host-tuning-benchmarks-2026-12-20.md` for measurements.
- **Memory/storage:** zram 8 GiB, zstd, swap almost unused (~1 MB),
  `zswap.enabled=N`; Btrfs root/home mounted
  `noatime,compress=zstd:1,ssd,discard=async,space_cache=v2`; ext4 `/boot`
  `noatime`; NVMe scheduler `[none]`, `io_poll=0`, `read_ahead_kb=128`,
  `nr_requests=255`, write cache enabled, APST enabled with 100 ms idle → PS4
  (kept enabled after benchmark; ~93 µs PS4 wake penalty, sustained throughput
  unchanged); `fstrim.timer` active, no Btrfs scrub timer configured; scrub
  last ran clean.
- **Audio/UI:** PipeWire 1.6.12 user session active, rtkit active; graph
  quantum **256 frames** at 48 kHz (~5.33 ms; clamped with max-quantum=256),
  verified zero xruns under full CPU+VM+IO stress (128 frames produced xruns);
  allowed rate `[48000]`; `@pipewire` limits: rtprio 70, nice -19, memlock
  4194304.
- **Network:** Wi-Fi `wlp3s0` CAM/power-save off, connected VHT80 2×2; BBR/fq;
  RX rate ~585 Mb/s; no Ethernet link; USB autosuspend disabled for Bluetooth
  and the Logitech receiver.
- **Scheduler tools:** `scx-scheds 1.1.5` and `scx-tools 1.2.0` are
  installed (`scx_lavd`, `scx_bpfland`, `scx_flash`, `scx_rusty`,
  `scx_layered`, `scx_loader`, `scxctl`, etc.), but `scx_loader.service`,
  the custom `scx-lavd.service`, and all scx schedulers remain disabled after
  benchmarking. BORE 7.0.3 is the active scheduler. `maccel` 0.6.0-fedora is
  DKMS-built and loaded (mouse acceleration; signer is the DKMS MOK key,
  kernel taint 12288 = OOT + unsigned-module bits).
- **Missing measurement tools:** `stress-ng`, `fio`, `cyclictest`, `rtla`,
  `bpftrace`, `powertop`, `iperf3`; available: `perf`, `bpftool`, `turbostat`,
  `sensors`, `smartctl`, `nvme`, `fstrim`, `btrfs`.

## Priority overview

| # | Candidate | Expected benefit | Risk / cost | Verdict |
|---|-----------|------------------|-------------|---------|
| 1 | `scx_lavd` / `scx_bpfland` vs BORE | Benchmarked: BORE wins compile + loaded wakeup latency; `scx_bpfland` closest alternative | Resolved; BORE persisted, scx services disabled | Keep BORE |
| 2 | PipeWire quantum 512/256 | **Benchmarked; 256 selected**: 5.33 ms vs 21.3 ms, 0 xruns; 128 had xruns | Low; config clamps max-quantum=256 | **Implemented** |
| 3 | THP `always` | **Benchmarked; selected**: 3.8× faster touch, 2.1× faster random 4K; +5–10% vm stress | Low with defer+madvise | **Implemented** |
| 4 | `NR_CPUS=32/64`, no `MAXSMP` | Smaller per-CPU/cpumask footprint, faster boot | Low locally; non-portable; 45+ min rebuild | Deferred (no measured interactive gain) |
| 5 | Disable low-value debug options + KUnit | Smaller/faster build; minor runtime overhead removal | Low; loses some diagnostics | Deferred (diagnostics/BTF risk vs tiny gain) |
| 6 | O3 / native CPU | Potential codegen gain | High; GCC 16 BTF/sched_ext breakage proven | Keep guarded / rejected |
| 7 | RCU lazy / NO_HZ full tuning | Power/wakeup only with CPU isolation | Low but no effect on default desktop | Defer |
| 8 | Btrfs `noatime` + scrub timer | **Benchmarked; noatime selected**: 0.10→0.08 s/20k files; atime writes gone | Very low; remount + fstab edit | **noatime implemented**; scrub timer optional |
| 9 | NVMe APST off / readahead / poll | **Benchmarked**: APST parity; PS4 wake penalty ~93 µs; readahead 64–1024 no effect | Medium; power/heat tradeoff | Keep APST on + readahead 128 |
| 10 | zram/zswap/KSM/DAMON | Memory-pressure behavior | Current config already sound; KSM unused | Keep current; test only if pressure |
| 11 | Network sysctls | Possible lower latency / higher throughput | Low; must measure | Deferred (no representative A/B win) |
| 12 | IRQ affine/priorities | Audio/frame-time latency under heavy IRQ load | Medium; needs measurements | Only if spikes appear |
| 13 | CPU power/profile tuning | Lower idle power/noise vs latency | Medium; current profile max-perf | Offer alternative profile |
| 14 | Watchdog/USB/udev/config hygiene | **Implemented**: udev wakeup warnings fixed; stale amdgpu override removed | Very low | **Done** |
| 15 | `maccel` DKMS decision | Lower taint/DKMS rebuild overhead if unused | Low; feature tradeoff | User choice |
| 16 | Separate experimental NEVRA | Coexisting 7.4 test entries | Very low | Adopt for next experiment |
| 17 | ccache / build assertions | Faster iterations; fail-fast checks | Very low | Add sched_ext log check to verify (done) |
| 18 | Measurement suite | Installed `fio`, `stress-ng`, `rt-tests`, `iperf3` | Install time | **Done** |

## Priority 1 — Next experiments with highest potential user-visible gains

### 1. Keep BORE; sched_ext schedulers benchmarked and rejected (resolved)
Benchmark date: 2026-12-20. Full report:
`docs/sched-ext-vs-bore-benchmark.md`; raw logs are in
`/tmp/opencode/bench/results/`. System: HP EliteDesk 405 G6, 8C/16T Renoir,
30.6 GB RAM, current 7.4 kernel, `performance`/`performance`.

Tested: BORE, `scx_lavd --performance`, `scx_lavd` auto, `scx_bpfland`,
`scx_flash`, `scx_rusty`. Median results:

| Scheduler | CPU Gops | Idle p99 | Loaded p50/p99 | Msg bench | Pipe bench | Compile 192 files | Compile + probe p50/p99 |
|---|---:|---:|---:|---:|---:|---:|---:|
| **BORE** | 5.73 | **9.1 µs** | **6.6 / 109 µs** | 1.867 s | 0.380 s | **4.09 s** | **31 µs** / 470 µs |
| `scx_bpfland` | 4.80 | 13.7 µs | 10.4 / **107 µs** | 1.800 s | 0.445 s | 4.74 s | 61 µs / **276 µs** |
| `scx_lavd --performance` | **7.25** | 14.1 µs | 662 / 2673 µs | 1.851 s | **0.285 s** | 5.65 s | 410 µs / 3084 µs |
| `scx_lavd` (auto) | 6.13 | 17.1 µs | 903 / 2906 µs | **1.718 s** | 0.264 s | 5.92 s | 493 µs / 2971 µs |
| `scx_flash` | 6.66 | 9.8 µs | 321 / 1331 µs | 2.999 s | 0.436 s | 5.64 s | 536 µs / 1462 µs |
| `scx_rusty` | 6.71 | 14.8 µs | 696 / 10705 µs | 3.008 s | 0.550 s | 4.51 s | 768 µs / 10679 µs |

Decision: **BORE is the best fit for this interactive development desktop**.
It had the fastest compile median, best idle and loaded wakeup latency, and
needs no BPF scheduler loader. `scx_lavd` won raw CPU throughput and pipe
latency but degraded loaded wakeup latency to ~2.7–2.9 ms p99 and slowed
compiles. `scx_bpfland` is the closest sched_ext alternative (slightly better
compile+probe p99 but worse compile, throughput, and pipe IPC).

Persistence/state verified:

- `/etc/sysctl.d/99-sched-bore.conf` sets `kernel.sched_bore = 1`.
- `/proc/sys/kernel/sched_bore = 1`; `/sys/kernel/sched_ext/state = disabled`.
- `scx_loader.service` and the custom `scx-lavd.service` are disabled and
  inactive; no scx scheduler service is enabled.

For future manual experiments, run e.g. `sudo scx_bpfland` and press Ctrl-C to
return to BORE. Because sched_ext replaces the fairness scheduler rather than
stacking on it, BORE automatically resumes when the scx scheduler exits. Only
enable one persistence mechanism if a future benchmark changes the decision.

### 2. PipeWire audio quantum — 256 frames implemented
Benchmark: see `docs/host-tuning-benchmarks-2026-12-20.md` §1. Under full
16-thread CPU + 4 VM + 4 IO stress on the real ALC897 sink, 1024/512/256
frames had zero xruns; 128 frames produced xruns. 256 frames was selected
(5.33 ms vs 21.3 ms at 1024). Persisted in
`/etc/pipewire/pipewire.conf.d/99-koon-lowlatency.conf` with both
`default.clock.quantum = 256` and `default.clock.max-quantum = 256` so clients
requesting larger buffers stay on the verified graph. Verified live:
`clock.quantum=256`, graph `QUANT=256`, `ERR=0`.

### 3. THP `always` — implemented
Benchmark: see `docs/host-tuning-benchmarks-2026-12-20.md` §2. On a 4 GiB
allocation, default apps under `madvise` took 1.747 s touch / 0.073 s random
access with 0 MiB AnonHugePages; under `always` they took 0.456 s / 0.033 s
with 4096 MiB AnonHugePages (same 4098 MiB RSS). `stress-ng --vm 8x1G` was
~5–10% higher with always. Persisted via `/etc/tmpfiles.d/99-koon-thp.conf`:
`enabled=always`, `defrag=defer+madvise`. Verified live.

## Priority 2 — Kernel configuration and build-time improvements

### 4. Trim `CONFIG_NR_CPUS`
Evidence: `CONFIG_NR_CPUS=8192`, `CONFIG_MAXSMP=y`,
`CONFIG_CPUMASK_OFFSTACK=y` while the CPU has only 16 threads.

- Add an opt-in override for a local kernel: disable `MAXSMP` and
  `CPUMASK_OFFSTACK`, set `CONFIG_NR_CPUS=32` (or 64 for headroom).
- Benefit: smaller per-CPU/cpumask structures and boot allocation; low risk on
  this single-CPU machine, but non-portable. Validate with `olddefconfig` and
  boot tests.
- Decision (2026-12-20): deferred. A full kernel rebuild takes ~45+ min here
  and no interactive workload gain was demonstrated; the verified current
  7.4 kernel is kept unchanged.

### 5. Selectively disable debug/overhead options (separate A/B build)
Evidence: current config enables `SCHEDSTATS=y` (runtime sysctl is already 0),
`SLUB_DEBUG=y` (no debug flags on), `KFENCE=y` with
`CONFIG_KFENCE_SAMPLE_INTERVAL=100` (the `kfence` module is built in; test
`kfence.sample_interval=0` on the kernel command line before deciding on a
rebuild), `DEBUG_LIST=y`, `LATENCYTOP=y`, `RCU_TRACE=y`; TKG's 7.4 config
disables these. The build also produces 220 KUnit modules in
`kernel-modules-internal` (11 MB RPM; `CONFIG_KUNIT=m`,
`CONFIG_KUNIT_ALL_TESTS=m`), which consume build time/disk and are not
needed by normal hardware.

- Runtime/diagnostic tradeoff: disable only the lowest-value ones in a test
  build (`SCHEDSTATS`, `SLUB_DEBUG`, `KFENCE`, `DEBUG_LIST`, `LATENCYTOP`,
  `RCU_TRACE`) and compare perf/latency; keep `DEBUG_INFO_BTF`,
  `DEBUG_INFO_BTF_MODULES`, `FUNCTION_TRACER`/`FTRACE` and BTF.
- Do **not** use Linux-tkg's `_debugdisable` or `_ftracedisable`: they drop
  BTF/sched_ext or break LAVD/BPF tracing.
- Build-time-only option: disable KUnit suites (`CONFIG_KUNIT=n` plus
  dependent `*_KUNIT_TEST` symbols) to cut compile time and RPM size; this
  does not change runtime behavior.
- Security/perf tradeoff options (`INIT_ON_ALLOC_DEFAULT_ON=y`,
  `HARDENED_USERCOPY_DEFAULT_ON=y`, `SLAB_FREELIST_RANDOM=y`,
  `RANDOMIZE_KSTACK_OFFSET_DEFAULT=y`, `MITIGATION_*`) are intentionally kept;
  only benchmark disabling them in a clearly labeled, non-default security
  tradeoff build.
- Decision (2026-12-20): deferred. Mostly build-time/diagnostic tradeoff with
  negligible measured runtime impact; diagnostics and BTF/sched_ext checks are
  more valuable than a small rebuild-size saving.

### 6. O3/CPU experiments — keep guarded
- Current `KOON_CPU=znver2`, `O2` is the validated combination. O3 + `znver2`
  on GCC 16 drops `scx_bpf_error_bstr` from BTF and breaks sched_ext; the build
  script now rejects that pair.
- A separate test can use `KOON_O3=1 KOON_CPU=` (generic x86-64) if desired;
  object-level check showed `scx_bpf_error_bstr` present, but full BTF/boot and
  benchmark validation are required before considering it. It loses
  `znver2` targeting, so expected benefit is uncertain.
- Optional native `CONFIG_X86_NATIVE_CPU=1`/`KOON_NATIVE_CPU=1` remains
  available; current explicit `znver2` is more deterministic and propagates to
  DKMS via the kernel Makefile.

### 7. RCU/NO_HZ options
- `CONFIG_NO_HZ_FULL=y` without `nohz_full=` behaves like tickless idle per
  Kconfig; no change is needed for ordinary desktop use.
- `CONFIG_RCU_LAZY` only delays callbacks on `rcu_nocbs` CPUs; enabling it
  without `rcu_nocbs=` has no useful effect. Only consider if isolating CPUs
  for a dedicated gaming/audio workload (test with `rcu_nocbs=`/`nohz_full=`).

## Priority 3 — Storage and filesystem

### 8. Btrfs/ext4 `noatime` — implemented
Benchmark: see `docs/host-tuning-benchmarks-2026-12-20.md` §3. Reading 20,000
files under `/home` (Btrfs) took 0.10 s median with `relatime` and 0.08 s with
`noatime`; atime metadata updates stopped. Added `noatime` to `/` and `/home`
Btrfs, `/boot` ext4, and `/boot/efi` vfat in `/etc/fstab`; live-remounted all
four and verified `rw,noatime,...` in `/proc/mounts`. Btrfs remains
`compress=zstd:1,ssd,discard=async,space_cache=v2`.
- Optional: add a periodic `btrfs scrub` timer/unit (currently only
  `fstrim.timer` is enabled; manual scrub last ran clean). This is maintenance,
  not latency, so it was not added.

### 9. NVMe latency/power tuning tests — measured; defaults kept
Benchmark: see `docs/host-tuning-benchmarks-2026-12-20.md` §4. `fio` 4K QD1
14,448 IOPS, QD32 91,161 IOPS, seq 3,391 MB/s with APST enabled. Idle probe
showed PS4 after 100 ms idle and a ~93 µs wake penalty (p50 111.6 µs idle vs
18.0 µs active) but sustained throughput did not change. `read_ahead_kb`
64–1024 all read ~2.39–2.47 GB/s with no systematic difference.
- Decision: keep APST enabled (power/heat) and `read_ahead_kb=128`. `io_poll`
  and scheduler alternatives remain untested/lower value; `[none]` is already
  preferred for NVMe. No NVMe config change made.

### 10. zram/zswap
- Keep zram (8 GiB, zstd, `vm.page-cluster=0`, `swappiness=10`); current swap
  usage is only ~1 MB. Increase zram size to 12–16 GiB only if heavy gaming or
  memory pressure causes real swap; zstd is good for this CPU.
- Keep `zswap.enabled=N`; enabling zswap on top of zram would double-compress
  pages and add overhead. `KSM` is off at runtime (`ksm/run=0`); keep off for
  a desktop workload (no useful dedup, extra CPU/scanning).
- `DAMON` is built but unused; only consider a DAMON/LRU-sort experiment if
  measuring memory-pressure responsiveness; not a general default.

## Priority 4 — Network and I/O

### 11. Network sysctl A/B tests
Current good state: BBR + fq, Wi-Fi CAM/no power save, U-APSD disabled, BT
coexistence on, Wi-Fi link 526/585 Mb/s RX, no Ethernet link.

Potential low-latency/throughput experiments (measure with `iperf3`, ping/jitter,
and game/network workloads first):
- `net.core.netdev_max_backlog = 5000` (currently 1000)
- `net.core.rmem_max` / `net.core.wmem_max` 4 MB → 16 MB/32 MB;
  `net.ipv4.tcp_wmem` max 16 MB (TKG Clear-Linux patch);
- `net.ipv4.tcp_autocorking = 0` and/or `tcp_notsent_lowat = 131072` for lower
  send-path latency (tradeoff throughput);
- `net.ipv4.tcp_slow_start_after_idle = 0`, `tcp_fastopen = 3`;
- `net.core.busy_poll`/`busy_read` (e.g. 50) only if NIC/driver supports it
  and CPU cost is acceptable.
Do not apply all blindly; keep BBR/fq and Wi-Fi CAM settings, and preserve the
existing tuned 99 sysctl files.

### 12. IRQ / scheduler latency experiments
- 41 IRQ threads run at FIFO priority 50 with `irqbalance` active. If audio
  xruns or frame-time spikes appear, use `cyclictest`/`rtla`/`perf sched` to
  profile; consider pinning NVMe/GPU/audio IRQ threads away from busy CPUs or
  adjusting priorities rather than disabling `irqbalance` globally.
- BORE runtime knobs are available under `/proc/sys/kernel/sched_burst_*`;
  tune only with measurements.

## Priority 5 — Power, firmware, device tuning

### 13. CPU power/thermal tradeoff
- Current tuned profile locks min=max frequency (4.114 GHz), EPP performance,
  platform profile performance, boost on; CPU temperature observed ~46–48 °C,
  fan ~1504 RPM. This maximizes responsiveness but raises idle power/noise.
- If lower idle power/heat is desired, test an alternate tuned profile or edit
  a copy of `desktop-performance` (`min_perf_pct` lower, EPP
  `balance_performance`) and compare latency/gaming/audio. Keep the current
  profile for maximum low latency.
- No software cpuidle states exist (`cpuidle driver: none`). Check BIOS for
  Global C-state/PCIe ASPM settings and whether an HP BIOS newer than S27
  02.24.01 is available; those are firmware-level improvements, not kernel
  tunables. `microcode_ctl` is installed; verify microcode revision after any
  firmware update.

### 14. Wakeups / watchdog / USB hygiene — cleanup implemented
- `kernel.watchdog=1`, `soft_watchdog=1`, `nmi_watchdog=0`; `/dev/watchdog0`
  is the `SP5100 TCO timer` (`state=inactive`). If reducing idle wakeups is
  worth losing lockup diagnostics, test `nowatchdog`; otherwise keep current.
- Implemented: `/etc/udev/rules.d/90-disable-usb-wakeup.rules` now uses
  `ACTION=="add", SUBSYSTEM=="usb", ATTR{power/wakeup}=="enabled",
  ATTR{power/wakeup}="disabled"`, avoiding boot-time errors for USB interfaces
  without a `power/wakeup` attribute.
- Implemented: removed stale `/etc/modprobe.d/99-amdgpu-overdrive.conf`
  (`ppfeaturemask=0xFFF7FFFF`); managed `/etc/modprobe.d/99-koon-gpu.conf`
  (`ppfeaturemask=0xfff7bfff`) is the only override now.
- GPU UMA VRAM is at BIOS maximum 512 MB and currently ~460–492 MB used; no
  kernel option can increase it. Reduce compositor/app VRAM load if pressure
  appears; keep `ppfeaturemask=0xfff7bfff` and DPM `high`.

### 15. Out-of-tree `maccel` / taint
- `maccel` 0.6.0-fedora (mouse acceleration) is DKMS-built and signed with the
  DKMS MOK key; with `ryzen_smu` it accounts for current taint 12288
  (OOT + unsigned-module bits). If mouse acceleration is not needed, remove it
  to reduce taint and DKMS rebuild complexity; if needed, keep the posttrans
  DKMS rebuild and verify its `.ko.zst` after each kernel change.

## Priority 6 — Build/packaging and testing workflow

### 16. Version experimental kernels separately
- The rebuilt 7.4 packages currently reuse the same NEVRA
  (`7.4.0-...koon.hp.74.fc46`) and replace the prior 7.4 install; only one 7.4
  BLS entry exists (7.3.9 is the fallback). For future experiments bump the
  buildid/release per iteration (e.g. `.koon.hp.74a`) so old and new 7.4
  kernels coexist as boot fallback entries.

### 17. Build iteration speed
- Source cache is now working (`~/.cache/koon-kernel/sources`, SHA-512
  validated; cached 7.3 and 7.4 tarballs; cached SRPM run took ~32 s).
- Still missing: `ccache`/persistent object cache for kernel recompiles
  (rpmbuild wipes `BUILD`), and optional KUnit test-module trim. Consider
  ccache or a separate incremental build path if doing frequent 7.4 A/B builds.
- Added fail-fast check in `scripts/verify-kernel.sh` for
  `sched_ext: Failed to register kfunc sets` in the current boot journal
  (in addition to BTF/sched_ext config assertions at build time).

### 18. Measurement suite — installed and used
Installed for benchmarking: `fio`, `stress-ng`, `rt-tests`, `iperf3` (plus
`perf`, `bpftool`, `turbostat`, `sensors`, `smartctl`, `nvme`, `btrfs`).
Results are recorded in `docs/host-tuning-benchmarks-2026-12-20.md`. Suggested
future matrix:
- **Latency/scheduler:** `cyclictest -m -S -p80 -i200 -D 5m`, `perf sched`,
  `rtla timerlat`, game frame-time/MangoHud 1% lows.
- **Audio:** `pw-top`, xrun count in journal, 256/512 vs 1024 quantum.
- **I/O:** `fio` random 4K QD1 / QD32, sequential; Btrfs/NVMe APST/noatime
  tests; `smartctl -a /dev/nvme0`.
- **Network:** `iperf3` LAN/loopback, ping/jitter, Wi-Fi signal/link rate.
- **Memory:** `stress-ng --vm`, `vmstat`, `dmesg`/`journalctl` for compaction /
  OOM / THP behavior.
- **Build/boot:** build duration, `systemd-analyze`, `journalctl -b -p warning`
  comparison; run `./scripts/verify-kernel.sh` after every boot.

## Explicitly avoid / do not blindly copy from Linux-tkg

- Do not use the full `Zenify`/glitched bundle: it includes split-lock
  mitigation disabling, dm-crypt workqueue changes (no LUKS here), forced
  BFQ/kyber defaults (NVMe currently `[none]`), and other broad behavior changes.
- Do not enable `_debugdisable` or `_ftracedisable` (breaks BTF/sched_ext or
  LAVD/BPF tracing/DKMS).
- Do not combine O3 + `znver2` on GCC 16 (confirmed sched_ext BTF regression).
- Do not enable `CONFIG_MODULE_COMPRESS_ALL` with the Fedora spec here: Fedora's
  spec signs modules before its own compression step.
- Do not enable zswap alongside zram, and do not disable IOMMU/BTF/FTRACE just
  for small gains.
- Do not disable mitigations (`mitigations=off`) as a default performance
  "tuning"; keep them unless a separate security-tradeoff benchmark is desired.
