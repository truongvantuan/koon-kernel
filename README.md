# koon-kernel — HP EliteDesk 405 G6 local profile

Fedora's kernel, tuned for low-latency desktop use, gaming and real-time audio,
with a local profile for the **HP EliteDesk 405 G6 Desktop Mini PC** (AMD
Renoir 8-core APU, Radeon Vega, Realtek ALC897, Intel 8265 Wi-Fi/Bluetooth,
Realtek RTL8168 Ethernet, Solidigm P41 Plus NVMe).

This is a local fork of the Kōon kernel build ([Kōon OS](https://koon-os.duckdns.org),
[GitHub](https://github.com/egehansimarikk/koon-os)). Packages use a local
release tag by default, for example `7.3.9-300.koon.hp.fc45`.

## Features

| Feature | Config | Purpose |
| --- | --- | --- |
| BORE scheduler | `SCHED_BORE` | Favors interactive tasks under load |
| Full preemption | `PREEMPT` | Lower scheduling latency |
| 1000 Hz tick | `HZ_1000` | Finer timing for desktop and PipeWire audio |
| sched_ext | `SCHED_CLASS_EXT`, `BPF_JIT` | Runs BPF schedulers such as `scx_lavd` and `scx_rusty` |
| NTSYNC | `NTSYNC` | Windows NT synchronization for Wine/Proton, built in |
| Threaded IRQs | `threadirqs` in `CMDLINE` | Interrupt handlers run as schedulable threads, against audio xruns |
| MGLRU | `LRU_GEN_ENABLED` | Page reclaim that holds up better under memory pressure |
| BBR | `DEFAULT_BBR` | Default TCP congestion control |
| Rust | `RUST` | In-tree Rust module support; disabled in the `.74j` slimming profile (no Rust drivers used on this host) |
| zstd zram | `ZRAM_DEF_COMP_ZSTD` | zstd as the default zram compressor |
| zstd modules | `MODULE_COMPRESS_ZSTD` | Faster module decompression and boot |
| Low-latency patches | Linux-tkg selection | PCI PME wakeup reduction, evdev `call_rcu`, inlined `finish_task_switch` |
| CPU target | `KOON_CPU` / `KOON_NATIVE_CPU` | Generic x86-64 by default; `znver2` or native opt-in |
| Optional O3 | `KOON_O3=1` | Linux-tkg O3 compiler patch, opt-in (not compatible with `znver2` + sched_ext BTF on GCC 16) |
| ryzen_smu local hardening | [patches/ryzen_smu/](patches/ryzen_smu) | Renoir PM-table safety, bounded SMU timeouts, batched SMN locking, clean probe/remove |
| Zen kernel backports | [patches/zen-kernel/](patches/zen-kernel) | Swap/zswap correctness fixes, zram R/W stream redesign, ftrace module-enable speedup, selectable BBRv3 |
| NVMe Solidigm P41 Plus quirk | [patches/nvme/](patches/nvme) | Adds `NVME_QUIRK_DMAPOOL_ALIGN_512` for `025e:f1ab` to stop AMD-Vi `IO_PAGE_FAULT` events on Linux 7.4 |

The Linux-tkg derived patches live in
[patches/linux-tkg/](patches/linux-tkg); they are kept per kernel series because
Fedora's patches and BORE change context slightly between releases. Selected
upstream [zen-kernel](https://github.com/zen-kernel/zen-kernel) backports live in
[patches/zen-kernel/](patches/zen-kernel), separately documented with provenance
and 7.4 adaptations in [patches/zen-kernel/README.md](patches/zen-kernel/README.md)
and [docs/zen-kernel-audit-2026-12-23.md](docs/zen-kernel-audit-2026-12-23.md).
On 7.4 they add the zram-zcomp v7 redesign, swap/zswap and ftrace fixes, and
BBRv3 as a selectable congestion control (default stays BBR).

On kernel 7.3.9, with `CONFIG_CMDLINE_BOOL=y` and `CONFIG_CMDLINE_OVERRIDE`
unset, the built-in `threadirqs` argument is automatically prepended to the
boot loader command line (`CONFIG_CMDLINE_EXTEND` no longer exists in this
series). Verify with:

```sh
cat /proc/cmdline | grep -w threadirqs
```

The full list is in [configs/koon-overrides.config](configs/koon-overrides.config).

## Drivers

Fedora's in-tree drivers handle the EliteDesk 405 G6 hardware:

- `amdgpu` for Radeon Vega (VA-API, Vulkan/RADV, OpenGL)
- `snd_hda_intel` / ALC897 analog and HDMI/DP audio
- `k10temp` for CPU temperature
- `iwlwifi` / `iwlmvm` for Intel 8265 Wi-Fi, plus Intel Bluetooth
- `r8169` for Realtek RTL8168 Ethernet
- `nvme` for the Solidigm P41 Plus NVMe SSD
- `hp_wmi` / `hp_bioscfg` for HP platform support

Only one out-of-tree driver is packaged, into `kernel-modules`:

| Driver | For | Notes |
| --- | --- | --- |
| [ryzen_smu](https://github.com/amkillam/ryzen_smu) | AMD Ryzen SMU access on Renoir | Root-only; loaded manually when using SMU diagnostics/tools. Local hardening/optimization patch in [patches/ryzen_smu/](patches/ryzen_smu) is applied automatically during the SRPM build. |

The old Kōon out-of-tree drivers for MSI NCT6687 sensors, Lenovo Legion
laptops, and Xbox controllers (`xpadneo`/`xone`) were removed from this local
profile, along with the Xbox dongle patch. The versions are pinned in
[configs/oot-modules.conf](configs/oot-modules.conf).

The packaged sysctl defaults are in
[files/sysctl.d/98-koon-kernel.conf](files/sysctl.d/98-koon-kernel.conf):
`vm.max_map_count = 2147483642` and `vm.swappiness = 100`. The `98-` prefix
lets a later-sorting profile such as this machine's
`/etc/sysctl.d/99-desktop-performance.conf` keep `vm.swappiness = 10` while
still applying Koon defaults when no tuned profile is present. Override in a
later-sorting file such as `/etc/sysctl.d/99-local.conf`.

## Secure Boot and module signing

Copr builds are not signed with Fedora's Secure Boot key. Disable Secure Boot,
or sign `vmlinuz` with your own enrolled key (MOK). On this machine Secure Boot
is currently disabled.

The modules need nothing more. The build signs all modules, the added driver
included, with `scripts/sign-file` (SHA-512) and a key generated for that build,
whose certificate is compiled into the kernel. The build fails if a driver is
not signed with it. No private key of yours goes into the source RPM.

## Hardware notes for this HP 405 G6

- CPU: AMD Renoir, 8 cores / 16 threads, `amd-pstate-epp` with EPP support.
- Power profile: `tuned`'s `desktop-performance` profile keeps the
  `performance` governor, EPP `performance`, and `amdgpu` DPM at `high`.
- The BIOS exposes no ACPI `_CST` idle states to Linux (`cpuidle driver: none`);
  check the BIOS C-state settings if lower idle power is desired.
- HP firmware logs a few benign warnings (`hp_wmi: query 0x4 returned error
  0x5`, `hp-wmi: Failed to apply initial fan settings: -22`); the `hp` hwmon
  device only exposes `pwm1_enable`, not fan tachometer/control.
- The machine uses an AMD engineering-sample Renoir CPU, microcode
  `0x0860010f`, and a Solidigm P41 Plus 512 GB NVMe (firmware `11117005`).
- The HDA codec uses runtime power saving (`power_save=1`) by default. This is
  fine in normal use; if you hear first-play latency or codec-suspend pops on
  this AC-powered mini PC, optionally add
  `options snd_hda_intel power_save=0` in `/etc/modprobe.d/99-koon-audio.conf`
  (not enabled by default, since it raises idle power slightly).
- Kernel-native CPU tuning is optional and off by default for stable builds.
  `KOON_NATIVE_CPU=1` gives `CONFIG_X86_NATIVE_CPU=y` (`-march=native`);
  `KOON_CPU=znver2` targets this Renoir/Zen2 CPU explicitly and injects the
  flags into the kernel Makefile so external/DKMS modules inherit them.
  The experimental 7.4 wrapper defaults to `KOON_CPU=znver2`; override with
  `KOON_CPU= ./scripts/build-7.4.sh` for a generic 7.4 build.

## How it is built

[scripts/build-srpm.sh](scripts/build-srpm.sh):

1. Clones Fedora's `kernel` dist-git: `f45`, or `rawhide` if that branch does not exist.
   `f45` carries the current stable **7.3.10**. Fedora rawhide now carries
   **7.5.0-rc0** (`7.5.0-0.rc0...fc46`); the last 7.4.0 final build is commit
   `31d20d1` (`kernel-7.4.0-59`). Use `FEDORA_BRANCH=rawhide` with
   `KOON_FEDORA_COMMIT=31d20d1` (or the `scripts/build-7.4.sh` wrapper, which
   pins it) for 7.4 builds.
2. Reads the kernel series from `kernel.spec` and fetches the matching BORE patch.
   It tries the BORE author's upstream-stable vanilla patch first (safest for
   Fedora's tree), then falls back to [CachyOS's](https://github.com/CachyOS/kernel-patches)
   patch. If neither applies, the build stops.
3. Fetches the pinned `ryzen_smu` driver at its commit and packs it into the SRPM.
4. Appends the config overrides to `kernel-local`, applies the Linux-tkg patch
   selection from `patches/linux-tkg/<series>/` and the selected Zen backports
   from `patches/zen-kernel/<series>/`, switches the Fedora spec to
   zstd module compression, optionally injects the CPU target/O3 settings, and
   adds the BORE patch, the driver build ([rpm/koon-kmods.sh](rpm/koon-kmods.sh))
   and the config files in [files/](files) to the spec.
5. Builds the SRPM into `output/`.

[GitHub Actions](.github/workflows/build-kernel.yml) runs this on every push to
`main`, every Monday at 03:00 UTC and on demand, then submits the SRPM to Copr.
When BORE is incompatible the workflow skips cleanly. Otherwise it waits for Copr,
releases the built Fedora 45 kernel version and notifies koon-os testing.
Set KOON_DISPATCH_TOKEN with Contents write access to egehansimarikk/koon-os.
A new kernel series can break one of the pinned drivers: the Copr build then
fails, and the fix is to move its pin in `configs/oot-modules.conf`.

Environment variables:

- `FEDORA_BRANCH` — preferred dist-git branch (default `f45`; use `rawhide` with a pinned commit for experimental 7.4 builds).
- `KOON_FEDORA_COMMIT` — optional exact dist-git commit (7–40 hex chars) to check out from `FEDORA_BRANCH`, e.g. `31d20d1` for Fedora's last `kernel-7.4.0-59` commit. The branch ref stays checked out so `fedpkg` works.
- `WORK_DIR` — scratch directory, wiped on each run (default `build/`).
- `OUTPUT_DIR` — where the `.src.rpm` is placed (default `output/`).
- `KOON_BUILDID` — local release tag (default `.koon.hp`); must start with `.`.
- `KOON_NATIVE_CPU` — `1` for `CONFIG_X86_NATIVE_CPU=y` / `-march=native` (default `0`).
- `KOON_CPU` — explicit CPU target such as `znver2`; default empty (generic x86-64). Hardcoded into the kernel Makefile so DKMS modules inherit it. Cannot be combined with `KOON_NATIVE_CPU=1`.
- `KOON_O3` — `1` to apply the Linux-tkg `-O3` compiler patch and config (default `0`). Known issue: GCC 16 with `-O3` + `znver2` drops `scx_bpf_error_bstr` from BTF and breaks sched_ext, so the build script rejects that combination.
- `KOON_BORE_VERSION` — optional exact BORE patch version (for example `7.0.6` or `7.1.0r2`), searched across the BORE author’s `stable` and `testing` patch directories. When set, CachyOS fallback patches are not substituted. Unset uses the newest upstream stable patch.
- `SOURCE_CACHE_DIR` — Fedora source tarball cache (default `~/.cache/koon-kernel/sources`). Cached files are validated against Fedora’s `sources` SHA-512 list before reuse.

To build the SRPM locally on Fedora:

```sh
sudo dnf install fedpkg rpm-build rpmdevtools git curl
./scripts/build-srpm.sh
```

To build the binary kernel RPMs locally from the SRPM, install the spec build
dependencies and use the helper (it forces Fedora's `/usr/bin` first so
`/usr/bin/python3` has the PyYAML module needed by Fedora's `filtermods.py`,
even if Homebrew Python is earlier in your normal PATH):

```sh
sudo dnf install ccache
sudo dnf builddep output/kernel-*.src.rpm
./scripts/build-rpm.sh
```

`ccache` is enabled automatically by `scripts/build-rpm.sh` when installed
(`KOON_CCACHE=1` requires it, `KOON_CCACHE=0` disables it). It uses
`~/.cache/koon-kernel/ccache` (30 GB limit by default; override with
`KOON_CCACHE_DIR` / `KOON_CCACHE_MAXSIZE`) and prints cache stats before and
after the build. `scripts/build-rpm.sh` rebuilds the SRPM by default, or an
existing one when `SRPM=...` is set, using `--with baseonly` and `JOBS`
(defaulting to `nproc`).
It keeps Fedora's debuginfo default enabled because `--without debuginfo` makes
the spec strip `CONFIG_DEBUG_INFO*`, disabling `CONFIG_DEBUG_INFO_BTF` and
therefore `CONFIG_SCHED_CLASS_EXT` (sched_ext). It verifies the merged
`kernel-core` config before reporting the RPM paths, normally under
`~/rpmbuild/RPMS/x86_64/`.
Equivalently, run the steps manually with a sanitized PATH:

```sh
PATH=/usr/bin:/usr/sbin:/bin:/sbin:$PATH \
rpmbuild --rebuild --with baseonly \
    --define '_smp_mflags -j16' output/kernel-*.src.rpm
```

Install the resulting `kernel-core`, `kernel-modules`, `kernel-modules-core`,
`kernel-devel` (for DKMS drivers), and related x86_64 RPMs side by side with the
existing kernel, then reboot into the new `.koon.hp` entry. Keep the existing
kernel entry as a fallback. Any DKMS modules (for example `maccel`) must be
rebuilt for the new kernel; having the matching `kernel-devel` installed lets
DKMS do that.

After booting the local kernel, verify:

```sh
uname -r
grep -w threadirqs /proc/cmdline
cat /proc/sys/kernel/sched_bore
modinfo ryzen_smu
vainfo
aplay -l
iw dev
journalctl -k -b -p warning
```

The resulting RPMs are placed under `~/rpmbuild/RPMS/x86_64/` (or
`~/rpmbuild-7.4/RPMS/x86_64/` for the 7.4 wrapper).

## Build cache and incremental rebuilds

Three local caches keep update rebuilds fast:

- **Source tarballs** — `~/.cache/koon-kernel/sources` (override with
  `SOURCE_CACHE_DIR`). `scripts/build-srpm.sh` validates every cached tarball
  against Fedora's `sources` SHA-512 list before reuse, so a new upstream
  tarball is fetched automatically while unchanged lookaside files cost no
  network time (`linux-7.4.tar.xz` is ~161 MB).
- **Compiler cache (ccache)** — `~/.cache/koon-kernel/ccache` (30 GB,
  compressed). `scripts/build-rpm.sh` auto-enables Fedora's
  `/usr/lib64/ccache/gcc` wrapper in `PATH`; unchanged translation units are
  reused even though `rpmbuild --rebuild` re-extracts the tree and the
  buildid/release path changes. The script sets `hash_dir=false` so the
  changed source directory does not invalidate every object. Tune with
  `KOON_CCACHE=0|1`, `KOON_CCACHE_DIR`, `KOON_CCACHE_MAXSIZE`; stats are
  logged before and after each RPM build. The equivalent user config is
  `~/.config/ccache/ccache.conf`:
  ```ini
  cache_dir = /home/tvtuan/.cache/koon-kernel/ccache
  max_size = 30G
  compression = true
  compression_level = 6
  hash_dir = false
  sloppiness = include_file_mtime,include_file_ctime
  ```
- **Persistent development tree** — snapshot a completed 7.4 build tree once
  and iterate with Kbuild's own dependency tracking instead of a full
  `rpmbuild --rebuild`. On btrfs `cp --reflink=auto` makes the initial 7 GB
  snapshot cheap:
  ```sh
  ./scripts/kernel-dev-7.4.sh init \
      ~/rpmbuild-7.4/BUILD/kernel-7.4.0-build/kernel-7.4/linux-7.4.0-59.koon.hp.74j.fc46.x86_64 \
      build-7.4/kernel/koon-bore.patch

  # Next BORE update: reverse old patch, apply new patch, incremental make
  ./scripts/kernel-dev-7.4.sh update-bore /path/to/new-bore.patch --build

  # After editing .config or applying another patch:
  ./scripts/kernel-dev-7.4.sh build
  ./scripts/kernel-dev-7.4.sh status
  ```
  `update-bore` records the applied BORE patch in `~/kernel-dev/7.4/bore.patch`
  and reverses/applies it with `git apply`, so files dropped by the patch are
  handled cleanly. The dev build also routes gcc through the same ccache, so
  objects it warms are reused by the official `build-rpm.sh` run. Use the
  official SRPM/RPM path for anything you boot or install; the dev tree is for
  fast compile/iteration checks (the default `KOON_DEV_DIR` is
  `~/kernel-dev/7.4`).

`rpmbuild --rebuild` still runs Fedora's `make mrproper` and re-preps the
tree on every build, which is why ccache (rather than a persistent rpmbuild
tree) provides the speedup for installable RPMs.

## Experimental Linux 7.4 build

> **Stability note (2026-12-28):** `.koon.hp.74j` is the verified default,
> integrating **BORE 7.1.0r2 (upstream testing)** on the current 7.4/Zen
> baseline with the slimming profile (`CONFIG_NR_CPUS=64`, no `MAXSMP`, KUnit
> and Rust disabled, KFENCE compiled with sampling off). `.koon.hp.74i` and
> `.koon.hp.74h` are retained as installed fallbacks; `.koon.hp.74e` and
> `.koon.hp.74g` were rotated out to keep the 599 MiB ESP healthy and match
> DNF's `installonly_limit=3`.
> The earlier `.koon.hp.74f` build remains removed and is not reinstalled;
> its three pre-2026-12-24 unclean boots were investigated and the balance of
> evidence pointed to hardware/firmware and unsafe Super-I/O/EC/HMIF probing
> rather than a proven kernel regression. `.74j` boots cleanly with
> `/proc/bore` active (see
> [docs/kernel-74j-build-install-verification-2026-12-28.md](docs/kernel-74j-build-install-verification-2026-12-28.md)).
> `.74i` remains the previous verified build; the full `.74i` stress battery
> (max-all mixed load, 20 stress-ng classes, Btrfs scrub, NVMe self-test)
> passed with BORE active and no Oops, panic, MCE/thermal trip, lockup, or
> storage error; see
> [docs/kernel-74i-build-install-verification-2026-12-27.md](docs/kernel-74i-build-install-verification-2026-12-27.md),
> [docs/stress-test-2026-12-27.md](docs/stress-test-2026-12-27.md),
> [docs/kernel-74i-adjustments-review-2026-12-28.md](docs/kernel-74i-adjustments-review-2026-12-28.md),
> [docs/optimization-refactor-backlog-2026-12-28.md](docs/optimization-refactor-backlog-2026-12-28.md),
> [docs/nvme-timeout-incident-2026-12-28.md](docs/nvme-timeout-incident-2026-12-28.md),
> [docs/system-report-audit-2026-12-29.md](docs/system-report-audit-2026-12-29.md),
> [docs/crash-investigation-2026-12-24.md](docs/crash-investigation-2026-12-24.md),
> and [docs/bios-config-2026-12-24.md](docs/bios-config-2026-12-24.md).

Fedora rawhide carried **Linux 7.4.0 final** (`kernel-7.4.0-59`, commit
`31d20d1`); rawhide has since moved to 7.5.0-rc0, so the wrapper pins that
commit with `KOON_FEDORA_COMMIT`. The experimental build is kept completely
separate from the stable 7.3 build:

- Script: `scripts/build-7.4.sh`
- Config overrides: `configs/koon-overrides-7.4.config`
- SRPM/work directories: `output-7.4/`, `build-7.4/`
- Binary rpmbuild top: `~/rpmbuild-7.4`
- Package buildid: `.koon.hp.74j` (experimental, verified default)
- Installed rollbacks: `.koon.hp.74i` / `.koon.hp.74h` (UEFI fallback order after `.74j`)
- Slimming profile: `CONFIG_NR_CPUS=64` / no `MAXSMP`, KUnit and Rust disabled, `CONFIG_KFENCE_SAMPLE_INTERVAL=0`; modules-internal trimmed from 220 to 18 test modules (11 MiB to 898 KiB RPM)
- BORE: **7.1.0r2** (upstream testing patch, default `KOON_BORE_VERSION=7.1.0r2`; `/proc/bore` and borestat available)
- Linux-tkg sources: selected patches verified against commit `6f2a3d7`
- Zen kernel backports: `patches/zen-kernel/7.4/` (swap/zswap fixes, ftrace
  module-enable binary search, zram-zcomp v7, selectable BBRv3; see
  [patches/zen-kernel/README.md](patches/zen-kernel/README.md))
- Local NVMe fix: `patches/nvme/7.4/` adds the missing
  `NVME_QUIRK_DMAPOOL_ALIGN_512` entry for the Solidigm P41 Plus
  (`025e:f1ab`) to eliminate AMD-Vi `IO_PAGE_FAULT` events; installed 7.4
  UKIs also carry `nvme.quirks=025e:f1ab:dmapool_align_512` in the boot
  cmdline. See
  [patches/nvme/README.md](patches/nvme/README.md) and
  [docs/nvme-p41-plus-quirk-fix-2026-12-25.md](docs/nvme-p41-plus-quirk-fix-2026-12-25.md).

```sh
# SRPM only
SRPM_ONLY=1 ./scripts/build-7.4.sh

# SRPM plus full local x86_64 test RPMs
JOBS=16 ./scripts/build-7.4.sh
```

The script uses the same host drivers, BORE patch selection, module signing,
out-of-tree `ryzen_smu` bundle, Linux-tkg patches, and config assertions as the
stable build, but does not overwrite `output/` or the installed 7.3 packages.
It also applies the zstd module compression from the config overrides.
The 7.4 wrapper enables `KOON_CPU=znver2` for this Renoir machine, keeps
O3 off (`KOON_O3=0`), pins Fedora base `31d20d1` (7.4.0-59), and pins
`KOON_BORE_VERSION=7.1.0r2` (set `KOON_BORE_VERSION=7.0.6` for the newest
upstream stable BORE, or empty for newest stable); use
`KOON_CPU= KOON_O3=0` for a generic/O2 test build.
`KOON_O3=1` is opt-in and must not be combined with `KOON_CPU=znver2` on GCC 16
because that combination breaks sched_ext BTF registration.

Install/test the 7.4 RPMs only side-by-side and keep previous 7.4 entries as
fallback.

## Host tuning and verification

For the EliteDesk 405 G6 profile, the optional host-tuning helper:

- Disables HDA runtime power saving (`snd_hda_intel power_save=0`) on this
  AC-powered mini PC to avoid first-play latency/codec-suspend pops.
- Loads `hp-wmi-sensors` at boot, exposing CPU fan RPM, CPU temperature and
  chassis temperature via hwmon (`sensors`).
- Disables USB autosuspend for `btusb` to reduce Bluetooth keyboard/mouse
  wake-up latency.
- Sets Intel 8265 Wi-Fi to continuously active mode (`iwlmvm power_scheme=1`),
  keeps `iwlwifi` power save off, disables U-APSD, keeps Bluetooth coexistence
  enabled, and configures NetworkManager to keep `wifi.powersave=2`.
- Keeps the Renoir iGPU in high DPM mode, clears `amdgpu` overdrive bit
  (`ppfeaturemask=0xfff7bfff` to avoid the overdrive warning/taint while
  keeping all stable DPM/display features), and refreshes the initramfs.
- Writes `/etc/sysctl.d/99-koon-runtime.conf` with Linux-tkg/Zenify inspired
  runtime tuning: `vm.vfs_cache_pressure=50`, `kernel.sched_rt_runtime_us=980000`
  and `vm.swappiness=10`, plus `/etc/sysctl.d/99-sched-bore.conf`
  (`kernel.sched_bore=1`), and applies them live.
- Writes `/etc/tmpfiles.d/99-koon-thp.conf` to enable THP `always` with
  `defer+madvise` background fallback compaction (benchmarked: 3.8× faster
  first touch and 2.1× faster random 4K access for default apps).
- Adds `noatime` to `/`, `/home`, `/boot`, and `/boot/efi` in `/etc/fstab`
  and remounts them live (benchmarked: 0.10 s → 0.08 s for 20k files on /home).
- Installs `koon-storage-health.timer` (daily Btrfs/NVMe/`IO_PAGE_FAULT`
  health check with NVMe error-log baseline tracking) and
  `koon-btrfs-scrub.timer` (weekly low-priority scrub of `/`).
- Installs `/etc/pipewire/pipewire.conf.d/99-koon-lowlatency.conf` with a
  256-frame quantum and `max-quantum=256` (5.33 ms at 48 kHz, zero xruns
  under full stress; 128 frames xruned).
- Guards the USB wakeup udev rule with `ATTR{power/wakeup}=="enabled"` to
  stop boot warnings on USB interfaces, and removes the stale
  `/etc/modprobe.d/99-amdgpu-overdrive.conf` duplicate.
- Applies the listed settings live where possible and restarts the invoking
  user's PipeWire stack best-effort.

Host benchmark details are in
[docs/host-tuning-benchmarks-2026-12-20.md](docs/host-tuning-benchmarks-2026-12-20.md).

Scheduler selection: BORE remains the active scheduler (`kernel.sched_bore=1`)
after a 2026-12-20 benchmark of BORE against `scx_lavd` (performance/auto),
`scx_bpfland`, `scx_flash`, and `scx_rusty`. BORE won compile time and loaded
wakeup latency; all sched_ext services remain disabled. See
[docs/sched-ext-vs-bore-benchmark.md](docs/sched-ext-vs-bore-benchmark.md) and
[docs/optimization-roadmap.md](docs/optimization-roadmap.md) for the full
results and remaining optimization candidates.

```sh
sudo ./scripts/apply-host-tuning.sh
```

It writes `/etc/modprobe.d/99-koon-audio.conf`,
`/etc/modprobe.d/99-koon-bluetooth.conf`, `/etc/modprobe.d/99-koon-wifi.conf`,
`/etc/modprobe.d/99-koon-gpu.conf`, `/etc/udev/rules.d/90-disable-usb-wakeup.rules`,
`/etc/NetworkManager/conf.d/99-koon-wifi.conf`,
`/etc/modules-load.d/99-koon-hp.conf`,
`/etc/sysctl.d/99-koon-runtime.conf`, `/etc/sysctl.d/99-sched-bore.conf`,
`/etc/tmpfiles.d/99-koon-thp.conf`,
`/etc/pipewire/pipewire.conf.d/99-koon-lowlatency.conf`,
`/usr/local/libexec/koon-storage-health.sh`, and the
`koon-storage-health`/`koon-btrfs-scrub` systemd units, updates `/etc/fstab`
with `noatime`, and applies the live settings where possible.
`iwlmvm power_scheme=1` is a module-load setting, so it takes effect after the
next reboot or Wi-Fi module reload; interface power-save is disabled
immediately.

After rebooting into the local kernel, run the automated verification:

```sh
./scripts/verify-kernel.sh
```

It checks the boot command line (`threadirqs`), BTF/sched_ext/BORE/HP-driver
config, slimming assertions (`NR_CPUS=64`, no `MAXSMP`, KUnit, or Rust,
KFENCE sampling off), AMD P-state, sysctl values, THP `always` + `defer+madvise`, `noatime`
mounts, PipeWire quantum 256, threaded IRQs, storage health/scrub timers,
`ryzen_smu` signing and BTF sections, GPU/audio/Wi-Fi/Bluetooth/NVMe/zram,
failed systemd units, and kernel oops/panic or sched_ext kfunc-registration
failures.

## Credits

[Kōon OS](https://koon-os.duckdns.org) ([GitHub](https://github.com/egehansimarikk/koon-os)),
[Fedora kernel](https://src.fedoraproject.org/rpms/kernel),
[BORE](https://github.com/firelzrd/bore-scheduler) by Masahito Suzuki,
[CachyOS](https://github.com/CachyOS/kernel-patches),
[Frogging-Family/linux-tkg](https://github.com/Frogging-Family/linux-tkg),
[Clear Linux kernel patches](https://github.com/clearlinux-pkgs/linux),
[ryzen_smu](https://github.com/amkillam/ryzen_smu),
[zen-kernel](https://github.com/zen-kernel/zen-kernel).

## License

This repository is licensed under the [GNU General Public License v3.0](LICENSE).
