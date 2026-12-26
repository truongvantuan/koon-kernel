# Upstream update audit — 2026-12-26

Read-only follow-up to `upstream-update-audit-2026-12-24.md`. Remote metadata
was queried with GitHub API/`git ls-remote` and raw upstream files; no working
tree, tracked source, patch, installed package, build output, or boot entry was
changed.

## Local baseline

- Running kernel: `7.4.0-59.koon.hp.74g.fc46.x86_64` (installed build from
  `0d6fcca`); cmdline includes `threadirqs` and
  `nvme.quirks=025e:f1ab:dmapool_align_512`.
- Installed fallbacks: `.koon.hp.74e` and `.koon.hp.74d`; `.koon.hp.74f`
  remains removed/quarantined with its full backup retained.
- Local `koon-kernel` baseline: `main` / `origin/main` at `0d6fcca92758`;
  `upstream/main` (`egehansimarikk/koon-kernel`) at `878a1ab8346a` (last push
  2026-12-21). No new upstream repository commits.
- Kernel pin: Fedora rawhide `31d20d1a1e0ddceee8aafa6519821a9fc486b746`
  (`kernel-7.4.0-59`). BORE pin: stable `7.0.6` (upstream commit `84da188d86`);
  testing `7.1.0r2` (`09d41733c4`) remains quarantined with `.74f`.
- Build clones: `build-7.4/kernel` at `31d20d1`, `build-7.4/bore` at
  `09d4173`, `build-7.4/cachyos` at `54512f7`, `resources/kernel` at
  `1d0e057` (7.3.9).

## Changes since the 2026-12-24 audit

| Upstream | Current latest | Since 2026-12-24 | Assessment / action |
|---|---|---|---|
| Linux kernel.org | mainline **7.4**; stable **7.3.11**; no `7.4.y` point release | No change | No 7.4 stable point release yet; keep the verified 7.4.0-59 baseline. |
| Fedora `rawhide` | `f4e64f9c663a` `kernel-7.5.0-0.rc0.261224ga79543c10b20.3` (7.5-rc0 snapshot) | Moved from the 12-23 7.5-rc0 snapshot; still `specversion 7.5.0`, `patchlevel 5`, tarfile `7.4-20045-ga79543c10b20` | **No new 7.4 build.** Rawhide is still 7.5-rc0 and BORE has no 7.5 patch; keep `KOON_FEDORA_COMMIT=31d20d1`. |
| Fedora `f45` | `63d1933c5952` `kernel-7.3.11-300` | No change | Only relevant to a 7.3 fallback rebuild; not used by running 7.4. |
| BORE (`firelzrd/bore-scheduler`) | main `09d41733c4` **7.1.0r2 (testing)**; stable `84da188d86` **7.0.6** | **No new commits or tags** | No action. Stable BORE remains 7.0.6; `.74f`/testing remains quarantined. |
| Zen kernel (`zen-kernel/zen-kernel`) | New `7.4/main` `87b69755` (Linux 7.4); `7.4/fixes` **`9ebf785e3c`**; `7.4/bbr3` **`0451bf49c4`**; `7.4/zen-sauce` **`753a56fe8d`** | **Yes — 7.4 feature branches now exist** (rebased/published 2026-12-25/26) | Two small deltas in our selected backports; both are next-build sync items, not rebuild triggers. Details below. |
| CachyOS kernel-patches | `54512f714f` (2026-12-21) | **No new commits** | No action. |
| Linux-tkg (`Frogging-Family/linux-tkg`) | `b94daa14ec` (2026-12-26 cache update) | `d090b03ce1` (2026-12-25) added `0009-prjc.patch` for 7.4; `6f2a3d7ffe` (2026-12-23) updated `0001-bore.patch`; `b94daa14ec` refreshed `last-successful-check` copies | **Our selected Linux-tkg patches are unaffected.** Changed files are only `0009-prjc.patch`, `0001-bore.patch`, and last-successful-check copies. PRJC is mutually exclusive with BORE; BORE is pinned from upstream `7.0.6`. |
| ryzen_smu (`amkillam/ryzen_smu`) | `d298366830` (2026-08-15) | No change | No action. |
| Kōon OS (`egehansimarikk/koon-os`) | `760fc5133b` (2026-12-25) | Mesa multilib/Nvidia packaging and docs updates | Not kernel-profile relevant; no kernel patch/action. |
| Clear Linux kernels | archived (2025-08-11) | No change | No action. |

## Zen 7.4 branch assessment

### `7.4/fixes` (`9ebf785e3c`, 5 commits)

