# Upstream update audit — 2026-12-21

Scope: every upstream referenced by this repository or its build helper.

Local checkout baseline:

- `origin/main` = `b7ecf80` (no new commits upstream; working tree has the
  local uncommitted 7.4/host-tuning changes from earlier).
- Running/built 7.4 kernel base: Fedora rawhide `c739ac68` (`7.4.0-0.rc7.
  261218g93204efc930b.57`, BORE 7.0.3 via build clone `3676aa2`).
- Stable-built fallback: Fedora f45 `1d0e057` (`7.3.9-300`).
- Repo build clones: `build-7.4/{kernel,cachyos,bore}` and
  `resources/{kernel,cachyos,oot}` are ignored local caches, not tracked.

## Upstream status

| Upstream | Checked latest | Current build/repo | New update? | Relevance |
|---|---|---|---|---|
| Fedora kernel `f45` | `cc7e030` `7.3.10-300` (2026-12-19) | `resources/kernel` / stable build `1d0e057` `7.3.9-300` | **Yes — 7.3.10** | Stable fallback source update: Linux v7.3.10, revert xHCI OS-ownership quirk, one new x86_64 config symbol (`CONFIG_DRM_AST_DISABLE_WRITECOMBINE` unset). Source tarballs/hashes changed; `7.3.10` is not in the local source cache yet. |
| Fedora kernel `rawhide` | `c739ac68` `7.4.0-0.rc7.261218g93204efc930b.57` (2026-12-18) | Same commit | No | 7.4 build base is current. |
| BORE (`firelzrd/bore-scheduler`) | `19cfa07` **BORE 7.0.4** (2026-12-20) | Built kernel has BORE **7.0.3** (`3676aa2`) | **Yes — 7.0.4** | New stable patch for 7.3/7.4. Only logic change: in `dequeue_task_fair`, only `restart_burst_bore(p)` when the task is in `iowait` or its state is not `TASK_UNINTERRUPTIBLE`; version bump otherwise. The build script auto-selects it on the next rebuild (`patches/stable/0001-linux7.{3,4}-...-bore-7.0.4.patch`). |
| CachyOS kernel-patches | `540e50d` (2026-12-20) | `resources/cachyos` / build `3fb9433` (2026-12-18) | **Yes** | BORE 7.0.4 sync (`fa94036`); 7.3 `.10` patch refresh (`8c3ede9` — BORE/handheld/rt-i915 context); 7.4 adds handheld patchset (`540e50d`), hardened + r8125 patchset + PRJC rebase (`692c8fb`). **Not consumed** by this repo beyond optional fallback BORE, because we use the BORE author's upstream patch directly. |
| Linux-tkg (`Frogging-Family/linux-tkg`) | `02e820e` (2026-12-20) | Inspected for cherry-pick at `1dc6855` (2026-12-19) | **Yes, but no change to our selected patches** | New commits: sync BORE 7.0.4, update 7.3 config to 7.3.10, drop EOL 5.10/5.15, MuQSS/BMQ changes, Fedora builder CI. The three selected patches (`pci-pme-wakeups`, `evdev call_rcu`, `finish_task_switch inline`) are unchanged; only BORE/7.3 config/other patchsets moved. |
| ryzen_smu (`amkillam/ryzen_smu`) | `d2983668` | Pinned to same commit (`0.1.7`) | No | No upstream commit/tag change. |
| Clear Linux kernels (`clearlinux-pkgs/linux`) | Last commit 2022-04-06 (`5842dedb`, 5.16 era) | Credit/reference only; not fetched by scripts | No | Dormant/stale; no relevant updates. |
| Kōon OS (`egehansimarikk/koon-os`) | `da9aa354` (2026-12-19; latest push 2026-12-20) | Separate downstream ISO repo | Minor, non-kernel | Latest commits replace Kōon Browser with Prism, integrate Kōon Store v0.1.2; kernel scripts unchanged since the 2026-12-12 kernel integration merge. No kernel/AVX/audio change affecting this repo. |
| `origin` (`egehansimarikk/koon-kernel`) | `main` = `b7ecf80` | Same | No | No new upstream commits; local changes remain uncommitted. |

## Recommended follow-up

1. **Next kernel rebuild:** no repo code change is needed for BORE 7.0.4 —
   `scripts/build-srpm.sh` resolves the newest author stable patch and will
   pick `0001-linux7.4-rc7-bore-7.0.4.patch` (or 7.3 equivalent).
2. **Stable 7.3 fallback:** update to Fedora `7.3.10-300` only by running a
   fresh 7.3 SRPM/build; the source cache must download `linux-7.3.10.tar.xz`
   and matching ABI/kabi tarballs. Existing installed 7.3.9 fallback is
   unchanged until built/installed.
3. **7.4 base:** no Fedora rawhide update since current build; a rebuild would
   only pick up BORE 7.0.4 (tip) plus current cache.
4. **No action:** CachyOS handheld/hardened/r8125/PRJC patches (not selected
   for this HP profile), Linux-tkg MuQSS/EOL changes, ryzen_smu, Clear Linux,
   Kōon OS UI/Store changes.
