{
  description = "macOS 26 Tahoe under QEMU/KVM (OSX-KVM) for UX study";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { nixpkgs, ... }:
    let
      pkgs = nixpkgs.legacyPackages.x86_64-linux;

      # virglrenderer 1.1.0: the release Venera was tested on (nixpkgs ships 1.3). Swapped in at run
      # time through LD_LIBRARY_PATH + RENDER_SERVER_EXEC_PATH (bin/macos-kvm VIRGL=1.1), no QEMU rebuild.
      virglrenderer_1_1 = pkgs.virglrenderer.overrideAttrs (old: {
        version = "1.1.0";
        src = pkgs.fetchurl {
          name = "virglrenderer-1.1.0.tar.gz";
          url = "https://gitlab.freedesktop.org/api/v4/projects/virgl%2Fvirglrenderer/repository/archive.tar.gz?sha=refs%2Ftags%2F1.1.0";
          hash = "sha256-PdZCS2WUrTYUroFbfviTEl7zrLeaglSvBUxvlR1OxvA=";
        };
        patches = [ ]; # the 1.3 amdgpu patch is for code 1.1.0 does not have
        # options 1.1.0 does not know yet
        mesonFlags = builtins.filter
          (f: !(pkgs.lib.hasPrefix "-Ddrm-renderers" f || pkgs.lib.hasPrefix "-Dvulkan-dload" f))
          old.mesonFlags;
        # Its vendored Mesa C11-threads shim redefines once_flag/call_once, which glibc >= 2.34
        # already declares in stdlib.h: keep the shim's only where libc has none.
        postPatch = (old.postPatch or "") + ''
          f=src/mesa/compat/c11/threads_posix.h
          substituteInPlace $f \
            --replace-fail '#include <pthread.h>' '#include <pthread.h>
          #include <stdlib.h>
          #ifndef ONCE_FLAG_INIT
          #define VIRGL_SHIM_ONCE 1
          #endif' \
            --replace-fail '#define ONCE_FLAG_INIT PTHREAD_ONCE_INIT' '#ifdef VIRGL_SHIM_ONCE
          #define ONCE_FLAG_INIT PTHREAD_ONCE_INIT
          #endif' \
            --replace-fail 'typedef pthread_once_t  once_flag;' '#ifdef VIRGL_SHIM_ONCE
          typedef pthread_once_t  once_flag;
          #endif' \
            --replace-fail 'static inline void
          call_once(once_flag *flag, void (*func)(void))
          {
              pthread_once(flag, func);
          }' '#ifdef VIRGL_SHIM_ONCE
          static inline void
          call_once(once_flag *flag, void (*func)(void))
          {
              pthread_once(flag, func);
          }
          #endif'
        '';
      });
    in {
      packages.x86_64-linux.virglrenderer_1_1 = virglrenderer_1_1;

      devShells.x86_64-linux.default = pkgs.mkShell {
        # QEMU plus the tools OSX-KVM's fetch/convert scripts expect.
        packages = with pkgs; [ qemu_kvm python3 dmg2img p7zip git grim ];
        VIRGL_1_1 = "${virglrenderer_1_1}";
      };
    };
}
