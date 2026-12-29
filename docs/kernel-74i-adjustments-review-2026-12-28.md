# `.koon.hp.74i` adjustments review — 2026-12-28

> **Superseded note (2026-12-29):** this review documents the `.74i` build.
> Several statements below were overtaken by `.koon.hp.74j` and the 2026-12-29
> cleanup: `.74g` was removed (installed set is now `.74j`/`.74i`/`.74h`,
> matching `installonly_limit=3`, not 4); `CONFIG_RUST` and `CONFIG_NR_CPUS`/
> MAXSMP slimming were implemented in `.74j` (see
> [kernel-74j-build-install-verification-2026-12-28.md](kernel-74j-build-install-verification-2026-12-28.md));
> a weekly Btrfs scrub and daily storage health timers now exist (see
> [system-report-audit-2026-12-29.md](system-report-audit-2026-12-29.md));
> and `kernel.sched_bore=1` is now installed by `apply-host-tuning.sh`. The
> `.74i` tuning analysis and findings remain accurate as history.

Full inventory and review of every adjustment, optimization, and tweak in the
current custom kernel (`7.4.0-59.koon.hp.74i.fc46.x86_64`, BORE 7.1.0r2) on
the HP EliteDesk 405 G6. Sources inspected: `configs/koon-overrides-7.4.config`,
`scripts/build-7.{4,srpm,rpm}.sh`, all patches under `patches/`,
`scripts/apply-host-tuning.sh`, `scripts/verify-kernel.sh`, the live
`/boot/config`, `/proc/cmdline`, sysctls, module parameters, tuned profile,
and host config files under `/etc`. Boot/stress evidence:
[kernel-74i-build-install-verification-2026-12-27.md](kernel-74i-build-install-verification-2026-12-27.md),
[stress-test-2026-12-27.md](stress-test-2026-12-27.md).

Verdict up front: the profile is coherent and evidence-backed. Every item
below is either (a) a correctness fix, (b) a measured latency/throughput win,
or (c) an explicit, documented tradeoff for this AC-powered single-machine
desktop. No item needs reverting. Findings worth attention are listed in
§4; the rest are keep-as-is.

## 1. Build-time kernel adjustments

### 1.1 Base, identity, and reproducibility

| Adjustment | Where | Review |
|---|---|---|
| Fedora rawhide pinned to `31d20d1` (Linux 7.4.0-59 final) instead of tracking the 7.5-rc0 tip | `scripts/build-7.4.sh` | Correct: reproducible, and BORE ships a 7.4 patch. No 7.4.y stable exists yet (kernel.org mainline is still 7.4). |
| Build ID `.koon.hp.74i`, separate `build-7.4/`+`output-7.4/`+`~/rpmbuild-7.4`, side-by-side installs, `installonly_limit=4` | `build-7.4.sh`, install log | Correct isolation; `.74h/.74g/.74e` remain one-boot-away fallbacks, `.74f` stays removed. |
| Source tarball cache verified by SHA-512; every input pinned to a commit | `build-srpm.sh` | Good supply-chain hygiene; rebuilds are deterministic. |
| ccache (30 GiB, `NOHASHDIR`) + reflink dev tree (`kernel-dev-7.4.sh`) | `build-rpm.sh` | Build-time only; `.74i` build reused 63% cache hits. No runtime effect. |
| Fedora configs trimmed to `x86_64` only in `%prep` (s390x/ppc64le lack `HZ_1000` and would fail validation) | `build-srpm.sh` spec edit | Pragmatic; single-arch by design. |
| Fail-fast spec assertions (patch inserted once, BTF/base kept, compression macros, config lines) | `build-srpm.sh`, `build-rpm.sh` | Excellent: the `.74i` build verified the merged config inside the finished `kernel-core` RPM, catching the known `--without debuginfo` trap that would silently drop BTF+sched_ext. |

### 1.2 Scheduler and latency core

