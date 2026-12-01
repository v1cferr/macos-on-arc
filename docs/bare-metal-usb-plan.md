# Bare-metal macOS on a USB stick, with the native Arc driver

Plan from 29/11/2026. Goal: macOS 26.7.3 booting bare metal from a 64 GB USB stick on this PC, with
[intel-gpu-macos-driver](https://github.com/yusufklncc/intel-gpu-macos-driver) (v0.1.7) giving the
Arc B580 native Metal. No internal disk is touched; pulling the stick is the rollback.

## Hardware facts (read on the host)

| Item            | Value                                                                                |
| --------------- | ------------------------------------------------------------------------------------ |
| Board / BIOS    | ASUS EX-B560M-V5, BIOS 2803 (2025-12-09)                                             |
| CPU             | i5-11400, Rocket Lake 0xA0671; iGPU disabled in BIOS                                 |
| GPU             | Arc B580 8086:E20B, PCIe 4.0 x8, ReBAR on, path `\_SB_.PC00.PEG1.PEGP`               |
| Audio           | ALC897 (onboard, dead on Tahoe without AppleHDA patching)                            |
| Ethernet        | RTL8111 10ec:8168 (RealtekRTL8111 kext)                                              |
| ACPI            | AWAC on / RTC off (SSDT-AWAC), H_EC off (SSDT-EC-USBX), `Processor` CPUs (SSDT-PLUG) |
| USB             | 18 user ports, over the 15-port limit: a USB map is required                         |
| Stick           | SanDisk 3.2Gen1 0781:55ad, 57.3 GB, USB 3 port (5000 Mb/s)                           |
| UEFI boot order | Boot0001 Limine (`\efi\limine\BOOTX64.EFI`, custom path), Boot0002 Windows           |

## Constraints that shape the plan

- The driver drives **one DisplayPort monitor**: unplug the second one for macOS boots.
- **Never a plain OpenCore Reset NVRAM**: it deletes Boot0001 (Limine sits at a custom path).
  `ResetNvramEntry` only with `--preserve-boot`, or left out; clear the driver's guard with `nvram`.
- `RequestBootVarRouting=true` and `LauncherOption=Disabled`: macOS cannot reorder boot entries,
  so NixOS stays the default.
- CPUID spoof to Comet Lake: `Cpuid1Data 55060A00 00000000 00000000 00000000`,
  `Cpuid1Mask FFFFFFFF 00000000 00000000 00000000` (OpenCore's own table; `-cpu host` hung in the VM).
- SMBIOS `MacBookPro16,2` (the driver's only tested one); fallback `MacPro7,1` + RestrictEvents.
- No WhateverGreen; AppleALC is pointless on Tahoe (no AppleHDA).
- **UEFI Secure Boot stays on** (own sbctl keys, for Limine): every OpenCore `.efi` on the stick is
  signed with them (`tools/sign-stick-efi.sh`, again after each EFI rebuild). Apple's `boot.efi`
  stays original: with `SecureBootModel=Default` OpenCore verifies it against Apple's manifest.
  With `Disabled`, `FixupAppleEfiImages` rewrites it in memory and the firmware refuses it
  (`OCB: LoadImage failed - Access Denied`), even when signed on disk.

## Steps

1. **BIOS** (by hand): Above 4G on, Resizable BAR on, CSM off, Fast Boot off. Boot order untouched.
2. **Install Tahoe onto the stick from the VM**: stick passed through (`STICK=0781:55ad` or QMP
   hot-add), erased as GPT + APFS, `startosinstall --volume` with the 26.7.3 full installer, the
   VM's OpenCore boots the installer phase from the stick. Setup Assistant, Remote Login on.
3. **Stage-1 EFI** built on Linux onto the stick's ESP: OpenCore 1.0.8 DEBUG, SSDT-PLUG/AWAC/EC-USBX
   from this board's DSDT (SSDTTime), Lilu, VirtualSMC (+SMCProcessor, SMCSuperIO),
   RealtekRTL8111, USBToolBox + UTBDefault, RestrictEvents. Booter: AvoidRuntimeDefrag,
   DevirtualiseMmio, EnableSafeModeSlide, ProtectUefiServices, ProvideCustomSlide,
   RebuildAppleMemoryMap, SyncRuntimePermissions, `SetupVirtualMap=false` (flip if it hangs),
   `ResizeAppleGpuBars=10`. Kernel: AppleXcpmCfgLock, DisableIoMapper, DisableLinkeditJettison,
   DisableRtcChecksum, PanicNoKextDump, PowerTimeoutKernelPanic, ProvideCurrentCpuInfo.
   UEFI: `ReconnectGraphicsOnConnect=false`, ProvideConsoleGop. Misc: SecureBootModel Disabled.
   `ocvalidate` clean except the expected ResizeAppleGpuBars warning.
4. **First bare-metal boot**: F8 at the ASUS logo, "UEFI: SanDisk". One change per failed boot
   (SetupVirtualMap, ForceExitBootServices, SSDT-HPET, `cpus=1`).
5. **USB map** with USBToolBox (from Windows), swap UTBDefault for UTBMap.
6. **Driver stage 2**: SIP `03080000`, boot-args `amfi_get_out_of_my_way=0x1 intelxe_surfvram=2`.
7. **Driver stage 3**: release zip verified (Ed25519 key `PZGslAxn39LtMGgkWHbn9MzK8nc+IeM2TrvJpbifZXA=`
   over the `.sha256`, then `sha256sum -c`), `ditto -x -k`, `sudo ./install.sh --apply`, no reboot.
8. **Driver stage 4**: `sudo ./efi.sh --plan`, `--apply` (IntelXe.kext + SSDT-ARCOFF), reboot.
   Check `kmutil showloaded | grep -i intelxe`, `sysctl debug.nmxaccelfb` = 1.
   **Done 30/11/2026** (built with `tools/build-efi.py --arc-stage 4`, not `efi.sh --apply`): the 4
   kexts loaded, `debug.nmxaccelfb: 1`, Metal 3 on the B580, XG27ACS at 2560x1440 @ 59 Hz. Metal
   benchmark (`tools/arc-report.sh`): 0.08 ms GPU/frame at 8 layers, 0.27 ms at 32 (the VM: 17.8 ms).
9. **Smoothness**: refresh rate above 59 Hz, then HiDPI (`hidpi.sh --on`). macOS picked 59.88 Hz;
   IntelXeFB offers 2560x1440 at 48/60/120/144/164.88 Hz (VRR range 48-180, no 180 Hz fixed mode).
   164.88 Hz set permanently with `CGCompleteDisplayConfiguration(.permanently)` on 30/11/2026.
   HiDPI on the same day (`hidpi.sh --on`, restart): scaled sizes at every rate, chosen "looks like
   2048x1152" (4096x2304 drawn) @ 164.88 Hz, again set through CoreGraphics.
   Hitches remained: `powermetrics` showed 1.1-1.8 GHz average while dragging windows (base 2.6,
   turbo 4.4). MacBookPro16,2's frequency vectors are a 28 W laptop's; Dortania: stock XCPM vectors
   roughly halve Rocket/Comet Lake performance. Fix: `build-efi.py --cpufriend` (CPUFriend 1.3.0 +
   a data provider with iMac20,1's vectors, `Mac-CFF7D910A743CAAF.plist`). That plist is Apple's, so
   macOS drops it at the root of the stick's ESP (outside `EFI/`, which `--update` replaces) and
   NixOS copies it to `state/efi-build/cpufriend/`. CPUFriend-1.3.0-RELEASE.zip sha256
   `37645d960f0b3c958cfd0a8a041160532267ec535c4979897123df89c7dbdcde`, unzipped to
   `state/efi-build/x/CPUFriend-1.3.0-RELEASE/`. Spotlight indexing is off on the stick (`mdutil -a -i off`).

## Rollback

Pull the stick: the firmware boots Limine as today. Driver trouble: Shift+Enter (safe mode),
`install.sh --undo`, `efi.sh --undo`. Lost Limine entry: `efibootmgr` from a NixOS live USB, or
the BIOS "add boot option" at `\efi\limine\BOOTX64.EFI`.
