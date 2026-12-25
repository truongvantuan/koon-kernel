# NVMe P41 Plus IO_PAGE_FAULT fix — 2026-12-25

Finding reviewed from session `ses_d5494c44effeyPiwcD5y9t5qup`: the
Solidigm P41 Plus NVMe controller (`025e:f1ab`, DRAM-less/HMB) was producing
recurring AMD-Vi `IO_PAGE_FAULT` events on Linux 7.4 (`7.4.0-59.koon.hp.74e`
and `.74f`). Linux 7.4 has `NVME_QUIRK_DMAPOOL_ALIGN_512` for other DRAM-less
drives but did not include `025e:f1ab`.

## Kernel patch

Added:

`patches/nvme/7.4/0001-nvme-pci-add-dmapool-align-512-quirk-for-solidigm-p41-plus.patch`

It adds the PCI ID to `nvme_id_table` in `drivers/nvme/host/pci.c` with
`NVME_QUIRK_DMAPOOL_ALIGN_512`. `scripts/build-srpm.sh` now applies
`patches/nvme/<series>/*.patch` with the other selected patches. This takes
effect in the next 7.4 kernel rebuild.

## Immediate host workaround (applied 2026-12-25)

- Added `nvme.quirks=025e:f1ab:dmapool_align_512` to `/etc/kernel/cmdline`.
- Updated UEFI load options for the installed `.74d`, `.74e`, and `.74f` UKI
  entries (Boot0004/0005/0006) using the `kernel-bootcfg` library, preserving
  BootOrder `0005,0006,0004,0007,0002`.
- Backup of the pre-change cmdline/boot configuration is in
  `/home/tvtuan/koon-optional-fix-backup-20261225/`.

Confirmed after applying:

- `/etc/kernel/cmdline` contains the quirk.
- `kernel-bootcfg --show` shows the quirk in all three UKI boot entries.
- BootOrder is unchanged and BootCurrent remains `0005`.
- A reboot is required for the running `nvme` module to receive the quirk;
  after reboot verify `/proc/cmdline`, `/sys/module/nvme/parameters/quirks`,
  and zero new `IO_PAGE_FAULT` events.
- Run a fresh `btrfs scrub` and `btrfs device stats /` after the reboot
  because the last clean scrub predates the final Dec 24 faults.

Do not permanently use `iommu=pt` or disable the IOMMU; that can hide the
over-read without eliminating corruption risk.

## Post-reboot verification (2026-12-25 12:13–12:18 +07)

- Booted `7.4.0-59.koon.hp.74e.fc46.x86_64`, `BootCurrent 0005`, unchanged
  BootOrder `0005,0006,0004,0007,0002`; GRUB default now `.74e`.
- `/proc/cmdline` contains `nvme.quirks=025e:f1ab:dmapool_align_512`.
- `/sys/module/nvme/parameters/quirks` = `025e:f1ab:dmapool_align_512`.
- `/sys/class/nvme/nvme0/quirks` = `dmapool_align_512`.
- Current boot `IO_PAGE_FAULT` count: **0** through the post-boot scrub.
- `scripts/verify-kernel.sh`: **PASSED** with the NVMe cmdline and module
  quirk checks both OK.
- Fresh Btrfs scrub: 154.58 GiB at 1.39 GiB/s, 1m51s, **no errors found**;
  `btrfs device stats /` all zero.
- NVMe SMART unchanged: `critical_warning=0`, `media_errors=0`,
  `num_err_log_entries=114`, `percentage_used=37%`, `unsafe_shutdowns=1119`;
  temperature rose to 76 °C during scrub with zero warning/critical
  temperature time events (settling to 64 °C afterward).
