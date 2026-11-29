# macos-kvm-lab

macOS 26 Tahoe (the last Intel release) under QEMU/KVM via
[OSX-KVM](https://github.com/kholia/OSX-KVM), for studying the macOS UX.
Personal use only; no Apple binaries are committed.

- `bin/setup`: clone OSX-KVM, fetch the Tahoe recovery, create the disk in `state/`.
- `bin/macos-kvm`: boot the VM (6 vCPUs, 6 GB RAM pinned on fault when `ulimit -l` is unlimited, SSH on host port 10022, `SSH_PORT` to change).

`state/` has CoW disabled (`chattr +C`) because the home is btrfs.
- `bin/snapshot save NAME | restore NAME | list`: internal qcow2 snapshots, VM off.

## Updates

Only Tahoe 26.x point releases: macOS 27 dropped Intel, so it cannot run here. Before each
Software Update: shut down, `bin/snapshot save pre-26.x`, boot, update. If it breaks,
`bin/snapshot restore pre-26.x`.

## GPU acceleration (Venera, experimental)

The default (`GPU=venera`; `GPU=svga` is the old framebuffer) uses `virtio-vga-gl` with Venus, so the guest's Metal
runs on the host GPU through [Venera](https://github.com/jazzphone/venera). The host half is only
nixpkgs QEMU + virglrenderer (Venus) + Mesa: Venera's Proxmox host package is not used. The guest
half is the Venera Tools CD (`state/Venera-Tools.iso`, attached while present). It needs SIP and
AMFI relaxed, so this VM holds nothing personal. Tested upstream on Tahoe 26.7.3; on another build
the driver keeps the software desktop. `vendor/venera` is a read-only checkout for review.
Installed and confirmed on 29/11/2026: QEMU holds VRAM and render-engine cycles on the Arc B580
(xe), and the guest resizes to the window. QMP screendump has no surface on a GL scanout, so
`vmctl shot` falls back to `grim` on the Hyprland window.

## Performance and clipboard (29/11/2026)

- 4 vCPUs on `-smp 4,cores=2,threads=2`, pinned by `vmctl pin` to host cores 4 and 5 with their
  SMT siblings (4 10 5 11); every other qemu thread goes to the rest. `PIN=` skips it.
- Venera runs a fixed `RES` (1920x1080, 16-px aligned, 1x) with `edid=off`; GTK scales it on the
  GPU. Following the window meant a new mode and new scanout buffers on every resize.
- Clipboard: QEMU's `qemu-vdagent` on the SPICE agent port, which Venera's `venera-clipboard`
  speaks in the guest. Host Ctrl+C, then Cmd+V in macOS (Cmd is Super; press Ctrl+Alt+G first
  so the VM grabs the keyboard and Hyprland does not eat Super+V).
- Typing `/` in the guest's ABNT2 layout: the extra ABNT2 key does not reach macOS through QEMU's
  USB keyboard; Option+Q gives `/`.
