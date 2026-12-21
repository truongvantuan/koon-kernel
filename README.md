# koon-kernel

Fedora's kernel, tuned for low-latency desktop use, gaming and real-time audio.
It is the official custom kernel built for **[Kōon OS](https://koon-os.duckdns.org)** (`https://koon-os.duckdns.org`), which is based on Fedora 45.

- **Official Website:** [koon-os.duckdns.org](https://koon-os.duckdns.org)
- **Kōon OS Repository:** [github.com/egehansimarikk/koon-os](https://github.com/egehansimarikk/koon-os)
- **Copr Repository:** [copr.fedorainfracloud.org/coprs/egehansimarikk/koon-kernel](https://copr.fedorainfracloud.org/coprs/egehansimarikk/koon-kernel/)

The package is Fedora's official `kernel` dist-git plus a scheduler patch, a
two-line USB ID patch, a few extra drivers and a small set of config overrides. Package names are unchanged (`kernel`,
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
| Threaded IRQs | `threadirqs` in `CMDLINE` | Interrupt handlers run as schedulable threads, against audio xruns |
| MGLRU | `LRU_GEN_ENABLED` | Page reclaim that holds up better under memory pressure |
| BBR | `DEFAULT_BBR` | Default TCP congestion control |
| Rust | `RUST` | In-tree Rust module support |
| zstd zram | `ZRAM_DEF_COMP_ZSTD` | zstd as the default zram compressor |

BORE modifies the default scheduler. While a sched_ext scheduler is running, it
takes over normal tasks, and BORE applies again once it stops.

The full list is in [configs/koon-overrides.config](configs/koon-overrides.config).

`threadirqs` shows up in `/proc/cmdline`. It makes IRQ handlers threads at the
same real-time priority; it does not raise the audio interrupt above the others.

`kernel-modules` also sets `vm.max_map_count = 2147483642` and
`vm.swappiness = 100` in `/usr/lib/sysctl.d/99-koon-kernel.conf`. A file that
sorts later wins; Kōon OS's `99-koon-performance.conf` sets swappiness to 180.

## Drivers

Already in Fedora's kernel: `asus-ec-sensors`, `nct6775`, `nct6683`, `k10temp`,
`ideapad-laptop`, the Lenovo WMI drivers and `xpad`.

Added here, built into `kernel-modules` (no DKMS or akmods on the running system):

| Driver | For | Loaded |
| --- | --- | --- |
| [nct6687d](https://github.com/Fred78290/nct6687d) | Sensors and fans on many MSI boards | Every boot, `modules-load.d` |
| [legion-laptop](https://github.com/johnfanv2/LenovoLegionLinux) | Lenovo Legion fan curves and power modes | By udev; refuses unknown models |
| [ryzen_smu](https://github.com/amkillam/ryzen_smu) | AMD Ryzen SMU access (root only) | By udev |
| [xpadneo](https://github.com/atar-axis/xpadneo) | Xbox controllers over Bluetooth | By udev |
| [xone](https://github.com/dlundqvist/xone) | Xbox Wireless Adapter and wired GIP accessories | By udev |

The versions are pinned in [configs/oot-modules.conf](configs/oot-modules.conf).
Only the kernel modules are packaged, not the projects' user-space tools. The
debug kernels do not include them.

### Xbox Wireless Adapter firmware

The adapter needs Microsoft's firmware, which may not be redistributed, so it is
not in the package. Controllers on Bluetooth or a cable do not need it. Get the
files with xone's
[install/firmware.sh](https://github.com/dlundqvist/xone/blob/master/install/firmware.sh),
which puts `xone_dongle_*.bin` in `/lib/firmware`. That works on a normal Fedora
install.

On Kōon OS and other image-based systems `/usr` is read-only. Keep the files in
`/etc/firmware` and point the kernel there with the kernel argument
`firmware_class.path=/etc/firmware` (not yet tested on hardware).

### Xbox 360 controllers

Upstream xone disables `xpad`. This package does not, so Xbox 360 and XInput
controllers keep working. A wired Xbox One or Series controller may then be
taken by either driver. To always use xone for it:

```sh
echo 'blacklist xpad' | sudo tee /etc/modprobe.d/xone-no-xpad.conf
```

Upstream also disables the `mt76x2u` Wi-Fi driver. Instead, a patch here removes
the two adapter IDs from it, so MT7612U Wi-Fi adapters keep working.

## Hardware compatibility

Builds are for **x86_64** and target the generic x86-64 baseline, with no
AVX/AVX2 requirement. The same package is meant to run on modern AVX2 laptops
and on older machines such as Ivy Bridge (3rd gen Intel Core).

## Secure Boot

Copr builds are not signed with Fedora's Secure Boot key. Disable Secure Boot, or
sign `vmlinuz` with your own enrolled key (MOK), as Kōon OS's image build does.

The modules need nothing more. The build signs all of them, the added drivers
included, with `scripts/sign-file` (SHA-512) and a key generated for that build,
whose certificate is compiled into the kernel. The build fails if a driver is not
signed with it. No private key of yours goes into the source RPM, which Copr
publishes.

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
3. Fetches the drivers at their pinned commits and packs them into the SRPM.
4. Appends the config overrides to `kernel-local` and adds the patches, the
   driver build ([rpm/koon-kmods.sh](rpm/koon-kmods.sh)) and the config files in
   [files/](files) to the spec.
5. Builds the SRPM into `output/`.

[GitHub Actions](.github/workflows/build-kernel.yml) runs this on every push to
`main`, every Monday at 03:00 UTC and on demand, then submits the SRPM to Copr.
When BORE is incompatible the workflow skips cleanly. Otherwise it waits for Copr,
releases the built Fedora 45 kernel version and notifies koon-os testing.
Set KOON_DISPATCH_TOKEN with Contents write access to egehansimarikk/koon-os.
A new kernel series can break one of the pinned drivers: the Copr build then
fails, and the fix is to move its pin in `configs/oot-modules.conf`.

To build the SRPM locally on Fedora:

```sh
sudo dnf install fedpkg rpm-build rpmdevtools git curl
./scripts/build-srpm.sh
```

Set `FEDORA_BRANCH` to build from another dist-git branch.

## Credits

[Kōon OS](https://koon-os.duckdns.org) ([GitHub](https://github.com/egehansimarikk/koon-os)),
[Fedora kernel](https://src.fedoraproject.org/rpms/kernel),
[BORE](https://github.com/firelzrd/bore-scheduler) by Masahito Suzuki,
[CachyOS](https://github.com/CachyOS/kernel-patches) and the driver projects
listed above.

## License

This repository is licensed under the [GNU General Public License v3.0](LICENSE).
