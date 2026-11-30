#!/bin/bash
# Unattended Arc driver stage 3: run once as root at boot by the LaunchDaemon
# io.github.v1cferr.arc-stage3 (installed onto the stick's macOS from the VM), because typing in
# Terminal at about 3 fps without the driver is impractical. Only acts on bare metal (the B580
# present): checks, applies, removes its LaunchDaemon, logs to ~v1cferr/arc-driver/stage3.log and
# powers off, so the next step (the stage-4 EFI, built and signed on NixOS) needs no input here.
set -uo pipefail
dir=$(cd "$(dirname "$0")" && pwd)
log=$dir/stage3.log
plist=/Library/LaunchDaemons/io.github.v1cferr.arc-stage3.plist
exec >>"$log" 2>&1
echo "=== $(date) stage 3 auto"

if ! /usr/sbin/ioreg -rc IOPCIDevice -d1 | grep -q '"device-id" = <0be2'; then
  echo "no Arc B580 (8086:E20B) on the PCI bus: not bare metal, doing nothing"
  exit 0
fi
sleep 60  # let the boot settle (WindowServer, network) before kmutil

cd "$dir/intel-gpu-macos-driver-0.1.7-tahoe" || exit 1
/usr/bin/csrutil status
/usr/sbin/nvram boot-args
if ./install.sh && ./install.sh --apply; then
  ./install.sh --status
  echo "RESULT: applied"
else
  echo "RESULT: FAILED (exit $?), nothing more done"
fi
rm -f "$plist"
chown 501:20 "$log"
sync
/sbin/shutdown -h +1 "arc stage 3 finished"
