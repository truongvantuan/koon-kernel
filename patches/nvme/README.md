# Local NVMe patches

Device-specific NVMe fixes applied during the SRPM build, in filename order.
Kept separate from Linux-tkg and Zen backports so the local hardware rationale
and upstream applicability stay clear.

`scripts/build-srpm.sh` applies `patches/nvme/<series>/*.patch` after the
Fedora redhat patch, BORE, Linux-tkg, and Zen patches.

## Linux 7.4 (`patches/nvme/7.4/`)

### `0001-nvme-pci-add-dmapool-align-512-quirk-for-solidigm-p41-plus.patch`

Adds the Solidigm P41 Plus (`025e:f1ab`, DRAM-less/HMB) to `nvme_id_table` with
`NVME_QUIRK_DMAPOOL_ALIGN_512` in `drivers/nvme/host/pci.c`.

Linux 7.4 already carries this quirk for other DRAM-less/HMB drives
(`1217:8760`, `1344:5410`, `1344:6004`, `1e0f:0032`, `1cc4:6b04`), but not for
`025e:f1ab`. On this HP EliteDesk 405 G6 the missing quirk appears as recurring:

```text
nvme 0000:05:00.0: AMD-Vi: Event logged [IO_PAGE_FAULT domain=0x0003 ...]
```

The quirk forces 512-byte dmapool alignment for the controller's PRP-list
reads. It is a data-integrity fix; do not disable the IOMMU or use `iommu=pt`
as a permanent workaround.

### Immediate host workaround for existing kernels

Until a rebuilt kernel includes the patch, add the equivalent module parameter
to `/etc/kernel/cmdline` and the active UEFI UKI boot entries:

```text
nvme.quirks=025e:f1ab:dmapool_align_512
```

After reboot verify:

```sh
grep -o 'nvme.quirks=[^ ]*' /proc/cmdline
cat /sys/module/nvme/parameters/quirks
journalctl -k -b | grep -c IO_PAGE_FAULT
```

Then run a fresh Btrfs scrub and inspect SMART/device stats.
