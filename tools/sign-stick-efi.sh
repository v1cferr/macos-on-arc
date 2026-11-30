#!/usr/bin/env bash
# Sign the stick's OpenCore EFI binaries with this machine's sbctl Secure Boot keys, so the
# firmware (F8) and Limine's chainload accept them with Secure Boot left on. OpenCore then checks
# Apple's boot.efi itself. Re-run after every EFI rebuild.
# Usage: sudo tools/sign-stick-efi.sh /dev/disk/by-id/usb-...-part1   (the stick's ESP)
set -euo pipefail

esp=$(readlink -f "${1:?usage: sign-stick-efi.sh /dev/disk/by-id/usb-...-part1}")
[[ $EUID -eq 0 ]] || { echo "run with sudo" >&2; exit 1; }
[[ $(lsblk -no TRAN "/dev/$(lsblk -no PKNAME "$esp")") == usb ]] || { echo "$esp is not on a USB disk" >&2; exit 1; }
[[ $(lsblk -no FSTYPE "$esp") == vfat ]] || { echo "$esp is not a FAT ESP" >&2; exit 1; }

mnt=$(mktemp -d)
trap 'umount "$mnt" 2>/dev/null; rmdir "$mnt"' EXIT
mount "$esp" "$mnt"
[[ -f $mnt/EFI/OC/OpenCore.efi ]] || { echo "no OpenCore on $esp" >&2; exit 1; }

# Not `sbctl sign -s`: the stick is often unplugged, and sbctl's database would then fail its
# re-sign pass on every NixOS rebuild.
find "$mnt/EFI" -iname '*.efi' -print0 | while IFS= read -r -d '' f; do
  sbctl sign "$f"
done
# No `sbctl verify` here: it only checks files in its own database and reports others as
# "permission denied". The "Signed" lines above are the confirmation.
sync
