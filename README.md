# koon-kernel

Fedora's kernel, tuned for low-latency desktop use, gaming and real-time audio.
It is the official custom kernel built for **[Kōon OS](https://koon-os.duckdns.org)** (`https://koon-os.duckdns.org`), which is based on Fedora 45.

- **Official Website:** [koon-os.duckdns.org](https://koon-os.duckdns.org)
- **Kōon OS Repository:** [github.com/egehansimarikk/koon-os](https://github.com/egehansimarikk/koon-os)
- **Copr Repository:** [copr.fedorainfracloud.org/coprs/egehansimarikk/koon-kernel](https://copr.fedorainfracloud.org/coprs/egehansimarikk/koon-kernel/)

The package is Fedora's official `kernel` dist-git plus one scheduler patch and
a small set of config overrides. Package names are unchanged (`kernel`,
`kernel-core`, `kernel-modules`, ...); releases carry a `.koon` tag, for example
`7.3.8-300.koon.fc45`.

## Features

| Feature | Config | Purpose |
| --- | --- | --- |
| BORE scheduler | `SCHED_BORE` | Favors interactive tasks under load |
| Full preemption | `PREEMPT` | Lower scheduling latency |
| 1000 Hz tick | `HZ_1000` | Finer timing for desktop and PipeWire audio (Kōon DSP) |
| sched_ext | `SCHED_CLASS_EXT`, `BPF_JIT` | Runs BPF schedulers such as `scx_lavd` and `scx_rusty` |
| NTSYNC | `NTSYNC` | Windows NT synchronization for Wine/Proton, built in |
| Rust | `RUST` | In-tree Rust module support |
| zstd zram | `ZRAM_DEF_COMP_ZSTD` | zstd as the default zram compressor |

BORE modifies the default scheduler. While a sched_ext scheduler is running, it
takes over normal tasks, and BORE applies again once it stops.

The full list is in [configs/koon-overrides.config](configs/koon-overrides.config).

## Hardware compatibility

Builds are for **x86_64** and target the generic x86-64 baseline, with no
AVX/AVX2 requirement. The same package is meant to run on modern AVX2 laptops
and on older machines such as Ivy Bridge (3rd gen Intel Core).

**Secure Boot:** Copr builds are not signed with Fedora's Secure Boot key.
Disable Secure Boot, or sign the kernel with your own enrolled key (MOK).

## Installation

On Fedora 45:

```sh
sudo dnf copr enable egehansimarikk/koon-kernel
sudo dnf upgrade --refresh 'kernel*'
sudo reboot
```

If Fedora already ships a newer kernel version than this repository, `dnf` will
prefer Fedora's. To install a specific koon build, name its version:

```sh
dnf list --showduplicates kernel
sudo dnf install kernel-<version>-<release>.koon.fc45
```

After rebooting, verify:

```sh
uname -r                           # contains ".koon"
cat /proc/sys/kernel/sched_bore    # 1 = BORE active
ls -l /dev/ntsync
```

To go back, pick a Fedora kernel in the boot menu, then run
`sudo dnf copr disable egehansimarikk/koon-kernel`.

Build status and packages:
[copr.fedorainfracloud.org/coprs/egehansimarikk/koon-kernel](https://copr.fedorainfracloud.org/coprs/egehansimarikk/koon-kernel/)

## How it is built

[scripts/build-srpm.sh](scripts/build-srpm.sh):

1. Clones Fedora's `kernel` dist-git: `f45`, or `rawhide` if that branch does not exist.
2. Reads the kernel series from `kernel.spec` and fetches the matching BORE patch.
   [CachyOS's](https://github.com/CachyOS/kernel-patches) patch is tried first. If
   it does not apply to Fedora's source, the script uses the one from
   [BORE's author](https://github.com/firelzrd/bore-scheduler). If neither
   applies, the build stops.
3. Appends the config overrides to `kernel-local` and adds the patch to the spec.
4. Builds the SRPM into `output/`.

[GitHub Actions](.github/workflows/build-kernel.yml) runs this on every push to
`main`, every Monday at 03:00 UTC and on demand, then submits the SRPM to Copr.
A green workflow means the build was submitted; check Copr for the result.

To build the SRPM locally on Fedora:

```sh
sudo dnf install fedpkg rpm-build rpmdevtools git curl
./scripts/build-srpm.sh
```

Set `FEDORA_BRANCH` to build from another dist-git branch.

## Credits

[Kōon OS](https://koon-os.duckdns.org) ([GitHub](https://github.com/egehansimarikk/koon-os)),
[Fedora kernel](https://src.fedoraproject.org/rpms/kernel),
[BORE](https://github.com/firelzrd/bore-scheduler) by Masahito Suzuki, and
[CachyOS](https://github.com/CachyOS/kernel-patches).
