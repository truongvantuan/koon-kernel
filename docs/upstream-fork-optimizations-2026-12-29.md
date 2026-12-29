# Upstream fork and contributor optimization audit — 2026-12-29

Read-only inspection of the upstream Kōon repositories, their forks, and
open contributor PRs in the kernel-component projects used by this profile.
No kernel, package, boot entry, or host setting was changed.

## Fork graph

- `egehansimarikk/koon-kernel` (`878a1ab`, still only `main` + tag
  `7.3.11-300.koon.fc45`): **1 fork**, which is this local fork
  `truongvantuan/koon-kernel` (`17f8e27`); **0 other forks**, 0 open PRs,
  0 issues.
- `egehansimarikk/koon-os`: **0 forks**; latest `7228c04` (Dec 28, 14:37 UTC)
  is app/shell/docs work; `files/scripts/koon-kernel.sh` blob remains
  `5833b06a8b33a18986b32fb4ad1de584084a2f70` (unchanged). Other Kōon repos
  (`koon-shell`, `koon-apps`, `koondsp`, `Koon-Store`): 0 forks, 0 open issues.
- No other developer forks of the Kōon kernel/OS exist to mine for changes.

## Kōon OS host tuning files compared with local profile

| Kōon OS file | Value | Local profile | Assessment |
|---|---|---|---|
| `99-koon-performance.conf` | `vm.swappiness=180`, `vm.page-cluster=0` | `swappiness=10`, `page-cluster=0` | Ours deliberately uses tuned `desktop-performance`/low zram preference; no change |
| `99-koon-tuning.conf` | `vm.max_map_count=2147483642`, `inotify.max_user_watches=524288`, `default_qdisc=cake`, BBR | same max_map_count, inotify 1048576 (higher), `fq` + BBR | Ours has more inotify headroom and fq+BBR without CAKE shaping; keep local choice |
| `zram-generator.conf.d/99-koon-zstd.conf` | zram zstd | zram zstd already active (`/sys/block/zram0/comp_algorithm`) | Already covered |
| `60-koon-ioschedulers.rules` | NVMe `none`, SATA SSD `mq-deadline`, HDD `bfq` | NVMe `none` live; no SATA/HDD disks | No local effect; optional future-proofing only |
| `99-koon-audio.conf` | 256 quantum, max 2048, rates 44.1–192 kHz | 256 quantum, max 256 clamped, rate 48 kHz | Local clamp was benchmarked for zero xruns (256 vs 128); keep deliberate clamp |
| `koon-tuned.conf` | `/var/lib/tuned` and `/var/log/tuned` tmpfiles only | tuned already works | Not relevant |

## Contributor PRs / branches inspected

- **Linux-tkg**
  - PR #1299 (CI: enable O3, ThinLTO, preserve BTF debug info): CI workflow
    only; our build already keeps BTF/debuginfo enabled and O3+`znver2` is
    rejected due GCC 16 sched_ext BTF regression. Not adopted.
  - PR #1297 (compiler paths / ccache / build-tooling unification): tooling
    only; our `scripts/lib/koon-common.sh` already centralizes ccache.
  - PR #1127 (config-checker tooling): interesting future CI idea; our
    `build-rpm.sh` already asserts the merged config inside `kernel-core`.
- **CachyOS kernel-patches**
  - PR #203 (`drm/amd/display`: enable Replay timing sync): Replay is an
    eDP/panel power technology; this desktop uses external DP (no eDP/PSR/
    Replay), so no applicable benefit.
  - PR #205 (`rtw88`: disable PCIe ASPM on RTL8822CE): Realtek Wi-Fi only;
    this host uses Intel 8265 (`iwlwifi`), so not applicable.
- **ryzen_smu**
  - PR #72 (`smu: map the PM table with ioremap() so amd_pmc can map it too`):
    correctness fix for `amd_pmc`/`ryzen_smu` ioremap conflict during
    suspend/resume. Current host does not load `amd_pmc` and does not use
    S0i3; no immediate performance benefit. Candidate to fold into the local
    `ryzen_smu` patch on the next kernel rebuild if `amd_pmc` is ever enabled
    or suspend use is planned.
- **Zen kernel**
  - `7.4/prjc` branch (new Dec 28): Project-C PDS/BMQ alternative scheduler
    (`sched/alt`); mutually exclusive with BORE, which remains the benchmark
    winner. Not adopted.
- **BORE scheduler** and **ryzen_smu main**: no new commits/open PRs beyond
  what was already documented; upstream `koon-kernel`/`koon-os` no relevant
  kernel changes.

## Conclusion

No other-developer optimization found in the Kōon fork graph or applicable
component PRs provides a net improvement over the benchmarked local profile.
Keep `.koon.hp.74j` and the current host tuning unchanged. The only optional
future pickup is `ryzen_smu` PR #72 if `amd_pmc`/suspend becomes relevant.
