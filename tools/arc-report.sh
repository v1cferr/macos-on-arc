#!/bin/bash
# Arc B580 report for the bare-metal macOS: is the driver loaded and accelerating, which monitor and
# mode it drives, HiDPI, the boot guard, recent driver errors, and (with swift present) a Metal
# benchmark. Writes ~/arc-driver/report-<date>.txt, readable from NixOS through the VM, and prints it.
# No git needed:
#   curl -fsSL https://raw.githubusercontent.com/v1cferr/macos-on-arc/main/tools/arc-report.sh | bash
set -uo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin:$PATH
raw=https://raw.githubusercontent.com/v1cferr/macos-on-arc/main
pkg=$HOME/arc-driver/intel-gpu-macos-driver-0.1.7-tahoe
out=$HOME/arc-driver/report-$(date +%Y%m%d-%H%M%S).txt
mkdir -p "$HOME/arc-driver"

section() { printf '\n== %s\n' "$1"; }
{
  echo "arc-report $(date)"
  section "macOS"; sw_vers; uname -m
  section "driver package status"
  if [[ -x $pkg/install.sh ]]; then (cd "$pkg" && ./install.sh --status); else echo "no package at $pkg"; fi
  section "loaded kexts (IntelXe, IntelXeFB, NMXAccel, NMXAGDC)"
  kmutil showloaded 2>/dev/null | grep -iE 'intelxe|nmx' || echo "none loaded"
  section "acceleration (debug.nmxaccelfb = 1 means the accelerated framebuffer is up)"
  sysctl debug.nmxaccelfb 2>&1
  section "boot guard and driver NVRAM"
  nvram -p 2>/dev/null | grep -iE 'intelxe' || echo "no intelxe variables"
  nvram boot-args 2>&1
  section "GPU and displays (system_profiler)"
  system_profiler SPDisplaysDataType 2>&1
  section "monitor identity (EDID ids, as the HiDPI override names them)"
  ioreg -lw0 -r -c IODisplayConnect 2>/dev/null | grep -E '"Display(Vendor|Product)ID"|"DisplayProductName"' | sort -u
  section "HiDPI"
  if [[ -x $pkg/hidpi.sh ]]; then (cd "$pkg" && ./hidpi.sh --status); fi
  section "driver log lines from this boot (errors and warnings, last 40)"
  log show --last boot --style compact \
    --predicate 'sender CONTAINS[c] "IntelXe" OR sender CONTAINS[c] "NMX" OR eventMessage CONTAINS[c] "IntelXe"' 2>/dev/null |
    grep -iE 'error|fail|warn|fault|panic|guard' | tail -40
  section "Metal benchmark"
  if command -v swift >/dev/null && swift --version >/dev/null 2>&1; then
    b=$(mktemp -d)
    if curl -fsSL "$raw/tools/bench/metal-bench.swift" -o "$b/metal-bench.swift"; then
      # The driver gives Metal only to allow-listed processes (nvmtl-allow.txt: WindowServer, its
      # mtl_smoke test); NVMTL_ENABLE=1 lets this one through.
      NVMTL_ENABLE=1 swift "$b/metal-bench.swift" 2>&1
    else
      echo "could not download metal-bench.swift"
    fi
    rm -rf "$b"
  else
    echo "skipped: swift missing (xcode-select --install provides it, and git)"
  fi
} 2>&1 | tee "$out"
echo
echo "report saved to $out"
