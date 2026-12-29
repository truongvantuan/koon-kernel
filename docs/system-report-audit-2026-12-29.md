# System report audit — 2026-12-29

Verified the latest system/device report produced by OpenCode session
`ses_d5494c44effeyPiwcD5y9t5qup`:

- Report file: `/home/tvtuan/device-os-log-analysis-2026-12-29.md` (203 lines)
- Audit time: 2026-12-29 08:48–09:00 +07
- Running kernel: `7.4.0-59.koon.hp.74j.fc46.x86_64`
- Current boot: `b694cba4bd044b74924da3a8ba115096` (started 07:50:17, ~59 min
  uptime at first audit check)

No report claim was contradicted by the raw logs; the report's root-required
limitations were resolved by root-side checks. The only report that needed
action (ESP/kernel count) was fixed.

## Verification of report claims

| Report claim | Verification result |
|---|---|
| Current kernel `.74j`, UKI boot, `threadirqs`, NVMe quirk | **Confirmed** (`uname -r`, `/proc/cmdline`, `/sys/class/nvme/nvme0/quirks=dmapool_align_512`) |
| No `IO_PAGE_FAULT` in retained post-quirk boots | **Confirmed** (`journalctl -k` all retained logs → 0; current boot 0) |
| 2026-12-28 13:22–13:34 NVMe incident on `.74i`: 9 resets, 400 aborting timeouts, 90 `I/O error`, Btrfs `rd 1` | **Confirmed exactly** in boot `91a04724`: counts 9 / 400 / 90 via `journalctl -b 91a047… -k`; incident details match |
| Current Btrfs stats zero after 21:02 reset; clean scrub (193.66 GiB, 2m29s) and NVMe self-test passed | **Confirmed** (current stats all zero; saved scrub/self-test log matches; no new NVMe/Btrfs errors in current boot or boot `16fd4e…`) |
| SMART: `num_err_log_entries=349` (+235 from 114), `media_errors=0`, `critical_warning=0`, 37% used, 1119 unsafe shutdowns, 4200 cycles, 6990 h, 42 °C | **Confirmed** exactly via `nvme smart-log`; temp 42 °C |
| `.74j` total runtime ~2.6 h across two boots | **Confirmed**: boot `16fd4e` 21:02–22:44 (1 h 42 m) + current boot 07:50→ (≈1 h) ≈ 2.7 h |
| Four kernels `.74g/.74h/.74i/.74j` installed while DNF default limit is 3; ESP 79% (472/599 MiB) | **Confirmed**: 4 kernel sets, default `installonly_limit=3` (not set in `/etc/dnf/dnf.conf` → libdnf default 3), 472 MiB used / 128 MiB free |
| `xdg-desktop-portal-gnome` 12 SIGSEGV coredumps 2026-12-28 21:38–22:19, package 51.0-2.fc45; none current boot | **Confirmed**: `coredumpctl list` shows exactly 12, package `xdg-desktop-portal-gnome-51.0-2.fc45`, 0 current boot |
| PackageKit timeout at 21:01:17 | **Confirmed** in `journalctl -b 91a047`; service currently installed/inactive; boot `16fd4e` had normal packagekit exit |
| Vicinae user service active, `NRestarts=0`, cgroup ~7 GiB includes OpenCode/Helium/etc. | **Confirmed** user unit active since 07:58:29, `NRestarts=0`, MemoryCurrent ~7.1 GiB/peak 7.7 GiB; cgroup includes `opencode`, Helium/`browse` child processes; system unit lookup does not apply (it is a user unit) |
| SELinux disabled, Secure Boot disabled, firewalld broad ports `1025-65535` on Wi-Fi, no failed units | **Confirmed**: `Disabled`, `SecureBoot disabled`, `FedoraWorkstation` ports `1025-65535/tcp\|udp`, 0 failed system/user units |
| `fwupd` no updates for P41 Plus/System Firmware | **Confirmed** (`No updates available`; UEFI DB/KEK latest) |
| Current boot warnings 193 (~08:44) | **Snapshot consistent**: 215 at 08:49 as logs continued; not a discrepancy |
| Report's root-only limitations | **Resolved**: `smartctl`/`nvme`/`journalctl -k`/`/boot/efi` checked as root; no new hidden NVMe error |

Minor snapshot-only differences observed while auditing:

- The report's "active LAN listeners include Docker 6752, Docker MySQL 3307,
  Python media server 8080, port 27500" reflected the audit moment; at
  08:49 only `kiri` on 6752 remained listening from that list (other listeners
  are ephemeral/session-dependent). The security recommendation to review
  LAN exposure remains valid.
- The report's current-boot warning count and Vicinae warning line count are
  time-dependent (user session logs grow); counts match the same issue but
  not an exact fixed number later.

## Applied tweak (from report recommendation #7)

The four-kernel/ESP capacity issue was real and was fixed immediately:

