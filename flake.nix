{
  description = "macOS 26 Tahoe under QEMU/KVM (OSX-KVM) for UX study";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { nixpkgs, ... }:
    let
      pkgs = nixpkgs.legacyPackages.x86_64-linux;
    in {
      devShells.x86_64-linux.default = pkgs.mkShell {
        # QEMU plus the tools OSX-KVM's fetch/convert scripts expect.
        packages = with pkgs; [ qemu_kvm python3 dmg2img p7zip git grim ];
      };
    };
}
