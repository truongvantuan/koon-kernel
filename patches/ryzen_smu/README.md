# ryzen_smu local patches

Upstream: [amkillam/ryzen_smu](https://github.com/amkillam/ryzen_smu), pinned
at `d2983668300dd2a598e5a7dc40e71ce0678cc270` (version `0.1.7`).

`0001-renoir-native-sysfs-locking-compat.patch` is applied automatically by
`scripts/build-srpm.sh` to the fetched driver before it is packed into the
kernel SRPM. It targets the HP EliteDesk 405 G6 (AMD Renoir, SMU `55.95.0`,
PM table version `0x370005`, size `0x8C8`/2248 bytes) and kernel 7.4:

## What it changes

- **SMU command reliability:** replaces the upstream post-decrement retry loop
  (`while (tmp == 0 && retries--)`), which underflowed `retries` on timeout and
  could report a timed-out command as successful. A helper now polls with an
  explicit bounded decrement, checks intermediate PCI/SMN writes, and handles
  non-OK SMU responses correctly.
- **Lower polling overhead:** holds `amd_pci_mutex` once for an entire SMU
  transaction (ordered after `amd_smu_mutex`), avoiding a lock/unlock and two
  PCI config accesses worth of contention on every poll iteration, and uses
  `cpu_relax()` while polling.
- **Sysfs safety/compatibility:** bounds the binary `pm_table` show callback to
  `PAGE_SIZE`, converts text attributes to `sysfs_emit()` on modern kernels
  (with an older-kernel scnprintf fallback), removes unaligned pointer reads
  in writable attributes, and returns `-EINVAL` for malformed writes.
- **Probe/remove lifecycle:** releases the PM-table buffer on probe failure,
  returns sysfs creation errors instead of reporting probe success, resets
  optional attributes, and fully clears SMU/PM state on cleanup/rebind.
- **Renoir PM-table reliability:** marks a successful PM transfer as fresh so
  the immediately following initial read does not issue a duplicate transfer
  that the SMU can reject with `0xFD` (`CmdRejectedPrereq`), and retries
  transient `0xFD`/`0xFC` responses with a short bounded delay.
- **Renoir path:** preserves the verified Renoir PM-table lookup
  (`0x370005 -> 0x8C8` bytes) and leaves the platform mailbox descriptors
  unchanged.

The module inherits the kernel's native `-march=znver2 -mtune=znver2` flags
through Kbuild (confirmed in the 7.4 compile command).

## Test evidence (2026-12-22)

- Compiled with GCC 16.2.1 against the running
  `7.4.0-59.koon.hp.74c.fc46.x86_64` headers: no warnings/errors.
- Loaded the test build on the HP EliteDesk 405 G6: detected `Renoir`,
  SMU `55.95.0`, MP1 interface 3, PM table version `0x370005`, PM table size
  `0x8C8` (2248 bytes), and read a complete 2248-byte table.
- Reproduced the early-boot `0xFD` rejection between the probe transfer and
  the first read; after adding freshness tracking and bounded retry, 30
  consecutive load/unload cycles succeeded with PM-table attributes present
  and zero failures.
- Restored the signed packaged module afterward; the SRPM embeds the patched
  driver and `verify-kernel.sh` requires the final kernel RPM's module to keep
  its Fedora signature and BTF sections.
