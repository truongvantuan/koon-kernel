# zen-kernel audit for Linux 7.4 — 2026-12-23

> **Update 2026-12-24:** the integrated `.koon.hp.74f` kernel was quarantined
> after no-trace unclean boots; boot order restored to stable `.koon.hp.74e`
> (default) and `.koon.hp.74d` (fallback). Further investigation found the
> crashes correlated with unsafe Super-I/O/EC/HMIF probes from the parallel
> BIOS session and a pre-existing hardware pre-OS fan-max/no-POST/ESD fault
> (ES CPU, unknown-SPD DIMMs, dead CMOS battery); original `.74f` then passed
> pstore/NMI-armed CPU/futex, zstd zram randrw and 3 GB swap stress with zero
> kernel warnings. Root cause is not proven to be a kernel regression. See
> [crash-investigation-2026-12-24.md](crash-investigation-2026-12-24.md) and
> [bios-config-2026-12-24.md](bios-config-2026-12-24.md). The verification
> below is historical.

Read-only inspection of `https://github.com/zen-kernel/zen-kernel` against
this repository's prepared Linux 7.4 tree (Fedora rawhide `31d20d1`
= 7.4.0-59, BORE 7.1.0r2, selected Linux-tkg patches). Upstream working trees
were only fetched into scratch directories; local source/build files were
changed only for the selected, documented backports.

## Upstream state

