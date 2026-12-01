#!/usr/bin/env python3
"""Build the stage-1 OpenCore EFI for bare-metal macOS on this PC (docs/bare-metal-usb-plan.md).

Inputs live in state/efi-build (gitignored): x/ (unpacked OpenCore + kext releases), acpi/*.aml,
smbios.txt (macserial output: "Serial | MLB"). Output: state/efi-build/EFI.
Usage: build-efi.py [--release] [--mac 7c:10:...]  (DEBUG OpenCore unless --release)
"""
import argparse, os, plistlib, shutil, sys, uuid

LAB = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
B = os.path.join(LAB, "state", "efi-build")
X = os.path.join(B, "x")

ap = argparse.ArgumentParser()
ap.add_argument("--release", action="store_true", help="RELEASE OpenCore instead of DEBUG")
ap.add_argument("--mac", required=True, help="the RTL8111's MAC, used as the SMBIOS ROM")
ap.add_argument("--arc-stage", type=int, choices=(0, 2, 4), default=0,
                help="intel-gpu-macos-driver stage: 2 = SIP/boot-args for install.sh, 4 = + IntelXe.kext "
                     "and SSDT-ARCOFF (only after install.sh --apply ran on the stick's macOS)")
ap.add_argument("--cpufriend", action="store_true",
                help="CPUFriend with iMac20,1's frequency vectors, from state/efi-build/cpufriend/"
                     "Mac-CFF7D910A743CAAF.plist (copied from the stick's macOS: it is Apple's data)")
args = ap.parse_args()

oc = os.path.join(X, f"OpenCore-1.0.8-{'RELEASE' if args.release else 'DEBUG'}")
out = os.path.join(B, "EFI")
shutil.rmtree(out, ignore_errors=True)
shutil.copytree(os.path.join(oc, "X64", "EFI"), out)
O = os.path.join(out, "OC")

# Drivers: only what is used. ResetNvramEntry is left out ON PURPOSE: a plain NVRAM reset deletes
# the Limine boot entry (custom path), so NixOS would vanish from the firmware menu.
DRIVERS = ["OpenRuntime.efi", "OpenHfsPlus.efi"]
for f in os.listdir(os.path.join(O, "Drivers")):
    if f not in DRIVERS:
        os.remove(os.path.join(O, "Drivers", f))
shutil.rmtree(os.path.join(O, "Tools"))
os.makedirs(os.path.join(O, "Tools"))

# The Arc driver's stage 4 files, from its verified -efi.zip (state/driver, efi-rules.json rev 5).
# SSDT-ARCOFF ships for \_SB.PC00.PEG1.PEGP, this board's B580 path, so it is used unchanged.
ARC = os.path.join(LAB, "state", "driver", "efi", "intel-gpu-macos-driver-0.1.7-efi", "EFI", "OC")
SSDTS = ["SSDT-PLUG.aml", "SSDT-AWAC.aml", "SSDT-EC-USBX.aml"]
for s in SSDTS:
    shutil.copy(os.path.join(B, "acpi", s), os.path.join(O, "ACPI", s))
if args.arc_stage >= 4:
    shutil.copy(os.path.join(ARC, "ACPI", "SSDT-ARCOFF.aml"), os.path.join(O, "ACPI"))
    SSDTS.append("SSDT-ARCOFF.aml")

