# Upstream update audit — 2026-12-23

> Follow-up (2026-12-24): see [upstream-update-audit-2026-12-24.md](upstream-update-audit-2026-12-24.md).

Read-only audit of every upstream referenced by this repository. Only remote
refs were fetched in the existing local clones; no working trees, tracked
files, or installed packages were changed.

Local baseline:

- Running kernel: `7.4.0-59.koon.hp.74e.fc46.x86_64` (Fedora rawhide
  `31d20d1` = Linux 7.4.0 final, BORE **7.0.5** pinned via
  `KOON_BORE_VERSION`, local patched `ryzen_smu`).
- Local `main` = `b7ecf80`; `origin/main` = `878a1ab` (`182ec05` "Skip build
  gracefully when no BORE patch applies", `878a1ab` "ci: wait for Copr build
  and dispatch koon-os testing"). Local 7.4/host-tuning work remains
  uncommitted.
- Build clone `build-7.4/kernel` HEAD `31d20d1` (`origin/rawhide` now moved);
  `resources/kernel` HEAD `1d0e057` (`origin/f45` now `cc7e030`);
  `build-7.4/bore` HEAD `84da188`; `build-7.4/cachyos` `54512f7`;
  `resources/cachyos` `3fb9433`.

## Upstream status

| Upstream | Checked latest | Current build/repo | New update? | Relevance |
|---|---|---|---|---|
| Linux mainline / stable (kernel.org) | mainline **7.4** (2026-12-20), stable **7.3.10** (2026-12-19); no `v7.4.y` tag yet | Running 7.4.0 final | **No 7.4 stable point release yet** | 7.4.1 has not been released; 7.3.10 is current stable. |
| Fedora kernel `rawhide` | `5a1fa58` `kernel-7.5.0-0.rc0.261221g64d0b2eb8742.60` (2026-12-22) | Built from `31d20d1` `kernel-7.4.0-59` (last rawhide 7.4.0 build) | **Yes — rawhide jumped to 7.5.0-rc0** | `kernel.spec` now `specrpmversion 7.5.0`, `patchlevel 5`, tarball `linux-7.4-769-g64d0b2eb8742`. No BORE patch exists for 7.5 yet (BORE covers 6.12/6.18/7.3/7.4 only). Building from rawhide today would target 7.5-rc0 and fail/skip BORE selection. Stay on `31d20d1` unless intentionally testing 7.5-rc0. |
| Fedora kernel `f45` | `cc7e030` `kernel-7.3.10-300` (2026-12-19) | `resources/kernel` at `1d0e057` `kernel-7.3.9-300`; installed 7.3.9 entry removed | **Yes, but unchanged since 2026-12-21 audit** | Stable 7.3 fallback source is 7.3.10; only relevant if a 7.3 fallback is ever rebuilt/reinstalled. |
| BORE (`firelzrd/bore-scheduler`) | `09d4173` **BORE 7.1.0r2 (testing)**; `84da188` **BORE 7.0.6 (stable)** (2026-12-22/23) | Built kernel has **7.0.5** (pinned) | **Yes — 7.0.6 stable + 7.1.0/7.1.0r2 testing** | **Stable 7.0.6** vs 7.0.5: `dequeue_task_fair` sleep handling now excludes `DEQUEUE_THROTTLE` and treats `TASK_RTLOCK_WAIT` like uninterruptible, and drops the stale `reset_task_bore(p)` in `switched_to_fair` (fair.c +1 line; version bump). **Testing 7.1.0r2**: larger rework (`kernel/sched/bore.c` 753 vs 569 lines, `sleep_start` replaces `credit_sleep`, futex-wait tracking via `bore_futex_wait()`, clang-safe asm prefetch for `/proc/bore` after the prefetch failed clang builds, pre-7.3 `reweight_entity` compat). Also adds `borestat` tooling (Rust rewrite) — irrelevant to the kernel. |
| CachyOS kernel-patches | `54512f7` (2026-12-21) "7.4: Fix prjc-cachy compilation" | Same (`build-7.4/cachyos`; `resources/cachyos` at `3fb9433`) | **No** | Not consumed by this repo beyond optional fallback BORE. |
| Linux-tkg (`Frogging-Family/linux-tkg`) | `6f2a3d7` (2026-12-23) | Previously inspected at `17a5747` | **Yes, BORE only** | Two commits since `17a5747`: `a508b18` (BORE 7.1.0) and `6f2a3d7` (BORE 7.1.0r2). Only `linux-tkg-patches/{6.12,6.18,7.3,7.4}/0001-bore.patch` changed. Our three selected patches (`pci-pme-wakeups`, `evdev call_rcu`, `finish_task_switch inline`) are **unchanged**. No action; note linux-tkg tracks BORE **testing** (7.1.0r2), not stable 7.0.6. |
| ryzen_smu (`amkillam/ryzen_smu`) | `d2983668` (2026-08-15) | Pinned to same commit (`0.1.7`) | **No** | No upstream commit/tag change; local patch remains applied. |
| Kōon OS (`egehansimarikk/koon-os`) | `94c88740` (2026-12-21) | Previous `da9aa354` | **Yes — CI/kernel-pin only** | New commit `ci: add testing and stable channels with promote workflow`: workflows switch `latest` → `stable`/testing, adds `promote-stable.yml`, and `files/scripts/koon-kernel.sh` gains optional `KERNEL_VERSION` pin support. No kernel source/AVX/audio change. |
| Clear Linux kernels (`clearlinux-pkgs/linux`) | `28a3ee46` "archive repository" (2025-08-11) | Credit/reference only; not fetched by scripts | **No** | Repository is archived; last kernel work 6.15 era. No action. |
| `origin` (`egehansimarikk/koon-kernel`) | `main` = `878a1ab` | Same | **No** | No new commits since 2026-12-21; local tree still 2 commits behind `origin/main`. |

## Recommended follow-up

1. **No rebuild required now.** Current `.74e` runs 7.4.0 final + BORE 7.0.5
   + patched `ryzen_smu`; verification is clean.
2. **Next 7.4 rebuild (if any):** pin `KOON_BORE_VERSION=7.0.6` to pick the
   new stable BORE patch (`patches/stable/0001-linux7.4-rc7-bore-7.0.6.patch`);
   leave the default empty to get newest stable, or set `7.1.0r2` only if
   testing BORE 7.1.
3. **Do not rebuild from rawhide without pinning the Fedora commit.** rawhide
   is now 7.5.0-rc0 (`5a1fa58`) and BORE has no 7.5 patch; the existing build
   clone at `31d20d1` / source cache for `7.4` remains the valid 7.4 base.
   Wait for Fedora/upstream to offer a 7.4.z stable update (none yet on
   kernel.org or Fedora f45) before rebasing the 7.4 kernel.
4. **7.3 fallback:** Fedora f45 still offers 7.3.10-300, but the installed
   7.3.9 fallback was intentionally removed; no action unless a 7.3 fallback
   is wanted again.
5. **No action:** CachyOS, Linux-tkg selected patches, ryzen_smu, Clear Linux
   (archived), Kōon OS CI/kernel-pin change.
