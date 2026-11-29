# Venera issue: first discrete-GPU (Arc B580) report

> Posted 29/11/2026: https://github.com/jazzphone/venera/issues/1

**Title:** First report on a discrete GPU (Intel Arc B580, xe): ~10x the GPU time per display frame, ~33 fps cap

## Summary

Venera 0.1.20 installs and runs on a discrete Intel Arc B580 (Battlemage, `xe` kernel driver):
`VirtioGPUArmState = display + Metal for WindowServer`, the guest resizes, the desktop is drawn by
the Arc. But WindowServer's display frames take **~17.7 ms of GPU time each**, about 10x the
~1.7 ms your notes report on the Iris Xe, and a window drag tops out near **33 fps**. My guess is
memory placement: on an iGPU, host-visible memory is the same RAM the GPU renders from, while on a
dGPU the shared, host-visible surfaces live in system RAM across PCIe. As far as I can tell this
is the first measurement on a discrete card, so I am reporting the numbers in case they help.

## Environment

| Part                 | Version                                                            |
| -------------------- | ------------------------------------------------------------------ |
| Host                 | NixOS (nixos-unstable), Linux 7.3.5, plain QEMU (not Proxmox)      |
| CPU                  | Intel i5-11400 (Rocket Lake), 4 vCPUs pinned to 2 cores + siblings |
| GPU                  | Intel Arc B580 12 GB, `xe` driver, PCIe 4.0 x8, ReBAR active       |
| Mesa                 | 26.1.8 (ANV)                                                       |
| QEMU                 | 11.1.2                                                             |
| virglrenderer        | 1.3.0, and 1.1.0 (QEMU rebuilt against it) for comparison          |
| Guest                | macOS 26.7.3 (25G342), OpenCore (OSX-KVM), Skylake-Client CPU model |
| Venera               | 0.1.20, installed with the `.pkg` from the Tools CD                |

QEMU display device: `virtio-vga-gl,venus=on,blob=on,hostmem=2G,edid=off,xres=1920,yres=1080`,
`memory-backend-memfd,share=on`, guest RAM 8 GB.

## Measurements

Same gesture each time: a Terminal window dragged back and forth for 8 to 10 s through QMP
absolute-pointer events, with `VirtioGPUMetal-perf` on (and `-gputime` where noted). Numbers are
the 5 s windows during the drag.

| Run                                    | Display frames / 5 s | commit->done (display) | completion dispatch delay | GPU time / display frame |
| -------------------------------------- | -------------------- | ---------------------- | ------------------------- | ------------------------ |
| `gtk,gl=on`, virgl 1.3                 | 10                   | 225 ms                 | 188 ms                    | not measured             |
| `sdl,gl=on`, virgl 1.3                 | 167                  | 111 ms                 | 72 ms                     | not measured             |
| `sdl,gl=on`, virgl 1.3, `cpu-pm=on`    | 157                  | 117 ms                 | 79 ms                     | not measured             |
| `sdl,gl=on`, virgl 1.1.0               | 168                  | 106 ms                 | 62 ms                     | not measured             |
| `sdl,gl=on`, virgl 1.1.0, `-gputime`   | 191                  | 98 ms                  | 59 ms                     | **17.8 ms**              |

Notes:

- The host is mostly idle during the drag: `vkr-ring` ~8 % of a core, QEMU's main thread under 2 %.
  Latency drops as soon as the drag stops (58 ms, then 12 ms), so frames queue behind each other:
  ~30 ms of serial cost a frame at depth 3 gives the ~100 ms commit->done.
- GTK on Wayland (Hyprland) is far worse than SDL here, consistent with your reading of
  `gl_block` holding the control queue until GtkGLArea draws.
- `VirtioGPUBlobFlips` during these runs: avg 1.2 to 3.3 ms, but many "replaced before their flip"
  and "flipped unready" frames.
- Not the cause: virglrenderer version (1.1.0 vs 1.3.0), vCPU wake-up (`cpu-pm=on` changed nothing),
  PCIe link (x8 at 16 GT/s; the `2.5 GT/s x1` on the GPU function is the card's internal bridge).
- `-cpu host` on Rocket Lake hangs at the Apple logo, so the guest uses Skylake-Client.
- An unrelated trap worth a line in the docs: killing WindowServer twice to apply a "read when
  WindowServer starts" setting trips the guard (`withdrawn ... software compositor`); a reboot
  re-arms it.

## What I can test

Happy to run any build, flag or counter you want on this card (it is my daily host GPU). If the
placement guess is right, a way to keep scanout/render targets in device-local memory on dGPUs
(and only the CPU twins host-visible) might close most of the gap.
