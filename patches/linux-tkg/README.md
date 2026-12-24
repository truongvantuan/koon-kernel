# Linux-tkg derived patches

These patches are cherry-picked individual improvements from
[Frogging-Family/linux-tkg](https://github.com/Frogging-Family/linux-tkg)
(7.4 patch set, inspected at commit `17a57471994e9528a8cbf8b4a51addaf871aa337`;
the selected patch contents are unchanged from the prior `1dc6855` inspection).
They are kept per kernel series because context around Fedora's patches and
BORE differs slightly between releases. BORE itself is selected separately
from the upstream BORE repository in `scripts/build-srpm.sh`.

Applied by `scripts/build-srpm.sh` for both 7.3 and 7.4:

- `0001-pci-pme-wakeups.patch` — Clear Linux/TKG: increase PCI PME polling
  from 1s to 4s to reduce idle wakeups.
- `0002-evdev-use-call-rcu-detach.patch` — Zen/Liquorix/TKG: defer evdev
  client reclaim with `call_rcu()` instead of blocking on `synchronize_rcu()`
  when input devices are closed.
- `0003-sched-always-inline-finish-task-switch.patch` — Zen/TKG: mark
  `finish_task_switch()` and its hot subfunctions `__always_inline` to reduce
  context-switch overhead, especially with Spectre-v2 hardening enabled.

Optional, enabled by `KOON_O3=1` (off by default):

- `0010-optimize-harder-o3.patch` — TKG: add the `CONFIG_CC_OPTIMIZE_FOR_PERFORMANCE_O3`
  Kconfig choice and its compiler flags.
  Do not combine `KOON_O3=1` with `KOON_CPU=znver2`: GCC 16, `-O3`, and
  `znver2` dropped `scx_bpf_error_bstr` from BTF and caused sched_ext to fail
  kfunc registration (`-EINVAL`). `scripts/build-srpm.sh` rejects that pair.

The patches are GPL-2.0 kernel patches; original authors and commit subjects are
preserved in each patch header. Upstream sources are credited in the top-level
README.
