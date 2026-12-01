# macos-on-arc: context for Claude sessions

Read this first, on either side: the NixOS host (where the lab, the VM and the Secure Boot keys
live) or the bare-metal macOS booted from the USB stick. The plan and its history:
[docs/bare-metal-usb-plan.md](docs/bare-metal-usb-plan.md). Repo text is en-US.

## Where things stand

- The VM (`bin/macos-kvm`, Venera) works; see README.md.
- Bare metal: macOS 26.7.3 on a 64 GB SanDisk stick boots on the ASUS EX-B560M-V5 + Arc B580 from
  the NixOS Limine entry "macOS Tahoe", with UEFI Secure Boot ON. Without the Arc driver it draws in
  software (about 3 fps). The driver (intel-gpu-macos-driver 0.1.7) goes in by stages:
  `tools/build-efi.py --arc-stage 2` (SIP/boot-args), stage 3 (`install.sh --apply`) on macOS,
  then `--arc-stage 4` (IntelXe.kext + SSDT-ARCOFF). Stage 3 ran unattended on 30/11/2026
  (`tools/arc-stage3-auto.sh` via a one-shot LaunchDaemon, log in `~/arc-driver/stage3.log`):
  0 problems, AuxKC rebuilt. Stage 4 booted the same day: Metal 3 on the B580, accelerated
  framebuffer on, 0.27 ms GPU/frame in the 32-layer benchmark (`tools/arc-report.sh`). Then
  164.88 Hz (macOS had picked 59.88) and HiDPI "looks like 2048x1152" via `hidpi.sh --on`.
  Next: the EFI with `--cpufriend` (XCPM held the CPU at 1.1-1.8 GHz; steps in the plan, step 9).

## Rules that are easy to break

- **The EFI is built and signed only on NixOS**: `tools/build-efi.py --mac <the RTL8111's
  MAC, from ip link> [--arc-stage N]`, then `sudo tools/sign-stick-efi.sh --update /dev/disk/by-id/usb-...-part1`.
  The sbctl keys never leave that host. An unsigned or edited-unsigned EFI gives a Secure Boot
  violation. Do not run the driver's `efi.sh --apply`: it edits config.plist behind the generator.
- **Apple's boot.efi stays original** and `SecureBootModel=Default`. With `Disabled`,
  `FixupAppleEfiImages` rewrites boot.efi in memory and the firmware refuses it.
- **Never a plain OpenCore "Reset NVRAM"**: it deletes the Limine boot entry.
- **One monitor, on the B580's DisplayPort**, for macOS boots (the driver's limit).
- The USB map (`UTBMap`, in build-efi.py) keeps 15 of 22 xHCI ports; the stick must sit in a USB3
  port (SS01-SS06). Hold Esc after "macOS Tahoe" for the hidden OpenCore picker.
- Serials, keys, images and downloads stay in `state/` (git-ignored); this repo is public.

## Logs

- OpenCore (DEBUG build) writes `opencore-*.txt` to the stick's ESP on every boot. From NixOS:
  `sudo setfacl -m u:$USER:r /dev/sdX1`, then `mcopy -i /dev/sdX1 ::/opencore-....txt .`
  (mtools); the stick's ESP is not mounted.
- macOS: `log show --last boot`, panics in `/Library/Logs/DiagnosticReports`. From NixOS, attach the
  stick to the VM (`setfacl` rw on `/dev/sdX`, `USBIMG=/dev/sdX bin/macos-kvm`) and read them over
  `bin/guest`.
- The driver: `sudo ./install.sh --status`; boot guard reset `sudo nvram intelxe-accel-off=ok
  intelxe-guard=ok`.