The five commits correspond exactly to our `patches/zen-kernel/7.4/0001`–`0005`
backports (swap/zswap fixes and ftrace module-enable speedup). Comparing diff
content:
- `0002`–`0005`: identical diff hunks to current upstream (only line-number
  offsets, blob hashes, and patch metadata differ).
- `0001` (`mm/zswap: drop the stale zswap entry of a zero folio`, `23a5c5b630f7`):
  upstream now captures `swp_entry_t entry = folio->swap` before
  `swap_zeromap_folio_set(folio)` and passes `entry` to `zswap_invalidate()`.
  Our `.74g` patch reads `folio->swap` after `swap_zeromap_folio_set()`.
  The folio is locked and in the swap cache, and `swap_zeromap_folio_set()`
  does not modify `folio->swap`; therefore the built `.74g` behavior is
  equivalent today, and zswap is disabled on this host (`zswap.enabled=N`).
  **Next build:** sync the one-line `entry` capture for upstream parity.

### `7.4/bbr3` (`0451bf49c4`, 2 commits)

It contains `10fbba8dbfc5` (`tcp/bbr3: add BBRv3 congestion control`) plus
`0451bf49c498` (`bbr: Fix bbr name to bbr3`). Compared with local `0007` after
normalizing our deliberate `bbr3_*`/`tcp_bbr3_check_kfunc_ids` BTF-collision
rename adaptation:
- `.name = "bbr3"` is already present in our `.74g` patch (confirmed live:
  `tcp_available_congestion_control = reno bbr bbr3 cubic`, default `bbr`).
- The only substantive delta is the new guard in the TSO kfunc:
  `u32 mss_now` signature and
  `if (unlikely(!mss_now)) return sock_net(sk)->ipv4.sysctl_tcp_min_tso_segs;`.
  This protects BPF callers passing `mss_now == 0`.
- Host default is `bbr`; BBR3 is selectable but not active and no loaded BPF
  program calls its kfuncs. **Next build:** fold in the guard while keeping our
  BTF-collision rename adaptation needed because Fedora 7.4 builds both BBR and
  BBR3.

### `7.4/zen-sauce` (`753a56fe8d`, 30 commits)

The branch now exists for 7.4 and mirrors the previously audited 30-commit
`ZEN:` set (branding, VHBA, ACS override, O3 restore option, AVX2/vectorization
disable, evdev `call_rcu`, userns knobs, schedutil dependency, intel-pstate
parameter, max_map_count, preempt RT cleanup, `finish_task_switch` inline,
amdgpu min_power_limit, threadirqs default, x86-64 ISA level, elevator cleanup,
and the `ZEN_INTERACTIVE` config/tuning commits including timer slack 0).
No feature outside the existing `zen-kernel-audit-2026-12-23.md` matrix.
Covered/optional/excluded dispositions remain unchanged; do not enable
speculative bundles (timer slack 0 remains optional/unmeasured; BORE remains
the scheduler).

No `7.4/mglru-fg-v4`, `7.4/zswap-contention-v4`, `7.4/prjc`, or
`7.4/zram-zcomp-v7` branches exist yet; the existing 7.3 counterparts remain
unchanged/not selected (zram-zcomp-v7 is already carried in `0006`).

## Conclusion and follow-up

1. **No rebuild or boot change is warranted.** The running `.koon.hp.74g`
   remains the verified default; `.74e` and `.74d` remain fallbacks. Do not
   re-enable `.74f` or BORE 7.1.0r2.
2. **Next kernel rebuild:** update `patches/zen-kernel/7.4/0001` to capture
   `entry` before `swap_zeromap_folio_set()` and `0007` to add the `mss_now == 0`
   guard/`u32` type from current `7.4/bbr3`, preserving the local `bbr3_*` BTF
   rename adaptation. Rebuild with a new build ID and re-run full verification
   rather than modifying the installed `.74g` artifacts.
3. **Future base-kernel move:** wait for a real 7.4.y release/Fedora 7.4 update
   and a compatible BORE patch before moving off Fedora pin `31d20d1`; do not
   build rawhide 7.5-rc0 without a 7.5 BORE patch.
4. Keep the current Wi-Fi/Bluetooth/display/NVMe host profile and boot order
   unchanged.

## Follow-up (same day)

Both 7.4 sync items were integrated into
`patches/zen-kernel/7.4/0001-mm-zswap-drop-stale-zero-folio-entry.patch` and
`patches/zen-kernel/7.4/0007-net-tcp-add-bbr3-congestion-control.patch`, then
built, installed, booted, and verified as `.koon.hp.74h` with `.74g`/`.74e`
fallbacks. See
[kernel-74h-build-install-verification-2026-12-26.md](kernel-74h-build-install-verification-2026-12-26.md).
