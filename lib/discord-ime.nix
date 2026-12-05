{ pkgs, kimeGtk3Cache }:

let
  # nixpkgs' Discord (1.0.138 pinned here, 1.0.159 on nixos-26.05) ships a
  # desktop_core that points the voice engine at libopenh264-2.5.1, but the
  # current web client only downloads OpenH264 2.7.0 and deletes 2.5.1 on
  # start. Viewing anyone's H.264 Go Live stream then fails (error 2012).
  # Discord 1.0.172 expects 2.7.0. Once nixpkgs catches up, its version wins.
  # Regenerate with nixpkgs' discord/update.py logic for the linux-stable entry.
  inherit (pkgs) lib;
  pinnedSource = lib.importJSON ./discord-source.json;
  moduleManifest = builtins.toJSON (
    lib.mapAttrs (_: mod: { installedVersion = mod.version; }) pinnedSource.modules
  );

  # Host 1.0.172 has no legacy module updater: with the updater enabled it only
  # looks in <host>/modules/<name>-<version>/. Disable it in build_info.json and
  # point localModulesRoot at the store modules. The staging below follows
  # nixpkgs by-name/di/discord (NixOS/nixpkgs#580512) for desktop_core's paths.
  stageModules = pkgs.writeShellScript "discord-stage-modules" ''
    modules_dir="''${XDG_CONFIG_HOME:-$HOME/.config}/discord/${pinnedSource.version}/modules"
    rm -rf "$modules_dir"
    mkdir -p "$(dirname "$modules_dir")"
    ln -s "$1" "$modules_dir"
  '';

  # The store module directory is read-only, so module updates must stay off.
  skipModuleUpdate = pkgs.writeShellScript "discord-skip-module-update" ''
    settings="''${XDG_CONFIG_HOME:-$HOME/.config}/discord/settings.json"
    [ -f "$settings" ] || exit 0
    ${pkgs.jq}/bin/jq -e '.SKIP_MODULE_UPDATE == true' "$settings" >/dev/null && exit 0
    ${pkgs.jq}/bin/jq '.SKIP_MODULE_UPDATE = true' "$settings" > "$settings.tmp" \
      && mv "$settings.tmp" "$settings"
  '';

  useNewerSource = lib.versionOlder pkgs.discord.version pinnedSource.version;
  discord =
    if useNewerSource then
      (pkgs.discord.override { source = pinnedSource; }).overrideAttrs (old: {
        inherit stageModules;
        postInstall = (old.postInstall or "") + ''
          echo ${lib.escapeShellArg moduleManifest} > $out/opt/Discord/modules/installed.json
          mkdir -p $out/opt/Discord/modules/{pending,discord_krisp/KMS/logs}
          build_info=$out/opt/Discord/resources/build_info.json
          ${pkgs.jq}/bin/jq --arg root "$out/opt/Discord/modules" \
            '.disableUpdater = true | .localModulesRoot = $root' \
            "$build_info" > "$TMPDIR/build_info.json"
          install -m 644 "$TMPDIR/build_info.json" "$build_info"
        '';
      })
    else
      pkgs.discord;
in
if !pkgs.stdenv.hostPlatform.isLinux then
  pkgs.discord
else
  pkgs.symlinkJoin {
    name = "discord-kime-${discord.version}";
    paths = [ discord ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    inherit (discord) meta;

    # Discord's Nix GTK cache does not include the kime module. Keep both
    # command aliases on the GTK3/XWayland path that supports composition.
    postBuild = ''
      rm "$out/bin/Discord" "$out/bin/discord"
      makeWrapper "${discord}/bin/Discord" "$out/bin/Discord" \
        --set GTK_IM_MODULE kime \
        --set GTK_IM_MODULE_FILE "${kimeGtk3Cache}" \
        --set GDK_BACKEND x11 \
        ${lib.optionalString useNewerSource "--run ${skipModuleUpdate}"} \
        --add-flags "--ozone-platform=x11 --gtk-version=3"
      ln -s Discord "$out/bin/discord"
    '';
  }