| Adjustment | Where | Purpose / risk | Verdict |
|---|---|---|---|
| **BORE 7.1.0r2** (upstream testing patch, exact-version selection, no CachyOS substitution) | `build-srpm.sh` Patch1000 | Burst-aware fairness tweaks favoring interactive tasks. Testing-series risk accepted after the `.74f` quarantine was traced to hardware/probing; `.74i` passed full stress with `/proc/bore` live. | Keep; soak continues, `.74h` fallback adjacent in UEFI order. |
| `CONFIG_MIN_BASE_SLICE_NS=2000000` (2 ms) | overrides | BORE base quantum. Runtime burst knobs (`sched_burst_*`: offset 24, scale 1536, smoothness 1, cache lifetime 75 ms, inherit type 2) are all upstream defaults — no custom tuning attempted yet. | Keep; optional future tuning with `borestat` (not currently installed). |
| `kernel.sched_bore=1` via `/etc/sysctl.d/99-sched-bore.conf` | host file | Pins BORE on at boot; BORE has no competing scheduler to fight (sched_ext state `disabled`). | Keep. |
| `CONFIG_PREEMPT=y` (full preemption, on Fedora's `PREEMPT_DYNAMIC` base) | overrides | Kernel threads/IRQs preempt immediately — core low-latency choice for audio/desktop. Cost is a small throughput/context-switch overhead, irrelevant here. | Keep. |
| `CONFIG_HZ=1000` | overrides | 1 ms tick granularity for timers/PipeWire. | Keep. |
| `CONFIG_IRQ_FORCED_THREADING=y` + built-in `CONFIG_CMDLINE="threadirqs"` (prepended, `CMDLINE_OVERRIDE` unset) | overrides | All IRQ handlers become schedulable threads (41 `irq/*` threads live at FIFO 50). The classic anti-xrun measure; interacts with `sched_rt_runtime_us` (§2.2). Built-in cmdline means they apply even if a boot entry drops them. | Keep — the single most important latency tweak after BORE. |
| `CONFIG_SCHED_CLASS_EXT=y` + BPF/JIT, kept only because `build-rpm.sh` always builds **with** debuginfo (BTF) | overrides + build script | sched_ext compiled in but **unused**: `scx_lavd/rusty/bpfland/flash` benchmarked 2026-12-20, BORE won, services removed (`not-found`, state `disabled`). Keeping it costs a little kernel size and enables manual `scx_*` experiments without a rebuild. | Keep (option value), as long as BTF is never dropped. |
| `CONFIG_NTSYNC=y` | overrides | Wine/Proton NT sync primitives in-kernel. | Keep. |
| `CONFIG_RUST=y` | overrides | Enables Rust abstractions; no Rust driver is actually exercised on this host today. Harmless but currently benefit-free (compile time only). | Keep for now; candidate to drop in a future A/B slimming build (§4 F8). |

### 1.3 Memory and swap

| Adjustment | Where | Review |
|---|---|---|
| `CONFIG_LRU_GEN=y` + `LRU_GEN_ENABLED=y` (MGLRU on by default) | overrides | Better reclaim under pressure; pairs well with zram. Keep. |
| `CONFIG_ZRAM_DEF_COMP_ZSTD=y` (default compressor) | overrides | Best ratio/speed balance for 8 GiB zram swap; confirmed live (`[zstd]`). Keep. |
| Zen 0001–0004 swap/zswap fixes (see §1.6) | `patches/zen-kernel/7.4/` | Correctness/security fixes, not tuning: stale-zswap data resurrection (0001), cross-extent large-swapin data disclosure (0002, security), PSI/delayacct accounting for synchronous zram reads (0003/0004 — matters for `systemd-oomd` on this zram host). Keep all. |
| Zen 0006 **zram-zcomp-v7** (16-commit redesign: split C/D streams, shared decompression contexts, spanning-object bounce buffer) | patch | Largest single backport (1640 lines). Justified by upstream latency data (max read latency 3.2 s → 5.9 ms in the priority-inversion test) and by this host's own stress: ~15 GiB of zram swap traffic in the max-all run with zero errors. Keep; this is the patch most exposed to a future rebase conflict. |
| Zen 0005 ftrace module-enable binary search | patch | Boot-time win (upstream: amdgpu load 12.2 s → 2.9 s) with an exact fallback to the old linear scan. Keep. |

### 1.4 Networking

| Adjustment | Where | Review |
|---|---|---|
| `CONFIG_TCP_CONG_BBR=y`, `DEFAULT_BBR=y`, `CONFIG_DEFAULT_TCP_CONG="bbr"` | overrides | BBR default; live `reno bbr bbr3 cubic`, default `bbr`. Keep. |
| Zen 0007 **BBRv3** built in, selectable, not default (plus the `mss_now==0` TSO guard and the local `bbr3_*` BTF kfunc rename so BBR+BBR3 can coexist built-in) | patch + `TCP_CONG_BBR3=y` | Sensible hedge: available for benchmarking (`sysctl -w …=bbr3` loopback-tested Dec 27), zero default-path risk. Keep. |
| Default qdisc **fq** (via tuned's `99-desktop-performance.conf`, not a Kōon file) | host | Correct pairing with BBR. Note the provenance split in §4 F12. |

### 1.5 Hardware pinning, signing, compression, CPU target

| Adjustment | Where | Review |
|---|---|---|
| Pinned built-in/module drivers: `X86_AMD_PSTATE` + `DEFAULT_MODE=3` (active+EPP), `HP_WMI=m`, `HP_BIOSCFG=m`, `K10TEMP=m`, `AMDGPU=m`+`USERPTR`, `SND_HDA_INTEL/REALTEK/ALC662=m`, `IWLWIFI/IWLMVM=m`, `BT_HCIBTUSB=m`, `R8169=m`, `BLK_DEV_NVME=m` | overrides | Insurance against a Fedora config change silently dropping this host's hardware. All confirmed loaded live. Keep. |
| `# CONFIG_BT_HCIBTUSB_POLL_SYNC is not set` | overrides | Intel 8265 is a legacy full-speed (1 ms interrupt) BT controller; poll-sync batching added up to 1 ms to every ACL packet. Disabling in config makes `.74g/.74h/.74i` correct by construction; the runtime service (§2.5) remains for the `.74e` fallback. Keep both. |
| `MODULE_SIG=y/ALL/SHA512` + spec switched xz→**zstd** (`--rm`), `MODULE_COMPRESS_ALL` unset so modules are signed **before** compression | overrides + spec edit | Correct ordering (sign-then-compress); faster module decompression at boot. Keep. |
| `-march=znver2 -mtune=znver2` hardcoded into the kernel Makefile (propagates to DKMS modules) | `build-srpm.sh` spec edit | Right target for Renoir/Zen2 and reproducible (unlike `-march=native`). Tradeoff: none of the four installed 7.4 kernels boots on a non-Zen2 CPU — mitigated by the stock rescue kernel (§4 F1). Keep. |
| `KOON_O3=0` enforced; `KOON_O3=1`+`znver2` **rejected at build time** | `build-srpm.sh` | Documented GCC 16 bug: `-O3`+`znver2` drops `scx_bpf_error_bstr` from BTF and breaks sched_ext kfunc registration. Correct guard; revisit only with a fixed toolchain + BTF assertion. |
| Keep `.BTF.base` in stripped out-of-tree modules (spec edit), forbidden to lose it | spec edit + `koon-kmods.sh verify` | Without `.BTF.base` the kernel refuses (`-22`) OOT modules. The verify step fails the build if signature/BTF regress. Keep. |

### 1.6 Patch inventory (applied in order after Fedora's redhat patch)

| Patch | What it does | Verdict |
|---|---|---|
| BORE 7.1.0r2 (`koon-bore.patch`, sha256 `53bda106…`) | Scheduler (above) | Keep |
| tkg 0001 PCI PME timeout 1 s→4 s | Fewer idle wakeups on miswired boards | Harmless on this AC desktop; keep |
| tkg 0002 evdev `call_rcu` detach | Removes `synchronize_rcu` stalls when input clients close (VT switches) | Keep — upstream-blessed pattern |
| tkg 0003 `finish_task_switch` always-inline | −11% context-switch cost, −45% with Spectre-v2 hardening (upstream measurements) | Keep; scheduler-agnostic |
| tkg 0010 O3 (optional) | `-O3` choice + modulo-sched flags | **Not applied** (`KOON_O3=0`); see above |
| Zen 0001 zswap stale-entry drop | Data-corruption fix | Keep |
| Zen 0002 large swap-in only for `SWP_BLKDEV` | Security fix (cross-extent disclosure) | Keep |
| Zen 0003/0004 swap PSI accounting | Correct `systemd-oomd` input on zram | Keep |
| Zen 0005 ftrace binary search | Module-load speed | Keep |
| Zen 0006 zram-zcomp-v7 | zram redesign | Keep (largest risk surface, well stress-tested) |
| Zen 0007 BBRv3 + guards/renames | Selectable congestion control | Keep |
| NVMe 0001 `DMAPOOL_ALIGN_512` for `025e:f1ab` (P41 Plus) | In-tree equivalent of the cmdline quirk; stops AMD-Vi `IO_PAGE_FAULT` | Keep — data-integrity fix, not a workaround to relax |
| `ryzen_smu` 0001 (OOT, pinned `0.1.7`) | Fixes an unsigned-retry **underflow bug** in upstream SMU polling (timeout could report success), batches PCI/SMN locking per transaction, bounds sysfs `pm_table`, Renoir `0xFD` freshness/retry handling, clean probe/remove | Keep — a genuine bug fix; module signed with the kernel key (sha512), BTF verified at build and in `verify-kernel.sh`. Loaded on demand for SMU diagnostics; taints OOT only. |

## 2. Host runtime adjustments (not in the kernel image)

These are installed by `scripts/apply-host-tuning.sh` plus tuned/BIOS state.
All were confirmed live on the running `.74i` boot.

### 2.1 CPU power profile — tuned `desktop-performance` (+ BIOS fan floor 60%)

Governor `performance`, EPP `performance`, `energy_performance_preference=
performance`, **min_perf_pct=100** (live `scaling_min_freq == scaling_max_freq
== 4114275`), boost on, platform profile performance, dirty writeback
10%/3%, disk readahead 128, panel power savings off. This is the most
aggressive power decision in the profile: the CPU never downclocks. Accepted
cost on this AC desktop is modest (idle Tctl ≈40 °C, fan ≈2800 RPM) and
partly moot because the BIOS exposes **no cpuidle states at all**
(`cpuidle driver: none`), so P-state blocking is the main idle lever that
exists. If heat/power ever matters more than the last latency increment,
this profile — not the kernel — is the knob to A/B (§4 F3).

### 2.2 Sysctls (three layers, same intent)

| Key | Value | Source(s) | Review |
|---|---|---|---|
| `vm.swappiness` | **10** | tuned + `/etc/sysctl.d/99-koon-runtime.conf` override the packaged `/usr/lib/sysctl.d/98-koon-kernel.conf` (100) | Layered but convergent; zram stays nearly empty (≈1.6 MiB used at baseline, 7.9 GiB under max-all stress) and out of the way until real pressure. Keep. |
| `vm.max_map_count` | 2147483642 | packaged 98 + tuned 99 | SteamOS-derived headroom for Proton games. Keep. |
| `vm.vfs_cache_pressure` | 50 | `99-koon-runtime.conf` | Keeps dentry/inode caches longer on a 30 GiB host. Keep. |
| `kernel.sched_rt_runtime_us` | **980000** | `99-koon-runtime.conf` | **Most aggressive runtime knob**: leaves only 2% of each 1 s RT period (20 ms) guaranteed to non-RT work, vs the 5% upstream default. Standard Zenify/tkg value and safe with 41 FIFO-50 IRQ threads, but a runaway RT thread can starve the desktop for up to ~1 s (§4 F2). Keep consciously. |
| `kernel.sched_bore` | 1 | `99-sched-bore.conf` | See §1.2. |
| `vm.page-cluster` | 0 | `99-desktop-performance.conf` | One-page zram swap-ins, lower latency, more faults under thrash. Correct for zram (no readahead benefit). Keep. |
| `kernel.nmi_watchdog` | 0 (also cmdline) | tuned file + `/etc/kernel/cmdline` | Frees a PMU counter; soft watchdog (`kernel.watchdog=1`, `soft_watchdog=1`) still active. Balanced. Keep. |
| `net.ipv4.tcp_congestion_control` / `net.core.default_qdisc` | `bbr` / `fq` | tuned file | Matches kernel defaults (§1.4) redundantly — robust if the kernel default ever changes. |
| `fs.inotify.max_user_watches` | 1048576 | tuned file | Dev-workload headroom. Keep. |

### 2.3 Memory/filesystem runtime

| Adjustment | Where | Review |
|---|---|---|
| THP `always` + defrag `defer+madvise` | `/etc/tmpfiles.d/99-koon-thp.conf` | Benchmarked 2026-12-20 (4 GiB random access 2.2× faster, ~5–10% under stress-ng). `always` carries fragmentation/compaction risk on other workloads; `defer+madvise` is the right mitigation. Live-confirmed. Keep. |
| `noatime` on `/`, `/home`, `/boot`, `/boot/efi` | `/etc/fstab` (+ live remounts) | Removes atime metadata writes; measured faster on this host. `/` and `/home` also use Btrfs `compress=zstd:1` (installer default, not a Kōon addition). Keep. |
| zram 8 GiB, zstd, `page-cluster=0` (above) | systemd zram-generator (host) | `zswap.enabled=N` correctly kept off (would double-compress behind zram). Keep. |

### 2.4 Devices: audio, GPU, Wi-Fi, Bluetooth

| Adjustment | Live state | Review |
|---|---|---|
| `snd_hda_intel power_save=0 power_save_controller=N` (`99-koon-audio.conf`) | `power_save=0`, controller `N` | Kills codec suspend/resume pops and first-play latency on an AC desktop. PipeWire below is the bigger half of the audio story. Keep. |
| PipeWire quantum **256 frames, clamped** (`max-quantum=256`, rate 48 kHz only) | `clock.quantum=256`, `allowed-rates=[48000]` | Benchmarked under full CPU/VM/IO stress: 256 = zero xruns (5.3 ms buffers), 128 = xruns, 1024 = 21.3 ms. The clamp stops clients silently raising latency. Cost: 44.1 kHz sources are resampled and pro workloads can't trade latency for headroom above 256. Keep consciously. |
| `amdgpu ppfeaturemask=0xfff7bfff` (clears the overdrive bit) + DPM `high` (tuned) | mask confirmed; DPM `high` | Keeps every stable DPM/display feature (DP-2: 2560×1440@144, VRR 48–144 Hz, 8 bpc, HBR2×4, tiled+DCC scanout — all verified) without the `TAINT_CPU_OUT_OF_SPEC` overdrive warning. Stale override file actively removed by the tuning script. Keep. |
| Wi-Fi: `power_save=0, bt_coex_active=1, uapsd_disable=3, swcrypto=0` + `iwlmvm power_scheme=1` (CAM) + NM `wifi.powersave=2` + live `iw … power_save off` | all confirmed (`power_scheme=1`, interface PS off) | Triple-redundant (modprobe + NetworkManager + live) power-save suppression for an Intel 8265 that otherwise adds latency/spikes. Hardware crypto (`swcrypto=0`) is the right default for this chip. Power cost accepted. Keep. |
| BT: `btusb enable_autosuspend=0`, USB `power/control=on`, `FastConnectable=true`, `force_poll_sync=N` via `koon-bt-poll-sync.service` | all confirmed live | Latency-first BT input path (keyboard/mouse reconnect + ACL delivery). The poll-sync service is now redundant on `.74g+` (config-off) but is exactly what makes the `.74e` fallback boot correctly — keep as fallback compat, not cruft. One real tradeoff: the global USB-wakeup-disable udev rule (§2.5) means BT devices will not wake the host from suspend (§4 F5). |
| `hp-wmi-sensors` loaded at boot (`99-koon-hp.conf`) | hwmon present, fan ≈2800 RPM | Exposes fan/tach + temperatures that support every thermal conclusion in the stress reports. Keep. |

### 2.5 Hygiene and boot path

| Adjustment | Review |
|---|---|
| `/etc/udev/rules.d/90-disable-usb-wakeup.rules` (only where `power/wakeup` exists and is enabled) | Silences the missing-attribute warnings and stops spurious USB wakeups. Side effect: no USB/BT wake-from-suspend (§4 F5). Acceptable for a desktop that suspends rarely; revisit if suspend-wake is ever wanted. |
| `/etc/kernel/cmdline`: `… nmi_watchdog=0 nvme.quirks=025e:f1ab:dmapool_align_512` + UKI load options; built-in `threadirqs` prepended by the kernel | The NVMe quirk is now redundant *in-tree* for `.74i` but still required by the `.74e` fallback entries — deliberate belt-and-bootloader. `nmi_watchdog=0` here is the persistent form of the tuned sysctl. Keep both. |
| UEFI `BootOrder=0004(.74i),0000,0003,0005,0007,0002`; `grubby` default `.74i` | Fallbacks in one NVRAM step. `BootNext` cleared after boot. Correct. |
| No `99-stress-watchdog.conf` / debug sysctls left behind | Post-crash cleanup verified repeatedly; hardware watchdog only exists transiently during stress runs. Good hygiene. |

### 2.6 Not part of `apply-host-tuning.sh` but part of the running profile

- **BIOS**: fan floor 60%, UMA VRAM at the 512 MiB maximum, best-settings
  profile (see `bios-config-2026-12-24.md`). These explain the thermals
  (≈40 °C idle, ≈80 °C peak under class stress, no trip) more than any
  kernel knob. BIOS also exposes no ACPI `_CST` idle states.
- **maccel (DKMS, parallel project)**: loaded and signed with a DKMS key the
  kernel does not trust → taint bits 12+13 (`OOT_MODULE|UNSIGNED_MODULE`,
  value 12288) plus the benign early-initramfs `Failed to find module
  'maccel'` from its unowned `modules-load.d` file. Not a Kōon kernel
  defect; `ryzen_smu` by contrast is signed with the kernel key (OOT bit
  only, no unsigned bit from it).

## 3. Deliberately not adopted (still deferred, by design)

From `docs/optimization-roadmap.md` and the Zen audit — re-confirmed here so
the absence is a decision, not an oversight:

- `NR_CPUS`/MAXSMP trim, KUnit/debug-option slimming (kept: BTF is load-bearing for sched_ext)
- `NO_HZ_FULL`/`RCU_LAZY` experiments, timer-slack-0 (Zen-sauce), split-lock-mitigation-off, Kyber/BFQ elevator defaults, ACS override, VHBA, userns sysctls
- Network sysctl experiments never applied: `netdev_max_backlog`, rmem/wmem ceilings, `tcp_autocorking=0`, `tcp_fastopen=3`, `busy_poll`
- NVMe APST/`io_poll`/readahead changes (measured 2026-12-24; defaults kept)
- DAMON/LRU-sort experiments, zswap-over-zram, MGLRU-fg-v4, PRJC scheduler (mutually exclusive with BORE)
- Btrfs scrub timer (scrubs are manual; last three verified clean)

## 4. Findings

- **F1 (low) — All four installed 7.4 kernels are `znver2`-only.** A CPU/board
  swap to non-Zen2 leaves no bootable 7.4 entry; the stock rescue kernel
  (`vmlinuz-0-rescue-*`, Grub-only, not in UEFI BootOrder) is the generic
  safety net. Acceptable for a fixed single host; worth knowing before any
  hardware change.
- **F2 (low) — `sched_rt_runtime_us=980000` is aggressive.** Only 20 ms/s is
  guaranteed to non-RT work. It has never misbehaved here (41 IRQ threads +
  PipeWire RT under stress, zero xruns), but it is the knob most likely to
  make a future RT hog feel like a freeze. If that ever happens, 950000 is
  the one-line retreat.
- **F3 (info) — `min_perf_pct=100` + EPP/governor `performance` is a power
  decision, not a kernel requirement.** Correct for latency; idle cost is
  bounded by the BIOS fan floor and the absence of cpuidle states. A
  `powersave`-profile A/B is the only experiment that would quantify it.
- **F4 (info) — THP `always`** trades fragmentation/compaction risk for
  measured throughput/latency wins; `defer+madvise` + 30 GiB RAM + two clean
  stress batteries make it a settled keep.
- **F5 (low) — USB wakeup disabled globally** (`90-disable-usb-wakeup.rules`)
  conflicts with wake-from-suspend via Bluetooth/USB HID. No functional
  impact while suspended-to-idle is unused; one-rule revert if ever needed.
- **F6 (info) — PipeWire clamp** (`max-quantum=256`, 48 kHz only) is a
  deliberate latency-over-flexibility choice, benchmark-backed. Pro-audio
  users wanting >256-frame safety margins or 44.1/96 kHz native rates must
  override locally.
- **F7 (info) — BORE 7.1.0r2 is a testing-series patch** with ~1 day of soak
  on `.74i` plus a full stress battery. Risk is bounded by the adjacent
  `.74h` fallback and the pstore/NMI evidence that the earlier `.74f`
  incidents were hardware/probing, not BORE. No action; keep soaking.
- **F8 (low) — `CONFIG_RUST=y` currently buys nothing on this host** (no Rust
  driver in the running config). Harmless; a future slimming A/B could drop
  it and measure build/size delta. Not worth a rebuild alone.
- **F9 (low) — `verify-kernel.sh` is host-brittle by design** (hardcoded
  `/home/tvtuan`, `DP-2`, `crtc-0`, `0000:06:00.0`, `policy0`). It is a
  single-machine acceptance test, so this is acceptable — but DPMS idle
  turns 7 display checks into WARNs (observed post-stress: 98 OK/7 WARN vs
  105 OK clean-boot), which reads as noise. A `connected`-skip when DPMS is
  off would sharpen it. Not a kernel issue.
- **F10 (info) — No Btrfs scrub timer.** Three consecutive clean scrubs
  (Dec 24/27 + Dec 27 stress) say the filesystem needs no help; a weekly
  `btrfs-scrub.timer` would convert vigilance into automation. Optional.
- **F11 (info) — BORE burst knobs are untuned defaults and `borestat` is not
  installed.** BORE's benefit here is currently taken on faith from
  sched_ext benchmarks + stress cleanliness. Installing `borestat`
  (upstream release binary, root TTY) would allow verifying burst behavior
  interactively; tuning `sched_burst_*` without that data is not advised.
- **F12 (info) — Provenance split for `fq`/`bbr`/governor**: these live in
  tuned's files, not Kōon files, and converge to the same values the kernel
  defaults already produce. Robust today; if the tuned profile is ever
  switched, re-run `verify-kernel.sh` (it checks the *effective* values).

No finding rises to "change something now." F2/F5 are one-line reverts if
their tradeoffs ever bite; F9/F10/F11 are optional polish.

## 5. Bottom line

Kernel build layer: pinned reproducible base, BORE 7.1.0r2, full preemption +
1000 Hz + `threadirqs`, sched_ext-ready BTF, NTSYNC, MGLRU, zstd-zram with
the zcomp-v7 redesign, BBR default with BBR3 selectable, hardware-driver and
module-signing/compression pinning, `znver2` target with a guarded `-O2`,
12 applied kernel patches (3 correctness/security-led Zen swap fixes, ftrace
and zram speedups, BBR3, NVMe quirk, 3 small tkg latency fixes) plus one
hardened OOT driver — each with a stated reason and, where it matters,
measurements behind it.

Host layer: performance-locked CPU profile, convergent sysctls
(swappiness 10, cache pressure 50, RT runtime 98%, page-cluster 0,
max_map_count headroom), THP `always`/`defer+madvise`, `noatime`, audio
codec held awake with a benchmark-clamped 256-frame PipeWire graph, GPU
DPM-high without overdrive taint, and a latency-first Wi-Fi/Bluetooth
configuration with no power-save anywhere in the chain.

Evidence for the whole: clean-boot verification 105 OK/0 WARN/0 FAIL, the
Dec 27 full stress battery (max-all + 20 classes + scrub + NVMe self-test,
no Oops/panic/MCE/thermal/lockup, SMART/Btrfs counters unchanged), and
BORE active throughout. The open items are soak time on a testing patch,
one aggressive RT-runtime value, and optional tooling polish — not defects.