# Kexts in load order: Lilu first, its plugins after; UTBDefault is codeless.
KEXTS = [
    ("Lilu.kext", "Lilu-1.7.2-RELEASE/Lilu.kext", "Lilu"),
    ("VirtualSMC.kext", "VirtualSMC-1.3.8-RELEASE/Kexts/VirtualSMC.kext", "VirtualSMC"),
    ("SMCProcessor.kext", "VirtualSMC-1.3.8-RELEASE/Kexts/SMCProcessor.kext", "SMCProcessor"),
    ("SMCSuperIO.kext", "VirtualSMC-1.3.8-RELEASE/Kexts/SMCSuperIO.kext", "SMCSuperIO"),
    ("RestrictEvents.kext", "RestrictEvents-1.1.6-RELEASE/RestrictEvents.kext", "RestrictEvents"),
] + ([
    # MacBookPro16,2's vectors are a 28 W laptop's: XCPM held the i5-11400 at 1.1-1.8 GHz average
    # while dragging windows (powermetrics, 30/11/2026). iMac20,1 is the desktop Comet Lake this
    # CPU is spoofed as. The data provider is codeless and generated below.
    ("CPUFriend.kext", "CPUFriend-1.3.0-RELEASE/CPUFriend.kext", "CPUFriend"),
    ("CPUFriendDataProvider.kext", None, ""),
] if args.cpufriend else []) + [
    ("RealtekRTL8111.kext", "RealtekRTL8111-V3.0.0/RealtekRTL8111-V3.0.0/Release/RealtekRTL8111.kext", "RealtekRTL8111"),
    ("USBToolBox.kext", "USBToolBox-1.2.0-RELEASE/USBToolBox.kext", "USBToolBox"),
    ("UTBMap.kext", None, ""),  # generated below
]
if args.arc_stage >= 4:  # no Lilu dependency; HybridPM is for 12th-14th gen only
    KEXTS.append(("IntelXe.kext", os.path.join(ARC, "Kexts", "IntelXe.kext"), "IntelXe"))
for name, src, _ in KEXTS:
    if src:
        shutil.copytree(os.path.join(X, src), os.path.join(O, "Kexts", name))

# USB map for the B560 xHCI (8086:43ED), read from Linux sysfs: 16 USB2 ports (HS01-HS16, port
# 1-16) and 6 USB3 ports (SS01-SS06, port 17-22). macOS keeps only 15 per controller, and without
# a map it took HS01-HS15 and dropped every USB3 port, the stick's included ("Still waiting for
# root device"). Kept: the 6 USB3 ports with their USB2 companions (HS01-HS06, connector 3 =
# USB3 Type-A) and 3 USB2-only ports (connector 0).
USB_PORTS = {f"HS{i:02d}": (i, 3) for i in range(1, 7)}
USB_PORTS |= {f"SS{i:02d}": (16 + i, 3) for i in range(1, 7)}
USB_PORTS |= {f"HS{i:02d}": (i, 0) for i in (7, 8, 9)}
assert len(USB_PORTS) <= 15
utb = os.path.join(O, "Kexts", "UTBMap.kext", "Contents")
os.makedirs(utb)
with open(os.path.join(utb, "Info.plist"), "wb") as f:
    plistlib.dump({
        "CFBundleDevelopmentRegion": "English",
        "CFBundleIdentifier": "com.dhinakg.USBToolBox.map",
        "CFBundleInfoDictionaryVersion": "6.0",
        "CFBundleName": "UTBMap",
        "CFBundlePackageType": "KEXT",
        "CFBundleShortVersionString": "1.0",
        "CFBundleSignature": "????",
        "CFBundleVersion": "1.0",
        "IOKitPersonalities": {"XHC": {
            "CFBundleIdentifier": "com.dhinakg.USBToolBox.kext",
            "IOClass": "USBToolBox",
            "IOMatchCategory": "USBToolBox",
            "IOProviderClass": "IOPCIDevice",
            "IOPCIPrimaryMatch": "0x43ed8086",
            "IOProviderMergeProperties": {
                "ports": {n: {"port": a.to_bytes(4, "little"), "UsbConnector": t}
                          for n, (a, t) in USB_PORTS.items()},
                "port-count": max(a for a, _ in USB_PORTS.values()).to_bytes(4, "little"),
                "model": "MacBookPro16,2",
            },
        }},
        "OSBundleLibraries": {"com.dhinakg.USBToolBox.kext": "1.0.0"},
        "OSBundleRequired": "Root",
    }, f)

