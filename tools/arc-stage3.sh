#!/bin/bash
# Arc driver stage 3, run ON THE STICK'S macOS (bare metal, Arc B580 present), after booting the
# stage-2 EFI (SIP 0x803, amfi_get_out_of_my_way=0x1). Copied next to the verified
# intel-gpu-macos-driver-0.1.7-tahoe folder in ~/arc-driver by the lab. Then shut down (no reboot):
# stage 4 (IntelXe.kext + SSDT-ARCOFF) is built and signed on NixOS.
set -euo pipefail
cd "$(dirname "$0")/intel-gpu-macos-driver-0.1.7-tahoe"

echo "== SIP and boot-args (expect csr 0x803 and amfi_get_out_of_my_way=0x1)"
csrutil status || true
nvram boot-args || true

echo "== install.sh checks only (macOS, SIP, AMFI, the card, checksums, signatures)"
./install.sh

read -rp "Apply the driver now? [yes/N] " ok
[[ $ok == yes ]] || exit 1
sudo ./install.sh --apply
sudo ./install.sh --status || true

echo
echo "Done. Do NOT reboot into macOS yet: shut down with  sudo shutdown -h now"
echo "and tell Claude on NixOS that stage 3 is applied (stage 4 EFI comes next)."
