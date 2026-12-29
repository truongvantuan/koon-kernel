# Zen kernel backports for Kōon

> **Stability note (2026-12-28):** `.koon.hp.74j` (these 7.4 backports synced
> with Zen `7.4/fixes` and `7.4/bbr3`, with BORE 7.1.0r2 and the slimming
> profile) is the verified default kernel; `.koon.hp.74i` and `.koon.hp.74h`
> remain installed fallbacks. `.koon.hp.74e` and `.koon.hp.74g` were rotated
> out to keep the 599 MiB ESP healthy and match the 3-kernel DNF limit. The
> earlier `.koon.hp.74f` build
> remains removed and is not reinstalled; follow-up evidence for its no-trace
> unclean boots pointed primarily to hardware/firmware and unsafe
> Super-I/O/EC/HMIF probes from the parallel BIOS session: two crashes directly
> followed raw probing, the host has a known pre-OS fan-max/no-POST/ESD fault
> on an ES CPU + unknown-SPD DIMMs with a dead CMOS battery, and original
> `.74f` passed pstore/NMI-armed CPU/futex, zstd zram randrw, and 3 GB zram
> swap stress with zero kernel warnings. `.74i` passed the same follow-up
> boot/verification checks with `/proc/bore` active, and `.74j` boots cleanly
> with the same BORE/backports plus the slimming config. See
> [docs/kernel-74j-build-install-verification-2026-12-28.md](../../docs/kernel-74j-build-install-verification-2026-12-28.md),
> [docs/kernel-74i-build-install-verification-2026-12-27.md](../../docs/kernel-74i-build-install-verification-2026-12-27.md),
> and [docs/crash-investigation-2026-12-24.md](../../docs/crash-investigation-2026-12-24.md).