if args.cpufriend:  # what CPUFriend's Tools/ResourceConverter.sh --kext writes
    with open(os.path.join(B, "cpufriend", "Mac-CFF7D910A743CAAF.plist"), "rb") as f:
        freq = f.read()
    assert b"FrequencyVectors" in freq, "not an X86PlatformPlugin power profile"
    cfd = os.path.join(O, "Kexts", "CPUFriendDataProvider.kext", "Contents")
    os.makedirs(cfd)
    with open(os.path.join(cfd, "Info.plist"), "wb") as f:
        plistlib.dump({
            "CFBundleIdentifier": "org.acidanthera.driver.CPUFriendDataProvider",
            "CFBundleInfoDictionaryVersion": "6.0",
            "CFBundleName": "CPUFriendDataProvider",
            "CFBundlePackageType": "KEXT",
            "CFBundleShortVersionString": "1.0.1",
            "CFBundleVersion": "1.0.1",
            "IOKitPersonalities": {"CPUFriendDataProvider": {
                "CFBundleIdentifier": "com.apple.driver.AppleACPIPlatform",
                "IOClass": "AppleACPICPU",
                "IONameMatch": "processor",
                "IOProbeScore": 1100,
                "IOProviderClass": "IOACPIPlatformDevice",
                "cf-frequency-data": freq,
            }},
            "OSBundleRequired": "Root",
        }, f)

with open(os.path.join(oc, "Docs", "Sample.plist"), "rb") as f:
    c = plistlib.load(f)


def entry(template, **kw):
    e = dict(template)
    e.update(kw)
    return e


# ACPI
acpi_t = c["ACPI"]["Add"][0]
c["ACPI"]["Add"] = [entry(acpi_t, Path=s, Comment=s, Enabled=True) for s in SSDTS]
c["ACPI"]["Delete"] = []
c["ACPI"]["Patch"] = []

# Booter: Dortania Comet Lake set for an ASUS 500-series board, plus the Arc driver's BAR value.
c["Booter"]["MmioWhitelist"] = []
c["Booter"]["Patch"] = []
c["Booter"]["Quirks"].update(
    AvoidRuntimeDefrag=True, DevirtualiseMmio=True, EnableSafeModeSlide=True,
    EnableWriteUnprotector=False, ProtectUefiServices=True, ProvideCustomSlide=True,
    RebuildAppleMemoryMap=True, SetupVirtualMap=False, SyncRuntimePermissions=True,
    ResizeAppleGpuBars=10,
)

# No GPU or audio properties at stage 1 (the Arc driver forbids them before its own stage 4).
c["DeviceProperties"]["Add"] = {}
c["DeviceProperties"]["Delete"] = {}

# Kernel
kt = c["Kernel"]["Add"][0]
c["Kernel"]["Add"] = [
    entry(kt, BundlePath=n, Comment=n, Enabled=True, Arch="x86_64", MinKernel="", MaxKernel="",
          ExecutablePath=f"Contents/MacOS/{exe}" if exe else "", PlistPath="Contents/Info.plist")
    for n, _, exe in KEXTS
]
c["Kernel"]["Block"] = []
c["Kernel"]["Patch"] = []
c["Kernel"]["Force"] = []
# Rocket Lake (0xA0671) spoofed as Comet Lake (0xA0655), from OpenCore's own CPUID table.
c["Kernel"]["Emulate"]["Cpuid1Data"] = bytes.fromhex("55060A00000000000000000000000000")
c["Kernel"]["Emulate"]["Cpuid1Mask"] = bytes.fromhex("FFFFFFFF000000000000000000000000")
c["Kernel"]["Quirks"].update(
    AppleCpuPmCfgLock=False, AppleXcpmCfgLock=True, DisableIoMapper=True,
    DisableLinkeditJettison=True, DisableRtcChecksum=True, PanicNoKextDump=True,
    PowerTimeoutKernelPanic=True, ProvideCurrentCpuInfo=True, XhciPortLimit=False,
)