- Default branch: `7.3/main`, head `57c484ea6b30` ("Merge tag 'v7.3.10' into
  7.3/main", 2026-12-19). Latest tag: `v7.3.10-zen1` (`6cd4d87cde21`).
- **No 7.4 branch exists yet.** `master` is `7.4.0-rc7` vanilla
  (`VERSION=7 PATCHLEVEL=4 SUBLEVEL=0 EXTRAVERSION=-rc7`) and has no zen
  patch stack. All relevant branches are based on Linux 7.3
  (`c03c1a14507d`).
- Branches inspected: `7.3/zen-sauce`, `7.3/fixes`, `7.3/bbr3`,
  `7.3/mglru-fg-v4`, `7.3/zram-zcomp-v7`, `7.3/zswap-contention-v4`,
  `7.3/prjc`, `7.3/main`, `master`.
- `7.3/main` merges `7.3/bbr3`, `7.3/prjc`, `7.3/mglru-fg-v4`, `7.3/fixes`
  and `7.3/zen-sauce`. Combined feature diffs were generated from
  `c03c1a14507d` and checked against the prepared 7.4 tree.

## Integrated backports

All are in `patches/zen-kernel/7.4/` and documented in
[patches/zen-kernel/README.md](../patches/zen-kernel/README.md).

| Upstream commit(s) | Branch | Summary | Disposition / adaptation |
| --- | --- | --- | --- |
| `1098ae7035` | `7.3/fixes` | zswap: drop stale entry when writing out a zero-filled folio | **Integrated (`0001`)**; adapted to 7.4's range API `zswap_invalidate(type, offset, nr_entries)` |
| `47313297c3` | `7.3/fixes` | swap: fix large swap-in across swap-file extents (`SWP_BLKDEV` check) | **Integrated (`0002`)**; compiles in 7.4 |
| `09299358b3` | `7.3/fixes` | swap: account synchronous reads as memory stall | **Integrated (`0003`)**; compiles in 7.4 |
| `619e915180` | `7.3/fixes` | swap: keep swap-in pressure window open across a batch | **Integrated (`0004`)**; depends on 0002/0003, compiles in 7.4 |
| `378ee07e5b` | `7.3/fixes` | ftrace: binary-search module symbols in `ftrace_module_enable()` | **Integrated (`0005`)**; adapted `is_mapping_symbol()` to 7.4's `is_ignored_kernel_symbol()`; compiles |
| `ce9946ecb9f3` + 15 ancestors | `7.3/zram-zcomp-v7` | zram R/W stream split, shared decompression contexts, bounce buffer, singleton recompression context, backend fixes | **Integrated (`0006`)**; 7.4 already has scatterlist zsmalloc reads, `time64_t` idle tracking and seq_file `block_state`; kept those, resolved 9 small 3-way conflicts, dropped duplicate forward declaration |
| `8cf22fefe701`, `290831ab47f6` | `7.3/bbr3` | BBRv3 TCP congestion control | **Integrated (`0007`)**; kept 7.4's `tso_segs` callback plumbing, TSO clamp/READ_ONCE logic, BPF TCP ops flags and ECN hook placement; merged the Fedora `ROCCET` and Zen `BBR3` Makefile lines; built in as selectable `bbr3` (`CONFIG_TCP_CONG_BBR3=y`, `# CONFIG_DEFAULT_BBR3 is not set`), default remains `bbr` until benchmarked; renamed BBR3's BTF kfunc set/functions to `tcp_bbr3_check_kfunc_ids`/`bbr3_*` because upstream's identical names make `resolve_btfids` fail when BBR and BBR3 are both built in |

Evidence for the zram series is in the series cover letter (included in
`0006` and summarized in `patches/zen-kernel/README.md`): e.g. exclusive-zstd
read IOPS 391k -> 1,064k and maximum read clat 3.2 s -> 5.9 ms; lz4 writer vs
reader 642k -> 1,472k IOPS and 2.4 s -> 5.7 ms; plus lower zstd/lz4 memory
use. The swap fixes include a cross-extent disclosure/corruption fix and a
stale-zswap-data corruption fix; they are correctness/security patches, not
tuning guesses.

## `7.3/fixes` commits not integrated

| Commit | Summary | Why not integrated |
| --- | --- | --- |
| `96e5293ba7` | drm/i915/dp: wake DPRx for eDP | No Intel GPU in the HP 405 G6 (AMD Renoir iGPU only) |
| `a02aad84ac` | mm/mglru: don't use stack pointers when walking PUD/PMD tables | **Already in 7.4**: `mm/vmscan.c` already passes `pmd + i` to `walk_pte_range()` and `pud + i` to `walk_pmd_range()` |
| `19365a2fb4` | mm/vmscan: update `NR_ISOLATED` in MGLRU `evict_folios()` | **Already in 7.4**: `evict_folios()` already updates `NR_ISOLATED_ANON + type` on isolate and release |
| `410c32b577` | zram: fix short reads from `block_state` | **Already in 7.4**: 7.4 has the newer seq_file `zram_block_state_*` implementation replacing the old short-read code |

## `7.3/zen-sauce` matrix

30 `ZEN:` commits were inspected. Applicability was checked against the
prepared 7.4 tree; most non-applying ones are either already covered, purely
documentation, or intentionally optional.

| Commit(s) | Topic | Disposition |
| --- | --- | --- |
| `53cd61cb0e` | evdev: `call_rcu` when detaching client | Already carried as Linux-tkg `0002` (code identical to Zen apart from patch index line) |
| `74ea29b37e` | sched/core: inline `finish_task_switch()` and subfunctions | Already carried as Linux-tkg `0003` (older rebased version) |
| `8af0334110` | make `threadirqs` default | Covered by `CONFIG_CMDLINE="threadirqs"` in the 7.4 config |
| `dd60e10c55` | default max map count `INT_MAX - 5` | Covered at runtime/packaging by `vm.max_map_count=2147483642` (`files/sysctl.d/98-koon-kernel.conf`, host sysctl) |
| `d209cf98ab` | MGLRU background THP reclaim (`defer+madvise`) | 7.4 source already defaults to `defer+madvise`; host THP tmpfiles also sets it |
| `036c8718fd` | disable swap-in readahead (`page_cluster=0`) | Host runtime sets `vm.page-cluster=0`; no kernel default needed |
| `5edcef369b` | tune EEVDF for interactivity | Not applicable: BORE is the selected scheduler (`CONFIG_SCHED_BORE=y`, `MIN_BASE_SLICE_NS=2000000`); patch conflicts with BORE/fair context |
| `bf1b4f5943` | disable AVX2 and tree vectorization | Effective no-op here: kernel build emits `-mno-sse -mno-mmx -mno-sse2 -mno-3dnow -mno-avx -mno-sse4a`; `objdump` of `fair.o`, `core.o`, `slub.o` had zero `%xmm/%ymm/%zmm` instructions |
| `4d121fa1ac` | tune ondemand governor | Host uses `amd-pstate-epp` + `performance` governor, not ondemand |
| `352db0cf3a`, `693d40e139` | Kyber/BFQ default elevators | Not adopted: NVMe currently uses `[none]` and host tuning is designed around it; optional experimental tradeoff |
| `20727b0f3d` | block: clean up `elevator_set_default()` | Applies cleanly, but only useful with Kyber/BFQ defaults; harmless optional cleanup not needed |
| `0ead6520e3` | split-lock mitigation default off | Single-user desktop option only; left at default `kernel.split_lock_mitigate=1` (can be overridden with sysctl) |
| `07c981788f` | default timer slack 0 (new 2026-12-16) | Would trade idle power/interrupts for sub-50us timer precision; left optional/unintegrated pending local measurement |
| `390b019bba` | x86-64 ISA level Kconfig option | Optional; explicit `KOON_CPU=znver2` already selects the desired ISA and `X86_NATIVE_CPU` stays off |
| `9167cc4026` | intel-pstate `enable` parameter | Not relevant (AMD Renoir) |
| `6fa021a547` | amdgpu `min_power_limit` override | Optional; host keeps amdgpu DPM high; not required |
| `7dbcb64719` | ACS override support | Security-reducing VFIO option; not needed |
| `8e9f51ccde` | VHBA driver | Optional CDEmu support; not needed |
| `3657478046`, `54057768f7` | unprivileged userns clone knob / sysctl | Optional security tradeoff; no need |
| `01d3a9cef9` | Kconfig PREEMPT_RT expert dependency | RT-only cleanup |
| `f41afe67ac`, `b832336b4c` | restore O3 config option / ZEN branding | O3 remains opt-in via `KOON_O3=1` (incompatible with `znver2` + sched_ext BTF on GCC 16); branding not relevant |
| `d9f25aa599` | remove schedutil dependency on Intel/AMD P-state | Config already pins `CONFIG_CPU_FREQ_GOV_SCHEDUTIL=y` and uses `amd-pstate-epp`; no runtime change |
| `b855a9a1cc`, `707397689e`, `23bdcb314b`, `7871c8a62f` plus docs/yield/sleep-credit commits | ZEN_INTERACTIVE base/config docs | Not enabled as a bundle; selected pieces are handled individually above |

## Feature branches not integrated

| Branch | Size / commits | Reason |
| --- | --- | --- |
| `7.3/mglru-fg-v4` | 33 commits, 22 files, +1094/-522 | Experimental MGLRU frequency-guided promotion. `git apply` had 10 hunk failures across 7.4's newer mm code; needs native rebase and reclaim benchmarks. Not default. |
| `7.3/zswap-contention-v4` | 3 commits, 2 files, +114/-61 | Separates zswap compression/decompression requests. Host uses zram swap; zswap is not enabled (`# CONFIG_ZSWAP_DEFAULT_ON is not set`), so little immediate value. |
| `7.3/prjc` | 120 commits, 47 files, +11942/-33 | Project-C PDS/BMQ alternative scheduler; mutually exclusive with BORE, which already won local scheduler benchmarks against sched_ext options. |

## Verification notes

- Prepared-tree test of combined `7.3/bbr3`: the original 7.3-based branch
  diff touched 19 files; 9 conflict sites were resolved by preserving 7.4 TCP
  changes and taking only BBR3 additions. `net/ipv4/` compiled cleanly (all
  BBR3/tcp objects, including the new `tcp_bbr3.c`).
- Prepared-tree test of combined `7.3/zram-zcomp-v7`: 10 files; conflicts in
  `zcomp.c`, `zcomp.h`, `zram_drv.c` were only 7.4's newer API and type
  context; resolved files match Zen's final zram backend files apart from
  retained 7.4 time64/seq_file code. The full `drivers/block/zram/` directory
  compiled and linked cleanly.
- The four swap patches compiled cleanly (`mm/page_io.o`, `mm/memory.o`);
  `kernel/trace/ftrace.o` compiled cleanly. The first swap patch needed the
  documented 7.4 range-API adaptation above; the original per-page
  `zswap_invalidate(entry)` call does not exist in 7.4.
- `patches/zen-kernel/7.4/` patches are applied by `build-srpm.sh` after BORE
  and Linux-tkg. The rebuilt `.koon.hp.74f` SRPM lists Patch1004-Patch1010 and
  `ApplyOptionalPatch` for all seven; the generated `kernel-local` contains
  `CONFIG_TCP_CONG_BBR3=y` while `CONFIG_DEFAULT_BBR=y` and
  `# CONFIG_DEFAULT_BBR3 is not set`.
- Full-build checks and fixes:
  - Fedora `process_configs.sh` initially failed `%prep` with
    `Found unset config items ... CONFIG_DEFAULT_BBR3=n`; fixed by pinning
    `# CONFIG_DEFAULT_BBR3 is not set` in `configs/koon-overrides-7.4.config`.
  - `resolve_btfids` failed during BTF generation because `tcp_bbr.c` and
    `tcp_bbr3.c` both defined `BTF_KFUNCS_START(tcp_bbr_check_kfunc_ids)` and
    kfuncs named `bbr_init`, `bbr_main`, etc. Renaming the BBR3 set and its
    ten BTF-exposed functions to `bbr3_*` / `tcp_bbr3_check_kfunc_ids` fixed
    it; an incremental relink/BTF generation produced `vmlinux`/`bzImage`.

## Final build and boot verification (2026-12-23)

- Final `.koon.hp.74f` RPM build completed successfully with the seven Zen
  backports, BORE 7.1.0r2, `znver2`, zstd modules, and patched `ryzen_smu`:
  14 RPMs produced under `~/rpmbuild-7.4/RPMS/x86_64/` and SRPM at
  `output-7.4/kernel-7.4.0-59.koon.hp.74f.fc46.src.rpm`.
- Installed side-by-side (non-debuginfo packages); `.koon.hp.74e` and
  `.koon.hp.74d` remain installed as BootOrder fallbacks. New UKI
  `Boot0006` (`7.4.0-59.koon.hp.74f.fc46.x86_64`) booted successfully;
  `BootOrder: 0006,0005,0004,0000,0003`.
- Running kernel: `7.4.0-59.koon.hp.74f.fc46.x86_64`; `threadirqs` present;
  `kernel.sched_bore=1`; `CONFIG_TCP_CONG_BBR3=y` with default `bbr`;
  `tcp_available_congestion_control` = `reno bbr bbr3 cubic`.
- Live BBRv3 check: set `net.ipv4.tcp_congestion_control=bbr3`, completed a
  loopback TCP exchange, and restored the default `bbr`.
- zram active on `/dev/zram0` (zstd, 8 GiB) with successful compressed swap
  statistics; `ryzen_smu` loaded (0.1.7, signed SHA-512, `.BTF`/`.BTF.base`).
- `scripts/verify-kernel.sh`: **PASSED — 84 OK, 0 WARN, 0 FAIL** (including the
  optional Zen/Btrfs/BBR3 check added for 7.4).
