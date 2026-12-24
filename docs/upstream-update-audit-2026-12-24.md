# Upstream update audit — 2026-12-24

Read-only follow-up to `upstream-update-audit-2026-12-23.md`.  Remote metadata
was queried with GitHub API/`git ls-remote` and Fedora dist-git tracking refs were
refreshed in the existing build clone; no working tree, tracked source, installed
package, or build output was changed.

Local baseline unchanged:
- Running kernel: `7.4.0-59.koon.hp.74e.fc46.x86_64` (Linux 7.4.0 final,
  Fedora rawhide `31d20d1a1e0d`; BORE 7.0.5 pinned).
- Local `koon-kernel` HEAD `b7ecf806c7`; `origin/main` remains `878a1abd83`
  (two commits behind local, unchanged from previous audit); local 7.4/host
  tuning work remains uncommitted.
- Build clones: `build-7.4/kernel` still pinned at `31d20d1`; `resources/kernel`
  still `1d0e057` (7.3.9); `build-7.4/bore` at `09d4173`;
  `build-7.4/cachyos` at `54512f7`.

## Changes since 2026-12-23 audit

| Upstream | Current latest | Since 2026-12-23 | Assessment / action |
|---|---|---|---|
| Linux kernel.org | mainline/latest_stable **7.4**; stable **7.3.11** (released 2026-12-23) | 7.3.10 -> **7.3.11**; no `7.4.y` point release yet | **New stable 7.3.11 only.** 7.4.0 is still latest mainline; wait for 7.4.y or Fedora 7.4 update before rebasing. |
| Fedora `rawhide` | `32b503aa3` `kernel-7.5.0-0.rc0.261223g204d9a62039b.1` (2026-12-23) | `5a1fa58` -> `32b503aa3` (3 commits; rebased 7.5-rc0 snapshot Dec23, `specrpmversion 7.5.0`, `patchlevel 5`, tarfile `7.4-17106-g204d9a62039b`) | **Yes, still 7.5.0-rc0.** No BORE 7.5 patch exists yet; keep `KOON_FEDORA_COMMIT=31d20d1` pinned and do not build 7.5 rawhide. |
| Fedora `f45` | `63d1933c5` `kernel-7.3.11-300` (2026-12-23) | `cc7e030` (7.3.10) -> **7.3.11-300** | **Yes, 7.3.11.** Only relevant if rebuilding/reinstalling the 7.3 fallback; local `resources/kernel` is still 7.3.9. No action for running 7.4. |
| BORE (`firelzrd/bore-scheduler`) | main `09d41733c4` **7.1.0r2 (testing)**; stable `84da188d86` **7.0.6**; tag `borestat-v1.0.0` | **No new commits/tags** | No action. Stable BORE remains 7.0.6; testing remains 7.1.0r2. Keep `.74f` quarantined; `.74e` uses 7.0.5. |
| Zen kernel (`zen-kernel/zen-kernel`) | 7.3/main **`64bd04312b`**; 7.3/fixes `378ee07e5b3f`; 7.3/prjc **`9b222be64ff4`**; 7.3/upstream-updates **`5e357b17c0`**; master **`c4a6ad67fcaf`** | Yes, on 7.3/main (`57c484ea6b30` -> `64bd04312b`): merge **v7.3.11** (`af26b09b03`), sync `sched/alt: Avoid requeueing a singleton balance callback` (`9b222be64f`), merge 7.3/prjc. 7.3/prjc gained that one alt-sched sync; 7.3/upstream-updates is now v7.3.11. | **None of our selected 7.4 backport branches changed:** `7.3/fixes`, `7.3/zram-zcomp-v7`, `7.3/zswap-contention-v4`, `7.3/bbr3`, `7.3/mglru-fg-v4`, `7.3/zen-sauce` all remain at their previous heads. No new 7.4/7.5 Zen branch exists. `7.3/main`/`7.3/upstream-updates` diffs are v7.3.11 stable backports; `7.3/prjc` is excluded from our 7.4 build. No patch update required. |
| CachyOS kernel-patches | `54512f714f` (2026-12-21) | **No new commits** | No action. |
| Linux-tkg (`Frogging-Family/linux-tkg`) | `6f2a3d7ffe` (2026-12-23) | **No new commits** on master (also checked heads; master unchanged) | Selected Linux-tkg patches unchanged; no action. |
| ryzen_smu (`amkillam/ryzen_smu`) | `d298366830` (2026-08-15) | **No change** | No action. |
| Kōon OS (`egehansimarikk/koon-os`) | `94c88740f6` (2026-12-21) | **No new commits** | No action. |
| `origin` (`egehansimarikk/koon-kernel`) | `878a1abd83` | **No new commits** | Local tree still has uncommitted 7.4/BIOS/crash work; no new upstream to merge. |
| Clear Linux kernels | archived (last 2025-08-11) | No change | No action. |

## Relevant notes from the comparison

- **Linux 7.3.11 and Zen 7.3/main:** the 7.3/main jump from `57c484ea6b30`
  to `64bd04312b` is 364 commits / 300 files, dominated by the v7.3.11 point
  release plus one PRJC sched-alt sync. None of the files/branches used for
  the 7.4 backport set (`0001`–`0007`) moved.
- **zram-zcomp branch remains unchanged:** `7.3/zram-zcomp-v7` is still
  `ce9946ecb9f3` (2026-11-10). Upstream Linux later added zcomp fixes
  (`7132ac6e46` rollback-UAF and `494334f65a` publish-under-lock, 2026-11-30),
  but they are not part of this Zen branch or our current 7.4 backport; if
  revisiting `0006` later, review those two commits separately.
- **Fedora rawhide 7.5-rc0:** latest snapshot is
  `204d9a62039b` based; BORE still has patches only for 6.12/6.18/7.3/7.4, so
  `scripts/build-7.4.sh` must keep the pinned 7.4 commit `31d20d1`.
- **BIOS/current host state:** unchanged from `docs/bios-config-2026-12-24.md`
  and the crash investigation; current `.koon.hp.74e` boot verified clean.

## Recommended follow-up

1. **No rebuild required.** Stay on `.koon.hp.74e`; no selected upstream patch
   changed. Do not switch to rawhide 7.5-rc0.
2. **Next 7.4 build:** continue pinning `31d20d1` and `KOON_BORE_VERSION=7.0.6`
   (latest stable) or keep the existing `.74e` baseline; testing BORE
   `7.1.0r2` remains quarantined with `.74f`.
3. **Only if rebuilding 7.3 fallback:** update f45 source from `7.3.10-300` to
   `7.3.11-300` (and `resources/kernel` from 7.3.9), then rebuild/test; not
   needed for the current 7.4 host.
4. **Zen:** monitor `7.3/fixes`, `7.3/zram-zcomp-v7`, `7.3/zswap-contention-v4`,
   `7.3/bbr3` for future relevant patches; ignore 7.3 stable/maintenance churn
   for the 7.4 backport set.
