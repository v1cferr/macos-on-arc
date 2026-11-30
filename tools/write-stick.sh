#!/usr/bin/env bash
# Write the installed stick image (state/usbimg.raw, EFI already in its ESP) onto the USB stick.
# Usage: sudo tools/write-stick.sh /dev/disk/by-id/usb-...   (refuses anything but a USB disk
# of exactly the image's size that nothing has mounted)
set -euo pipefail

lab=$(cd "$(dirname "$0")/.." && pwd)
img=$lab/state/usbimg.raw
dev=$(readlink -f "${1:?usage: write-stick.sh /dev/disk/by-id/usb-...}")
name=$(basename "$dev")

[[ $EUID -eq 0 ]] || { echo "run with sudo" >&2; exit 1; }
[[ -b $dev && $name != *[0-9] ]] || { echo "$dev is not a whole block device" >&2; exit 1; }
[[ $(lsblk -dno TRAN "$dev") == usb ]] || { echo "$dev is not a USB disk" >&2; exit 1; }
[[ $(blockdev --getsize64 "$dev") == $(stat -c %s "$img") ]] ||
  { echo "size mismatch: $dev $(blockdev --getsize64 "$dev") vs image $(stat -c %s "$img")" >&2; exit 1; }
if lsblk -nro MOUNTPOINT "$dev" | grep -q .; then echo "$dev has mounted partitions" >&2; exit 1; fi
pgrep -f '[q]emu-system-x86_64 .*-name macos-tahoe' >/dev/null && { echo "the VM is running" >&2; exit 1; }

lsblk -o NAME,SIZE,MODEL,TRAN "$dev"
read -rp "Overwrite $dev ($(lsblk -dno MODEL "$dev")) with $img? [yes/N] " ok
[[ $ok == yes ]] || exit 1

dd if="$img" of="$dev" bs=4M iflag=fullblock oflag=direct conv=fsync status=progress
sync
partprobe "$dev" 2>/dev/null || true
lsblk -o NAME,SIZE,FSTYPE,LABEL "$dev"
echo "done: boot with F8 at the ASUS logo and pick \"UEFI: SanDisk\""
