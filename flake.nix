{
  description = "KDE-style Quickshell taskbar — NixOS packaging with build-time KWin authorisation";

  # Pinned to the same nixpkgs branch as the target system (Plasma 6.6 on
  # 26.05 "Yarara"): the packaged quickshell must share a Qt ABI with the
  # system's org.kde.taskmanager / org.kde.pipewire QML modules it loads,
  # and its store path should match the system's quickshell build.
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

  outputs = { self, nixpkgs }: let
    pname = "quickshell-kde-taskbar";
    version = "0.1.0";
    systems = [ "x86_64-linux" "aarch64-linux" ];

    # Runtime payload only: QML tree + assets + seed config. Dev helpers,
    # docs, vendored reference sources (kde-ref/) and ned/ stay out of the
    # store — every archive//kde-ref mention in the QML is a comment.
    srcRegexes = [
      "^shell\\.qml$"
      "^config\\.json$"
      "^ui(/.*)?$"
      "^core(/.*)?$"
      "^services(/.*)?$"
      "^assets(/.*)?$"
    ];

    mkPackage = pkgs: pkgs.stdenv.mkDerivation {
      inherit pname version;

      src = pkgs.lib.sourceByRegex ./. srcRegexes;

      installPhase = let
        quickshell = pkgs.quickshell;
      in ''
        runHook preInstall

        install -d $out/share/${pname}
        cp -r shell.qml config.json ui core services assets $out/share/${pname}/

        # KWin grants blacklisted Wayland interfaces (window management,
        # screencast) only when an installed desktop entry's Exec= canonicalises
        # to the client's resolved /proc/<pid>/exe (kwin src/utils/serviceutils.h
        # + executable_path_proc.cpp). NixOS wraps quickshell, so a launched
        # bar's exe resolves to bin/.quickshell-wrapped — bake that path in at
        # build time instead of guessing at runtime. Fall back to the plain
        # path if a future nixpkgs stops wrapping.
        exe="${quickshell}/bin/.quickshell-wrapped"
        if [ ! -e "$exe" ]; then
          exe="${quickshell}/bin/quickshell"
        fi

        install -d $out/share/applications
        {
          echo "[Desktop Entry]"
          echo "Type=Application"
          echo "Name=Quickshell KDE Taskbar"
          echo "Comment=KWin authorisation for the Quickshell KDE-style taskbar"
          echo "NoDisplay=true"
          echo "Exec=$exe"
          echo "X-KDE-Wayland-Interfaces=org_kde_plasma_window_management,zkde_screencast_unstable_v1"
        } > $out/share/applications/org.quickshell.kde-taskbar.desktop

        # Launcher: placeholders substituted from nix/launcher.sh.
        mkdir -p $out/bin
        sed -e "s|@PNAME@|${pname}|g" \
            -e "s|@PAYLOAD@|$out/share/${pname}|g" \
            -e "s|@QUICKSHELL@|${quickshell}|g" \
            ${./nix/launcher.sh} > $out/bin/${pname}
        chmod +x $out/bin/${pname}

        runHook postInstall
      '';
    };
  in {
    packages = nixpkgs.lib.genAttrs systems (system: let
      pkgs = nixpkgs.legacyPackages.${system};
    in {
      default = mkPackage pkgs;
    });

    # Persistent install for non-Home-Manager setups: adds the package to the
    # system profile — its share/applications entry then lands in sycoca's
    # search path via /run/current-system/sw at the next login (or after
    # kbuildsycoca6) — and wires XDG autostart for KDE sessions.
    nixosModules.default = { pkgs, lib, ... }: let
      pkg = mkPackage pkgs;
    in {
      environment.systemPackages = [ pkg ];
      environment.etc."xdg/autostart/${pname}.desktop".text =
        lib.concatStringsSep "\n" [
          "[Desktop Entry]"
          "Type=Application"
          "Name=Quickshell KDE Taskbar"
          "Comment=KDE-style taskbar (Quickshell)"
          "Exec=${pkg}/bin/${pname}"
          "OnlyShowIn=KDE;"
          ""
        ];
    };
  };
}
