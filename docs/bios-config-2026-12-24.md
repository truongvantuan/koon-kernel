# HP EliteDesk 405 G6 BIOS configuration audit — 2026-12-24

Source of truth: `/sys/class/firmware-attributes/hp-bioscfg/attributes/*/current_value`
(176 attributes exposed by `hp-bioscfg`), backups and restore script in
`/home/tvtuan/hp-bios-02.24.01/`, plus the hidden-HII analysis from OpenCode
session `ses_d8bb165ebffeEtd7Vidv5GA286` (“HP BIOS update without Windows”).

## Current platform / kernel state

- BIOS: **S27 Ver. 02.24.01 11/05/2026** (installed 2026-12-15).
- CPU: **AMD Eng Sample 100-000000149-40_40/30_Y** (Renoir ES, 8C/16T,
  stepping 1, microcode `0x0860010F`), 2×16 GB DIMMs reported as
  `16 GB Unknown - [0xF785]`.
- Kernel: `7.4.0-59.koon.hp.74e.fc46.x86_64` (stable rollback).
- GPU: Renoir iGPU, `amdgpu` 512 MiB UMA VRAM + ~15.3 GiB GTT.
- CPU governor: `performance` (`amd-pstate-epp`), EPP `performance`;
  GPU DPM force level `high`.

## Verified active “best settings” (applied by session d8bb)

The script `/home/tvtuan/hp-bios-02.24.01/apply-best-settings.sh 60` was applied
and persisted across the 10:19–10:21 reboot. Kernel-relevant settings:

| Attribute | Current | Kernel/OS impact |
|---|---|---|
| `SVM CPU Virtualization` | Enable | AMD-V available for KVM/libvirt/QEMU |
| `Secure Boot` | Disable | required for local unsigned/non-MS UKI kernel + self-signed modules |
| `TPM Device` / `TPM State` | Hidden / Disable | avoids Ryzen 4000 fTPM stutter; kernel does not use TPM |
| `Video Memory Size` | 512 MB | maximum visible UMA option; GNOME 1440p uses most of it, GTT handles spillover |
| `Runtime Power Management` | Disable | keeps CPU/SoC power management under Linux `amd-pstate-epp`; avoids firmware power-state latency |
| `Extended Idle Power States` | Disable | keeps deep firmware idle states off (latency/stability choice, raises idle power) |
| `PCI Express Power Management` | Disable | avoids ASPM latency/stability issues for NVMe/iGPU |
| `SATA Power Management` | Disable | no benefit for NVMe-only system; avoids SATA link power transitions |
| `Fast Boot` | Disable | full memory training every boot, important with marginal ES CPU/unknown DIMMs |
| `Network (PXE) Boot` | Disable | avoids PXE initialization paths/boot delay |
| `Wake On LAN` / `Wake on WLAN` / `Power On from Keyboard Ports` | Disabled/Disable | no unwanted wake paths |
| `S5 Maximum Power Savings` | Enable | deepest S5 standby state |
| `Front USB Type-C Downstream Charging`, `UCSI` | Disable | avoids firmware USB-C PD/charging interactions |
| `After Power Loss` | Power Off | safe recovery state |
| `Update BIOS via Network` | Disable | prevents background firmware attempts |
| `Native OS Firmware Update Service` | Enable | lets OS/fwupd manage firmware updates |
| `USB Storage Boot`, `M.2 USB ! Bluetooth`, `Embedded LAN controller` | Enable | normal device/boot compatibility |
| `NumLock on at boot` | Enable | user preference |
| `Power Button Override` | 4 sec | hardware power-off fallback |
| `Increase Idle Fan Speed(%)` | 60 | BIOS/EC fan floor ~2400 RPM; improves sustained thermals at cost of idle noise |

The diff against the post-reset defaults (`bios-settings-after-reset-defaults.txt`)
shows exactly these intentional changes; everything else matches defaults.

## Hidden firmware options (from stock S27 02.24.01 HII analysis)

1. **UMA/video memory hidden variants**: HII contains `UmaVideoMemory`
   selectors beyond the visible `Auto/256/512 MB`; one hidden variant exposes
   `32/64/128/256/512/1024 MB`. Current efivar bytes are
   `02 01 82 ...` (selector `0x82`, 512 MB). Switching selector to the hidden
   1024 MB variant is an experimental NVRAM edit that requires backup and a
   recovery path; not applied. It would give GNOME more VRAM-preferred memory
   (currently ~493/512 MB used at 2560x1440), but costs 1 GiB system RAM and
   may be rejected/recomputed by HP firmware.
2. **AMD TSME DRAM encryption**: hidden `AmdTsme` variable currently
   `[0]=0, [1]=1` (TSME enabled but menu hidden). Setting `[1]=0` gives a
   small memory-bandwidth gain but weakens DRAM encryption/security and is an
   unsupported NVRAM edit; not applied.
3. **Hidden platform flags** (`PlatformSupport`, `SetupMemFlags`,
   `SetupMiscMemFlags`, `FactoryConfigFlags`, `IgdPolicy2Setup`, etc.) gate
   RAID/legacy/USB/option-ROM/integrated-video toggles. They offer no useful
   kernel-performance gain and some can make the system unbootable (e.g.
   disabling the only iGPU); leave untouched.
4. **AMD SMU/PBS overclocking code** (`SmuV12Dxe`, `AMD_PBS_SETUP`,
   `AOD_SETUP`) exists in the signed image but has no HII forms on this model,
   and the PBS/AOD variables are absent. Creating them blindly is unsafe; do
   not attempt.

## Kernel-side parameters worth considering (not BIOS changes)

- `amd_iommu=off` would remove the recurring NVMe `AMD-Vi IO_PAGE_FAULT`
  messages and may reduce IO overhead, but loses DMA isolation/device
  passthrough. Keep IOMMU on unless testing specifically.
- `threadirqs`, `nmi_watchdog=0` are currently in the cmdline; for crash
  diagnostics `nmi_watchdog=1` is temporarily enabled by
  `/etc/sysctl.d/99-crash-debug.conf`.
- No BIOS setting exposes CPU frequency/PBO/curve tuning or DRAM timings.

## Hardware follow-ups

- **Replace the CR2032 CMOS/RTC battery** (confirmed dead/weak: RTC resets to
  2010 and BIOS settings reset to defaults after full AC removal). This is the
  only BIOS-config durability issue found.
- The pre-OS no-boot/fan-max issue reported in session d8bb is not addressed
  by any exposed BIOS setting: CPU is an unsupported engineering sample,
  DIMMs have unknown SPD, and there is a physical power-button/ESD/ground
  sensitivity clue plus intermittent cold-boot memory-training failure.
  Reseating DIMMs/clearing AC only resets the EC/training state. Prioritize
  CMOS battery, adapter/chassis grounding check, DIMM cleaning/reseating or
  single-DIMM tests, and matched HP-qualified memory.
- Avoid direct Super-I/O/EC/I/O-port probing on this machine; two of the three
  unclean resets on 2026-12-23/24 immediately followed such probes.