Selected patches from the upstream [zen-kernel](https://github.com/zen-kernel/zen-kernel)
repository, kept separate from the Linux-tkg selection so provenance and
adaptations stay clear. All patches in this directory are applied by
`scripts/build-srpm.sh` after BORE and the Linux-tkg patches, in filename order.

The audit, applicability checks, and excluded features are documented in
[docs/zen-kernel-audit-2026-12-23.md](../../docs/zen-kernel-audit-2026-12-23.md).

## Linux 7.4 (`patches/zen-kernel/7.4/`)

Upstream baseline inspected 2026-12-26: `7.4/main` at `87b69755` and feature
branches `7.4/fixes` `9ebf785e3c`, `7.4/bbr3` `0451bf49c4`, `7.4/zen-sauce`
`753a56fe8d`. The selected patches are 7.4 rebases of the previously audited
Zen `7.3/fixes` and `7.3/bbr3` backports, with local 7.4 adaptations below.

| Patch | Upstream source | Purpose | 7.4 adaptation |
| --- | --- | --- | --- |
| `0001-mm-zswap-drop-stale-zero-folio-entry.patch` | `7.4/fixes` `23a5c5b630f7` | Drop stale zswap entry when a zero-filled folio is written out (prevents old zswap data from being resurrected) | Adapted to 7.4 range API `zswap_invalidate(type, offset, nr_entries)`; captures `entry = folio->swap` before `swap_zeromap_folio_set()` |
| `0002-mm-swap-fix-large-swapin-across-extents.patch` | `7.4/fixes` `6cc2b2bab31c` | Restrict large synchronous swap-in to block-device swap (`SWP_BLKDEV`); fixes cross-extent disclosure/corruption with swap files | Applies with context offsets |
| `0003-mm-swap-account-synchronous-reads.patch` | `7.4/fixes` `d3b8318c6b91` | Account synchronous swap reads as memory stall / swap-in delay (PSI and delayacct) | Applies with context offsets |
| `0004-mm-swap-keep-pressure-window-open-across-batch.patch` | `7.4/fixes` `cfe403d95037` | Keep the swap-in pressure window open across batched async reads | Depends on 0002/0003; applies with offsets |
| `0005-ftrace-speed-up-module-enable.patch` | `7.4/fixes` `9ebf785e3c03` | Binary-search a module's sorted symbol addresses during `ftrace_module_enable()` instead of rescanning per record (large modules such as amdgpu load much faster) | Uses 7.4's rename `is_ignored_kernel_symbol()` in place of `is_mapping_symbol()` |
| `0006-zram-redesign-zcomp-v7.patch` | `7.3/zram-zcomp-v7` head `ce9946ecb9f3` (16 commits, Sergey Senozhatsky) | Split compression/decompression streams, shared decompression contexts, bounce buffer for spanning objects, singleton recompression context, and backend dictionary/allocation fixes | Kept 7.4's scatterlist zsmalloc read API, `time64_t` idle tracking and seq_file `block_state`; dropped a duplicate `struct scatterlist;` forward declaration |
| `0007-net-tcp-add-bbr3-congestion-control.patch` | `7.4/bbr3` `10fbba8dbfc5` + `0451bf49c498` | Add BBRv3 as an additional selectable TCP congestion control | Kept 7.4's `tso_segs` callback plumbing, `clamp_t()`/`READ_ONCE()` TSO sizing, BPF TCP ops flags, `rcv_collapse_credit` reset and ECN hook placement; included the `7.4/bbr3` `bbr3_tso_segs()` `mss_now == 0` guard; merged the Fedora `ROCCET` and Zen `BBR3` Makefile lines; renamed BBR3's BTF kfuncs/set (`bbr3_*`, `tcp_bbr3_check_kfunc_ids`) so BBR and BBR3 can both be built in |

### zram-zcomp-v7 commits included in `0006`

The combined backport contains these upstream commits, in order:

1. `200f8f1d7d74` zram: convert to SG-list zsmalloc object read API
2. `70af1e08c940` zram: prefix backends printk-s
3. `7fca813df8e8` zram: remove debugfs entry on init failure
4. `e5280adba1b7` zram: reset writeback state in zram_reset_device()
5. `4243a30ac08c` zram: move mark_slot_accessed() under existing slot lock sections
6. `a8abcd502ea6` zram: remove stale WARN_ON() from zram_read_page()
7. `3a7e7124be3a` zram: zstd: do not allocate empty C/D-dictionaries
8. `b793291da5be` zram: lz4hc: pre-initialize dictionary stream in setup_params
9. `a41e2b727fe8` zram: lz4: use LZ4_decompress_safe_usingDict()
10. `9042aad4d836` zram: lz4hc: use LZ4_decompress_safe_usingDict()
11. `1c53ab18aa4f` zram: zstd: do not use kvzalloc() for zstd allocations
12. `b3a9350c3481` zram: split zcomp into separate R/W streams
13. `8250b85394f8` zram: introduce shared decompression streams
14. `c232ff813b96` zram: allocate bounce buffer for spanning objects
15. `b62d39286990` zram: borrow idle decompression streams in exclusive mode
16. `ce9946ecb9f3` zram: use a singleton compression context for recompression

The series commit messages report substantial worst-case read-latency and
throughput gains on zstd/lz4 zram (for example 391k -> 1,064k read IOPS and
3.2 s -> 5.9 ms maximum read latency in the exclusive-zstd priority-inversion
test) plus per-context memory savings. This host uses zram with zstd swap.

### BBRv3 configuration

`configs/koon-overrides-7.4.config` sets `CONFIG_TCP_CONG_BBR3=y` so the
algorithm is available, while `CONFIG_DEFAULT_BBR=y`,
`# CONFIG_DEFAULT_BBR3 is not set` and `CONFIG_DEFAULT_TCP_CONG="bbr"` keep
BBR as the default. (The unset choice line is required because Fedora's
`process_configs.sh` rejects unset new symbols in `%prep`.) Select BBRv3 only
after local benchmarking:

```sh
sysctl net.ipv4.tcp_available_congestion_control
sudo sysctl net.ipv4.tcp_congestion_control=bbr3
```

## Not included (Linux 7.4 audit)

- `7.3/mglru-fg-v4` (33 commits): experimental MGLRU frequency-guided
  promotion; 10 conflicting hunks across 22 mm files against 7.4. Not enabled
  without a native 7.4 rebase and memory-pressure benchmarks.
- `7.3/zswap-contention-v4` (3 commits): contention reduction for zswap
  compression/decompression requests; zswap is not the active swap device on
  this host (zram is).
- `7.3/prjc` (120 commits): Project-C PDS/BMQ scheduler branch; mutually
  exclusive with the BORE scheduler selected for this kernel.
- Zen `7.3/zen-sauce` options already covered or optional: Linux-tkg already
  carries the equivalent evdev `call_rcu` and inlined `finish_task_switch`
  patches; `threadirqs` is built in through `CONFIG_CMDLINE`; max map count,
  swap readahead and THP defrag are set by the Kōon profile; optional
  single-machine tradeoffs (split-lock mitigation off, timer slack 0, Kyber/BFQ
  defaults, ACS override, VHBA, userns sysctls) are left off or can be set at
  runtime. See the audit document for the full matrix.
