# Upstream update audit — 2026-12-28

Read-only follow-up to `upstream-update-audit-2026-12-26.md`. Remote metadata
was queried with GitHub API/`git ls-remote`, kernel.org, and raw Fedora dist-git
specs; no working tree, tracked source, patch, installed package, build output,
or boot entry was changed.

## Local baseline

- Running kernel: `7.4.0-59.koon.hp.74i.fc46.x86_64` (build ID
  `.koon.hp.74i`), integrating **BORE 7.1.0r2 (testing)** on Linux 7.4.0-59.
  Boot cmdline includes `threadirqs` and
  `nvme.quirks=025e:f1ab:dmapool_align_512`; `CONFIG_SCHED_BORE=y`,
  `CONFIG_TCP_CONG_BBR3=y`, default `bbr`.
- Installed fallbacks: `.koon.hp.74h`, `.koon.hp.74g`, and `.koon.hp.74e`.
  `.koon.hp.74f` remains removed/quarantined with its full backup retained.
- Local `koon-kernel` baseline: `main` / `origin/main` at `67775971d8be`;
  `upstream/main` (`egehansimarikk/koon-kernel`) at `878a1ab8346a` (last push
  2026-12-21). No new upstream repository commits.
- Kernel pin: Fedora rawhide `31d20d1a1e0ddceee8aafa6519821a9fc486b746`
  (`kernel-7.4.0-59`). BORE pin: `main` `09d41733c49a` **7.1.0r2** (testing),
  patch `patches/testing/0001-linux7.4-rc7-bore-7.1.0r2.patch` (SHA-256
  `53bda10613adc73789baa056f4de18c34ce48b0e24388afc737e0bc420ce9e7c`).
- Build clones: `build-7.4/kernel` at `31d20d1a1e0d`, `build-7.4/bore` at
  `09d41733c49a`, `build-7.4/cachyos` at `54512f714f1a`, `resources/kernel` at
  `1d0e057d3a1d`.

## Changes since the 2026-12-26 audit

| Upstream | Current latest | Since 2026-12-26 | Assessment / action |
|---|---|---|---|
| Linux kernel.org | mainline **7.4**; stable **7.3.11**; no `7.4.y` point release | No change | No 7.4 stable point release yet; keep the verified 7.4.0-59 baseline. |
| Fedora `rawhide` | `f4e64f9c663a` `kernel-7.5.0-0.rc0.261224ga79543c10b20.3` (7.5-rc0 snapshot; tarfile `7.4-20045-ga79543c10b20`) | No change | No new 7.4 build. Rawhide is still 7.5-rc0; keep `KOON_FEDORA_COMMIT=31d20d1`. |
| Fedora `f45` | `63d1933c5952` `kernel-7.3.11-300` | No change | Only relevant to a 7.3 fallback rebuild; not used by running 7.4. |
| BORE (`firelzrd/bore-scheduler`) | `main` `09d41733c4` **7.1.0r2 (testing)**; stable 7.0.6 (`84da188d86`) unchanged | **No new commits or tags** | No action. BORE 7.1.0r2 is already integrated and verified in `.74i`; the earlier `.74f` build remains removed/quarantined and is not reinstalled. |
| Zen kernel (`zen-kernel/zen-kernel`) | `7.4/main` `87b69755`; `7.4/fixes` `9ebf785e3c`; `7.4/bbr3` `0451bf49c4`; `7.4/zen-sauce` `753a56fe8d` | **No change** | No new 7.4 commits or branches; the 2026-12-26 sync items are already folded into `.74h`/`.74i`. |
| CachyOS kernel-patches | `master` `54512f714f` (2026-12-21); `staging` `6d8addcc0f` (2025-04-07) | **No new commits** | Not consumed beyond optional fallback BORE; no action. |
| Linux-tkg (`Frogging-Family/linux-tkg`) | `master` `f5b7a927c577` (2026-12-27) `Update linux-hardened patches` | One new commit, touching only `linux-tkg-patches/6.18/0012-linux-hardened.patch` and `linux-tkg-patches/7.3/0012-linux-hardened.patch` | Our selected Linux-tkg 7.4 patches (`0001`–`0003`, plus `0010` O3) are unchanged; no action. |
| ryzen_smu (`amkillam/ryzen_smu`) | `d298366830` (2026-08-15) | No change | No action. |
| Kōon OS (`egehansimarikk/koon-os`) | `main` `c38c2b30bd9e` (2026-12-27) | 64 commits since `760fc5133b` | Non-kernel app/shell/image work: Slint/Material You app suite, Kōon DSP built from in-tree `apps/`, wallpapers, shell fixes, and ProtonPlus replacing ProtonUp-Qt. `files/scripts/koon-kernel.sh` blob is unchanged (`5833b06a8b33`); no kernel, AVX, kernel-package, or PipeWire/WirePlumber stack tuning change affecting this repo. No action. |
| Clear Linux kernels | archived (2025-08-11) | No change | No action. |

## Assessment and follow-up

1. **No rebuild or boot change is warranted.** The running
   `.koon.hp.74i` (BORE 7.1.0r2) remains the verified default, with `.74h`,
   `.74g`, and `.74e` as installed fallbacks. `.koon.hp.74f` remains
   removed/quarantined and must not be reinstalled or modified.
2. **No new base-kernel or scheduler delta arrived:** kernel.org still has no
   7.4.y point release, Fedora rawhide is unchanged at a 7.5-rc0 snapshot, BORE
   7.1.0r2 is unchanged, Zen 7.4 branches are unchanged, and the only Linux-tkg
   move touches 6.18/7.3 hardened patches, not our selected 7.4 patches.
3. **Future rebuild trigger:** wait for a real 7.4.y/Fedora 7.4 update with a
   compatible BORE patch, or a selected Zen 7.4 change that justifies a new
   build ID and full verification. Keep the NVMe P41 Plus quirk, Zen 7.4
   backports, BBR3-selectable/default-BBR config, zstd modules, `znver2`,
   `KOON_O3=0`, and existing boot cmdline unchanged.
4. Keep the current Wi-Fi/Bluetooth/display/NVMe host profile and boot order
   unchanged.

## Follow-up (same day, 16:42 +07:00)

A second metadata check found no new commits or tags in `koon-kernel`, Linux
kernel.org, Fedora (`rawhide`/`f45`), BORE, Zen 7.4 branches, CachyOS
kernel-patches, Linux-tkg, or `ryzen_smu`. Kōon OS advanced from
`c38c2b30bd9e` to `a8fa42e2ea92` (5 commits, PRs #51/#52): dock auto-hide
overlap, GRUB/Plymouth theme transition, and firstboot skipping tty1 setup when
an account already exists. These are userland/shell/theme changes only;
`files/scripts/koon-kernel.sh` remains byte-identical at `5833b06a8b33`.
**Still no rebuild or boot change is warranted.**
