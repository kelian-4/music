{
  description = "Amber desktop development shell and launcher";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" ];
      forAll = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
      libsFor = pkgs: with pkgs; [
        libglvnd glib gtk3 pango atk cairo gdk-pixbuf
        xorg.libXtst xorg.libXxf86vm xorg.libX11 xorg.libXext xorg.libXrender xorg.libXi
        alsa-lib ffmpeg_6.lib fontconfig freetype
      ];
    in {
      devShells = forAll (pkgs: {
        default = pkgs.mkShell {
          packages = [ pkgs.jdk21 pkgs.cmake pkgs.gcc pkgs.ffmpeg_6 pkgs.rpm pkgs.fakeroot pkgs.binutils pkgs.xdg-utils ];
          shellHook = ''
            export JAVA_HOME=${pkgs.jdk21}
            export LD_LIBRARY_PATH="${pkgs.lib.makeLibraryPath (libsFor pkgs)}:/run/opengl-driver/lib''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
          '';
        };
      });

      packages.x86_64-linux.default =
        let
          pkgs = nixpkgs.legacyPackages.x86_64-linux;
          version = "1.0.7";
          src = pkgs.fetchurl {
            url = "https://github.com/kelian-4/music/releases/download/desktop-v${version}/Amber-${version}-linux-x86_64.AppImage";
            hash = "sha256-kLojfMDUDBxKym6MEcNar+M1g/WkujZG0IdINdZmCKQ=";
          };
        in pkgs.appimageTools.wrapType2 {
          pname = "amber";
          inherit version src;
          extraPkgs = pkgs: libsFor pkgs;
        };

      apps = forAll (pkgs: {
        default = {
          type = "app";
          program = toString (pkgs.writeShellScript "amber-desktop" ''
            export JAVA_HOME=${pkgs.jdk21}
            export PATH=${pkgs.jdk21}/bin:${pkgs.ffmpeg_6}/bin:$PATH
            export LD_LIBRARY_PATH="${pkgs.lib.makeLibraryPath (libsFor pkgs)}:/run/opengl-driver/lib''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
            exec ./gradlew :desktopApp:run "$@"
          '');
        };
      });
    };
}