- Backed up boot metadata to `/home/tvtuan/koon-cleanup-20261229/`.
- Removed the oldest `.koon.hp.74g` package set (9 packages) with `rpm -e`
  (log: `/home/tvtuan/kernel-dev/zen-audit/remove-74g-20261229.log`).
- Remaining installed 7.4 kernels: **`.74j` (default), `.74i`, `.74h`**
  (3 kernels, matching the default DNF limit).
- UEFI BootOrder automatically updated to
  `0005(.74j),0004(.74i),0000(.74h),0007,0002`.
- ESP now **359 MiB used / 241 MiB free (60%)**, down from 472/128 (79%);
  `/boot` 693 MiB used / 1.2 GiB free (38%).
- `verify-kernel.sh`: **PASSED — 105 OK, 0 WARN, 0 FAIL** before the timer
  check was added; **107 OK, 0 WARN, 0 FAIL** after both storage timers were
  installed and verified active.
- `.74g` remains rebuildable from `~/rpmbuild-7.4/RPMS/x86_64/` if ever
  needed; `.74e`/`.74f` remain removed as previously documented.

## Additional tweak applied (2026-12-29): storage monitoring timers

Implemented the report's monitoring recommendation as reproducible repo files
and installed/enabled them on the host:

- `files/storage-health/koon-storage-health.sh` installed to
  `/usr/local/libexec/koon-storage-health.sh`; `koon-storage-health.timer`
  runs daily at 04:15 (+≤15 min) and logs Btrfs device stats, NVMe SMART
  critical/media errors, NVMe `num_err_log_entries` baseline increases
  (baseline initialized at **349**), current-boot NVMe/Btrfs error lines, and
  the last scrub summary. Nonzero status on new errors.
- `koon-btrfs-scrub.timer` runs a low-priority (`Nice=19`,
  `IOSchedulingClass=idle`) weekly Btrfs scrub of `/` on Sundays 03:00
  (+≤1 h), `Persistent=true`.
- Both timers verified enabled/active (`systemctl list-timers`); initial health
  run passed with Btrfs clean, SMART `critical_warning=0`, `media_errors=0`,
  `num_err_log_entries=349` baseline, no current-boot NVMe/Btrfs errors, and
  last scrub clean. `scripts/apply-host-tuning.sh` now installs these units;
  `scripts/verify-kernel.sh` checks both timers.
- `xdg-desktop-portal-gnome` has no newer package in the configured Fedora 45
  repos (still 51.0-2.fc45); no update available to apply.

## Additional tweaks / optimizations recommended (not applied blindly)

1. **NVMe stability (highest impact, conditional):** the report correctly
   says the timeout root cause is unresolved and no new reset occurred in
   the current `.74j` boot. If any reset/timeout recurs, test APST-off under
   comparable I/O+memory load:
   `nvme_core.default_ps_max_latency_us=0` (and optionally `pcie_aspm=off
   pcie_port_pm=off` for one diagnostic boot), then regenerate the UKI/BLS
   entry. Keep current APST enabled until a recurrence; baseline `349` SMART
   error entries, Btrfs zero, 0 current-boot NVMe errors.
2. **Automate storage monitoring:** install a small `systemd` timer (e.g.
   weekly Btrfs scrub + daily SMART/Btrfs/journal check) so `read_io_errs`,
   `media_errors`, and `nvme.*timeout` events are reported before the next
   incident; the existing manual commands are in the report.
3. **Desktop stability:** update/report `xdg-desktop-portal-gnome` 51.0-2
   (12 SIGSEGV coredumps in boot `16fd4e`, none since reboot). Clear old
   coredumps after capture if disk is tight; `coredumpctl` currently holds
   ~60 MiB of portal dumps.
4. **Vicinae cleanup:** leave `KillMode=process` alone unless its child
   cgroup behavior is understood (changing it could kill launcher-spawned
   apps); a clean desktop logout/login should clear the leftover-warning
   cycle. Monitor `systemctl --user status vicinae` and its cgroup memory.
5. **Security review (unchanged, intentional decision needed):**
   `SELINUX=disabled` and Secure Boot off remain; firewalld `FedoraWorkstation`
   still exposes `1025-65535/tcp|udp` on `wlp3s0`. Review LAN listeners
   (currently kiri `0.0.0.0:6752`) and narrow firewall rules if not required
   for development.
6. **Keep the default 3-kernel rotation:** with `.74j/.74i/.74h` installed,
   DNF's default `installonly_limit=3` is now satisfied; no
   `/etc/dnf/dnf.conf` override is needed.

## Bottom line

The 2026-12-29 session report is accurate on all substantive findings,
including the high-severity NVMe timeout event, SMART/Btrfs evidence, portal
crashes, kernel/ESP state, and security posture. Its one immediately
actionable capacity issue was fixed (`.74g` removed; ESP back to 60%, 105/105
verification checks pass). The NVMe root cause remains open and conditional
APST testing/monitoring are the next meaningful steps if errors recur.
