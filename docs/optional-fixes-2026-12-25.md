# Optional issues fixed — 2026-12-25

Follow-up to session `ses_d5494c44effeyPiwcD5y9t5qup` and the NVMe P41 Plus
quirk fix in [nvme-p41-plus-quirk-fix-2026-12-25.md](nvme-p41-plus-quirk-fix-2026-12-25.md).

## Applied fixes

### NVMe P41 Plus (`025e:f1ab`)

- Added `nvme.quirks=025e:f1ab:dmapool_align_512` to `/etc/kernel/cmdline`.
- Updated the UEFI load options for the installed `.74d`, `.74e`, and `.74f`
  UKI boot entries while preserving BootOrder `0005,0006,0004,0007,0002`.
- Added the durable kernel source patch in
  `patches/nvme/7.4/0001-nvme-pci-add-dmapool-align-512-quirk-for-solidigm-p41-plus.patch`
  and wired `scripts/build-srpm.sh` to apply `patches/nvme/<series>/*.patch`.
- Reboot is required before the running `nvme` module uses the quirk.
- `kernel-install` also refreshed `/boot/initramfs-<version>.img`, the BLS
  entry, and the GRUB saved default; the ESP UKI is a Fedora `kernel-uki-virt`
  package artifact and was not rebuilt by that command. The UEFI Boot entries
  and `/etc/kernel/cmdline` carry the quirk for the next boot.

### maccel early initramfs load warning

- Removed the unowned `/usr/lib/modules-load.d/maccel.conf` that caused
  `systemd-modules-load` in the initramfs to try loading `maccel` before the
  root filesystem/module tree was ready.
- Verified the module still autoloads through its input-modalias alias by
  unloading it and triggering udev on the Logitech input device; it reloaded
  successfully.
- Current `.74e` UKI embeds an older initramfs copy of `maccel.conf`; the
  one-line early warning therefore remains until the next rebuilt UKI is
  booted. Real-root loading and maccel functionality are fixed now.

### IBus user service failure

- Masked `org.freedesktop.IBus.session.GNOME.service` for user `tvtuan`.
- Fcitx5 owns `org.freedesktop.IBus` and remains the active input method.
- Current failed user units: none.

### Duplicate GNOME Focus Timer extension

- Removed the duplicate packaged extension `gnome-shell-extension-focus-timer`
  (and its unused `gnome-extensions-app` dependency).
- Local SweetTooth copy `~/.local/share/gnome-shell/extensions/focus-timer@...`
  remains in place.

### DNF metadata cache

- Ran `dnf clean metadata` to clear stale cached repomd/Solv metadata.
- No DNF upgrades were performed; the Focus Timer removal above is the only
  package change.

### Post-reboot verification

- NVMe quirk active (`025e:f1ab:dmapool_align_512` in `/proc/cmdline` and
  `dmapool_align_512` in `/sys/class/nvme/nvme0/quirks`), zero
  `IO_PAGE_FAULT` events during/after the post-boot scrub.
- `verify-kernel.sh` PASSED; no failed system or user units.
- IBus GNOME session unit remains masked (`LoadState=masked`); Fcitx5 active.
- Focus Timer duplicate removed; local extension still present; no duplicate
  warning in current boot.
- DNF stale checksum warnings no longer appeared in current boot.
- One harmless early initramfs `Failed to find module 'maccel'` line remains
  only because the current ESP UKI embeds the older Fedora initramfs; maccel
  autoloaded through udev on the real root at 12:13:01 and connected to both
  Logitech input devices. Next rebuilt kernel/UKI will drop the stale
  `maccel.conf` from its initramfs.

## Reviewed but intentionally left alone

- GNOME CalendarServer / Online Accounts user D-Bus overrides and masked
  Evolution services are a deliberate earlier configuration; leave disabled
  unless calendar support is requested.
- `accounts-daemon: Unable to open /etc/tcb` is benign packaging noise
  (`tcb` is not installed/used by this system).
- HP ACPI/WMI and amdgpu PSP startup messages are firmware-level; no newer
  BIOS is available via fwupd and there are no GPU resets/MCE/thermal faults.
- Helium browser TLS handshake messages and GNOME Shell JS-number warnings are
  application/extension-level noise, not OS/kernel failures.
- GNOME D-Bus / GNOME Shell log noise is cosmetic.

## Backup

Pre-fix cmdline, UKI, initramfs, and maccel backups plus post-NVMe EFI
variable snapshots and boot-configuration output are in
`/home/tvtuan/koon-optional-fix-backup-20261225/`.
