# macos-on-arc

macOS 26 Tahoe on a Linux desktop with an **Intel Arc B580**, two ways:

1. **In a QEMU/KVM VM** with paravirtual Metal through [Venera](https://github.com/jazzphone/venera)
   (virtio-gpu + Venus): working, about 33 fps on a window drag, measured below. As far as I know,
   this is the first report of Venera on a discrete GPU ([venera#1](https://github.com/jazzphone/venera/issues/1)).
2. **Bare metal from a USB stick** with the native
   [intel-gpu-macos-driver](https://github.com/yusufklncc/intel-gpu-macos-driver): in progress,
   see [docs/bare-metal-usb-plan.md](docs/bare-metal-usb-plan.md).

The host is NixOS; everything the VM needs comes from the flake. The goal is studying the macOS UX
(Liquid Glass, Mission Control) for my own desktop. Personal, experimental, and not affiliated with
Apple or any of the projects above.

> **No Apple software is in this repository.** OSX-KVM, the macOS recovery and installer, Venera's
> release and every disk image are fetched or built locally under `state/` (git-ignored). Running
> macOS is subject to Apple's license, which is the user's responsibility.

## Hardware

| Part  | Model                                                     |
| ----- | --------------------------------------------------------- |
| CPU   | Intel Core i5-11400 (Rocket Lake), 6 cores / 12 threads   |
| GPU   | Intel Arc B580 12 GB, `xe` kernel driver, Mesa 26.1 (ANV) |
| Board | ASUS EX-B560M-V5                                          |
| RAM   | 16 GB                                                     |
| Host  | NixOS unstable, Linux 7.3, Hyprland                       |

## Quick start (VM)

```sh
nix develop                 # QEMU, python3, dmg2img, p7zip, grim
bin/setup                   # clone OSX-KVM, fetch the Tahoe recovery, create state/mac_hdd.qcow2
GPU=svga bin/macos-kvm      # first boot: install macOS from the recovery
```

Then install Venera inside the guest from its Tools CD (drop `Venera-Tools.iso` into `state/` and it
is attached), and boot with the defaults: `bin/macos-kvm`.

The host needs `kvm.ignore_msrs=1` and, for pinned guest RAM, an unlimited `RLIMIT_MEMLOCK`
(this repo's author sets both in [his NixOS config](https://github.com/v1cferr/dotfiles)).

## The launcher

`bin/macos-kvm` is configured with environment variables:

| Variable   | Default     | Meaning                                                                 |
| ---------- | ----------- | ----------------------------------------------------------------------- |
| `GPU`      | `venera`    | `venera`: virtio-vga-gl + Venus. `svga`: plain framebuffer              |
| `UI`       | `sdl`       | `sdl,gl=on` flips at once; `gtk,gl=on` blocks virtio-gpu (about 2 fps)  |
| `RES`      | `1920x1080` | fixed guest mode (`edid=off`), scaled to the window on the GPU          |
| `RAM`      | `8192`      | MiB (6144 for `svga`); pinned on fault when memlock is unlimited        |
| `THREADS`  | `4`         | vCPUs as `cores=N/2,threads=2`                                          |
| `PIN`      | `4 10 5 11` | host CPUs for the vCPUs (two cores + SMT siblings); empty to skip       |
| `CPU`      | `skylake`   | `host` hangs at the Apple logo on Rocket Lake                           |
| `CPUPM`    | `off`       | `on` keeps idle vCPUs in the guest; measured no gain                    |
| `VIRGL`    | `1.3`       | `1.1`: QEMU rebuilt against virglrenderer 1.1.0 (Venera's tested build) |
| `STICK`    | unset       | `VID:PID` of a host USB device to pass through                          |
| `SSH_PORT` | `10022`     | host port forwarded to the guest's SSH                                  |

## Tools

| Command                              | What it does                                                     |
| ------------------------------------ | ---------------------------------------------------------------- |
| `bin/vmctl shot FILE`                | screenshot (QMP, or `grim` on the window when the scanout is GL) |
| `bin/vmctl click\|dclick\|move X Y`  | absolute pointer input                                           |
| `bin/vmctl key COMBO…` / `type TEXT` | keyboard input (US qcodes)                                       |
| `bin/vmctl drag X1 Y1 X2 Y2 SECS`    | timed drag, for frame-pacing tests                               |
| `bin/vmctl pin CPU…` / `powerdown`   | vCPU pinning, ACPI power button                                  |
| `bin/guest CMD`                      | SSH into the guest with the lab's own key                        |
| `bin/bench [SECS]`                   | drag a window and print Venera's WindowServer frame counters     |
| `bin/snapshot save\|restore\|list`   | qcow2 snapshots of the disk and OpenCore together, VM off        |
| `bin/build-eta [LOG]`                | live progress and ETA of a `nix build -L` log                    |
| `tools/build-efi.py --mac MAC`       | the bare-metal OpenCore EFI (see the plan)                       |

## Results (Venera on the Arc B580)

A Terminal window dragged for 8 to 10 s, Venera's `VirtioGPUMetal-perf` counters, 5 s windows:

| Setup                            | Display frames / 5 s | commit->done | GPU time / frame |
| -------------------------------- | -------------------- | ------------ | ---------------- |
| `gtk,gl=on`, virglrenderer 1.3   | 10                   | 225 ms       | not measured     |
| `sdl,gl=on`, virglrenderer 1.3   | 167                  | 111 ms       | not measured     |
| `sdl,gl=on`, virglrenderer 1.1.0 | 168 to 191           | 98 to 106 ms | **17.8 ms**      |

Venera's notes report about 1.7 ms of GPU time a frame on an Iris Xe. The B580 spends ten times that,
most likely because a discrete GPU reaches the shared, host-visible surfaces over PCIe. Ruled out:
the virglrenderer version, vCPU wake-up (`cpu-pm=on`), and the PCIe link (x8 at 16 GT/s).

## Notes and traps

- Killing WindowServer twice trips Venera's guard (software compositor); a guest reboot re-arms it.
- Clipboard: QEMU's `qemu-vdagent` talks to Venera's `venera-clipboard`. In SDL, Ctrl+Alt+G grabs
  the keyboard so the compositor does not eat Cmd (Super) shortcuts.
- ABNT2 keyboards: the extra `/` key does not reach macOS through QEMU's USB keyboard; Option+Q does.
- macOS 27 dropped Intel: only Tahoe 26.x updates apply here. Take `bin/snapshot save` first.
- `state/` has copy-on-write off (`chattr +C`) on btrfs.

## License

[MIT](LICENSE) for this repository's own scripts and docs. The projects it drives keep their own
licenses (OSX-KVM GPL-3.0, Venera PolyForm Noncommercial, intel-gpu-macos-driver MIT plus
PolyForm Noncommercial parts).