# Misc: text picker, never self-registered as a boot option, verbose debug for bring-up.
misc = c["Misc"]
# No picker (Limine is the OS menu; hold Esc for it) and a scan limited to APFS on USB, so the
# stick's macOS is the only, and default, entry: FILE_SYSTEM_LOCK | DEVICE_LOCK | APFS | USB.
misc["Boot"].update(PickerMode="Builtin", ShowPicker=False, Timeout=5, HideAuxiliary=True,
                    PollAppleHotKeys=True, LauncherOption="Disabled")
misc["Debug"].update(AppleDebug=True, ApplePanic=True, DisableWatchDog=True,
                     Target=67 if not args.release else 3)
# Apple Secure Boot ON (Default = x86legacy): OpenCore then verifies boot.efi against Apple's
# manifest and skips FixupAppleEfiImages, whose in-memory rewrite of boot.efi breaks UEFI Secure
# Boot ("OCB: LoadImage failed - Access Denied", per the manual). Keep boot.efi Apple-original.
misc["Security"].update(AllowSetDefault=True, ScanPolicy=0x200103, SecureBootModel="Default",
                        Vault="Optional", ExposeSensitiveData=6, BlacklistAppleUpdate=True)
misc["Entries"] = []
misc["Tools"] = []

# NVRAM
g = "7C436110-AB2A-4BBB-A880-FE41995C9F82"
add = c["NVRAM"]["Add"][g]
# Arc driver stage 2: SIP 0x803 lets unsigned kexts load from the Auxiliary Kernel Collection, and
# WindowServer needs AMFI out of the way for the ad-hoc-signed Metal plugin.
arc_args = " amfi_get_out_of_my_way=0x1 intelxe_surfvram=2" if args.arc_stage >= 2 else ""
add["boot-args"] = "-v keepsyms=1 debug=0x100" + arc_args
add["csr-active-config"] = bytes.fromhex("03080000" if args.arc_stage >= 2 else "00000000")
add["prev-lang:kbd"] = b"pt-BR:128"
c["NVRAM"]["WriteFlash"] = True
for key in ("boot-args", "csr-active-config", "prev-lang:kbd"):
    if key not in c["NVRAM"]["Delete"][g]:
        c["NVRAM"]["Delete"][g].append(key)

# PlatformInfo: MacBookPro16,2 (the Arc driver's only tested SMBIOS), serials from
# `macserial -m MacBookPro16,2 -g -n 1`, which prints "Serial | MLB".
model = "MacBookPro16,2"
serial, mlb = (p.strip() for p in open(os.path.join(B, "smbios.txt")).read().split("|")[-2:])
gen = c["PlatformInfo"]["Generic"]
gen.update(SystemProductName=model, SystemSerialNumber=serial, MLB=mlb,
           ROM=bytes.fromhex(args.mac.replace(":", "")))
uuid_file = os.path.join(B, "system-uuid.txt")
if not os.path.exists(uuid_file):
    open(uuid_file, "w").write(str(uuid.uuid4()).upper())
gen["SystemUUID"] = open(uuid_file).read().strip()
c["PlatformInfo"]["UpdateSMBIOSMode"] = "Create"

# UEFI
c["UEFI"]["Drivers"] = [
    entry(c["UEFI"]["Drivers"][0], Path=d, Comment=d, Enabled=True, LoadEarly=False, Arguments="")
    for d in DRIVERS
]
c["UEFI"]["Output"].update(ProvideConsoleGop=True, Resolution="Max", ReconnectGraphicsOnConnect=False)
c["UEFI"]["Quirks"].update(RequestBootVarRouting=True, ReleaseUsbOwnership=False)

with open(os.path.join(O, "config.plist"), "wb") as f:
    plistlib.dump(c, f)
print(f"EFI built at {out} ({'RELEASE' if args.release else 'DEBUG'}), SMBIOS {model}, Arc stage {args.arc_stage}"
      f"{', CPUFriend iMac20,1' if args.cpufriend else ''}")
