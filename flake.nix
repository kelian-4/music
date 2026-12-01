{
  description = "Amber desktop: package built from source, run launcher and development shell";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" ];
      forAll = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});

      runtimeLibs = pkgs: with pkgs; [
        libglvnd glib gtk3 pango atk cairo gdk-pixbuf
        xorg.libXtst xorg.libXxf86vm xorg.libX11 xorg.libXext xorg.libXrender xorg.libXi xorg.libXrandr
        alsa-lib ffmpeg_6.lib fontconfig freetype zlib stdenv.cc.cc.lib
      ];

      amberFor = pkgs:
        let
          libs = runtimeLibs pkgs;
          gradle = pkgs.gradle_8;
        in
        pkgs.stdenv.mkDerivation (finalAttrs: {
          pname = "amber";
          version = "1.0.0";
          src = self;

          nativeBuildInputs = [ gradle pkgs.jdk21 pkgs.cmake pkgs.ninja pkgs.gcc pkgs.makeWrapper pkgs.autoPatchelfHook ];
          buildInputs = libs;

          dontUseCmakeConfigure = true;
          autoPatchelfIgnoreMissingDeps = true;

          mitmCache = gradle.fetchDeps {
            inherit (finalAttrs) pname;
            data = ./nix/deps.json;
          };

          gradleFlags = [
            "-Pamber.desktopOnly=true"
            "-Pamber.version=${finalAttrs.version}"
            "-Porg.gradle.java.installations.auto-download=false"
            "-Porg.gradle.java.installations.paths=${pkgs.jdk21}"
          ];
          gradleBuildTask = ":desktopApp:createDistributable";
          gradleUpdateTask = ":desktopApp:createDistributable";

          doCheck = false;

          installPhase = ''
            runHook preInstall
            mkdir -p $out/lib $out/bin
            cp -r desktopApp/build/compose/binaries/main/app/Amber $out/lib/amber
            makeWrapper $out/lib/amber/bin/Amber $out/bin/amber \
              --prefix LD_LIBRARY_PATH : ${pkgs.lib.makeLibraryPath libs}:/run/opengl-driver/lib
            runHook postInstall
          '';

          meta = {
            description = "Amber, a YouTube Music client";
            homepage = "https://github.com/kelian-4/music";
            license = pkgs.lib.licenses.gpl3Plus;
            mainProgram = "amber";
            platforms = systems;
          };
        });
    in {
      packages = forAll (pkgs: rec {
        amber = amberFor pkgs;
        default = amber;
      });

      apps = forAll (pkgs: {
        default = {
          type = "app";
          program = "${self.packages.${pkgs.system}.amber}/bin/amber";
        };
        gradle-run = {
          type = "app";
          program = toString (pkgs.writeShellScript "amber-gradle-run" ''
            export JAVA_HOME=${pkgs.jdk21}
            export PATH=${pkgs.jdk21}/bin:${pkgs.cmake}/bin:${pkgs.ninja}/bin:${pkgs.gcc}/bin:${pkgs.ffmpeg_6}/bin:$PATH
            export LD_LIBRARY_PATH="${pkgs.lib.makeLibraryPath (runtimeLibs pkgs)}:/run/opengl-driver/lib''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
            exec ./gradlew -Pamber.desktopOnly=true :desktopApp:run "$@"
          '');
        };
      });

      devShells = forAll (pkgs: {
        default = pkgs.mkShell {
          packages = [ pkgs.jdk21 pkgs.cmake pkgs.ninja pkgs.gcc pkgs.ffmpeg_6 pkgs.rpm pkgs.fakeroot pkgs.binutils pkgs.xdg-utils ];
          shellHook = ''
            export JAVA_HOME=${pkgs.jdk21}
            export LD_LIBRARY_PATH="${pkgs.lib.makeLibraryPath (runtimeLibs pkgs)}:/run/opengl-driver/lib''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
          '';
        };
      });
    };
}
