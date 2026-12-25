# Monitor/display analysis and optimization — 2026-12-25

Host: HP EliteDesk 405 G6, Linux `7.4.0-59.koon.hp.74e.fc46.x86_64` at
audit time (re-verified on the subsequently built/installed
`7.4.0-59.koon.hp.74g.fc46.x86_64` — see
[kernel-74g-build-install-verification-2026-12-25.md](kernel-74g-build-install-verification-2026-12-25.md)),
AMD Renoir iGPU `amdgpu` Display Core (DCN 2.1), monitor HKC MG27S9Q on
`DP-2`.

## Finding

The monitor and display pipeline are already at the best supported native /
adaptive configuration. No unsafe or speculative display setting was changed.

Verified state:

- **Connector:** `DP-2` connected/enabled; DP-1 and HDMI-A-1 disconnected.
- **Mode:** native `2560x1440@144.000` (active CRTC mode:
  `2560x1440`: 144 Hz, pixel clock 575.020 MHz, 2680x1490 total).
  Scale is `1.0` (1:1 pixel mapping, no fractional scaling).
- **EDID:** HKC `MG27S9Q`, 60.0 x 33.0 cm, DisplayPort input, sRGB/gamma 2.2,
  8 bpc. Native DTDs include 2560x1440@144/120/60 and 1920x1080@144/120.
  The monitor exposes no DSC/FEC and no HDR static metadata.
- **Link:** DisplayPort 4 lanes, HBR2 (`0x14` = 5.4 Gbps per lane),
  `link-status=0 (Good)`, no link-training errors. 8 bpc @ 144 Hz is the
  monitor maximum; no HDR/DSC mode is available to improve it.
- **Color:** active output `Current: 8` bpc, `sRGB` colorspace, gamma LUT
  loaded, EDID-generated colord ICC profile active
  (`~/.local/share/icc/edid-*.icc`), monitor VCP color preset 6500 K.
- **Adaptive sync (VRR):** kernel reports `vrr_capable=1`, VRR range
  `48–144 Hz` (`DP-2/vrr_range`), GNOME `monitors.xml` has
  `<ratemode>variable</ratemode>` for `2560x1440@144.000`.
  Verified in a transient fullscreen window: DRM CRTC `VRR_ENABLED` became `1`
  immediately and returned to `0` after the window closed. On the normal
  desktop `VRR_ENABLED=0` is expected Mutter behavior (Mutter 51.2 only allows
  VRR while a fullscreen actor is active).
- **Scanout:** primary plane uses a tiled + DCC-compressed explicit modifier
  (`0x200000440517901`, AMD `TILE_GFX9_64K_S_X`, `DCC=1`, `DCC_RETILE=1`,
  `DCC_CONSTANT_ENCODE=1`, `DCC_INDEPENDENT_64B=1`), i.e. compressed scanout
  is already active. Hardware cursor plane active; 10-bit internal `XR30`
  surface output dithered/truncated to the monitor's 8 bpc.
- **GPU clocks/power:** `amdgpu` DPM `high`, SCLK 1750 MHz, MCLK 1600 MHz,
  FCLK 1600 MHz, DCEFCLK 847 MHz; PCIe 8 GT/s x16; GPU ASPM disabled;
  temperatures ~47–50 C, no GPU resets/timeouts.

## Kernel/driver settings checked

- `amdgpu.ppfeaturemask=0xfff7bfff` (overdrive mask cleared to avoid taint;
  already applied by host tuning) and DPM `high`.
- `amdgpu.dcfeaturemask=1026` = default stable
  `DC_MULTI_MON_PP_MCLK_SWITCH_MASK | DC_FRL_MASK`.
  `DC_FBC_MASK` is disabled by default; `amdgpu_dm_fbc_init()` explicitly
  returns unless `connector_signal == SIGNAL_TYPE_EDP`, so FBC cannot help this
  external DisplayPort monitor. PSR/Replay are eDP-only. HDMI FRL is already
  enabled by default but unused on DisplayPort.
- `amdgpu.freesync_video=0`: experimental extra VRR mode generation; current
  VRR already works with the native 60/120/144 modes and needs no extra modes.
- `amdgpu.deep_color=0` / forced deep color: monitor is 8 bpc and HBR2 has no
  headroom for 10-bit 144 Hz without DSC, which the monitor lacks. Keep 8 bpc.
- `amdgpu.dcdebugmask=0`; no debug overlay/visual confirm.
- Mutter `org.gnome.mutter.experimental kms-modifiers=false` is irrelevant:
  explicit modifiers/DCC are already used by default for amdgpu
  (`DRM_CAP_ADDFB2_MODIFIERS` is supported and no disable quirk is active).
- Mutter `Device '/dev/dri/card1' prefers shadow buffer` is only a normal
  `DRM_CAP_DUMB_PREFER_SHADOW` query; `should_force_shadow_fb()` returns false
  for a hardware-accelerated renderer, so it does not force a shadow copy.

## Host-side / monitor-side only limits

The remaining display headroom is not a safe kernel/driver setting:

- 144 Hz and 8 bpc are the monitor's native EDID maximum; no safe kernel knob
  can raise them.
- No HDR/DSC/FEC support in the sink; HDR/10-bit modes cannot be forced.
- Monitor OSD settings (overdrive/response time, FreeSync/Adaptive-Sync,
  brightness/contrast) are user/hardware controls; no kernel or driver
  equivalent is available.
- Cable/link quality matters at HBR2; current link status is Good with no
  errors. Use a certified DisplayPort cable and keep the monitor's Adaptive
  Sync enabled if VRR is desired in fullscreen.

## Verification added

`scripts/verify-kernel.sh` now verifies DP-2 connection, VRR range 48–144,
8 bpc sink/active output, sRGB, DP link 4-lane HBR2, active
2560x1440@144 mode, tiled+DCC scanout modifier, and GNOME
`monitors.xml` native/variable/scale-1.0 configuration, in addition to the
existing amdgpu DPM/ppfeaturemask checks.
