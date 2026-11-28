{
  description = "WoW addon development: Lua 5.1, lua-language-server with WoW API annotations";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    # Type annotations for the language server. They follow Retail, not
    # Forever; the two inputs below are the Forever sources.
    wow-api = {
      url = "github:Ketho/vscode-wow-api";
      flake = false;
    };
    # Blizzard's UI code for Forever, mirrored per client build. To update:
    # `nix flake update wow-ui-source wow-resources`.
    wow-ui-source = {
      url = "github:Gethe/wow-ui-source/forever";
      flake = false;
    };
    # Lists of every global function, event and CVar in Forever.
    wow-resources = {
      url = "github:Ketho/BlizzardInterfaceResources/forever";
      flake = false;
    };
    # The same two for Retail, for the addons that also load there.
    # To update: `nix flake update wow-ui-source-retail wow-resources-retail`.
    wow-ui-source-retail = {
      url = "github:Gethe/wow-ui-source/live";
      flake = false;
    };
    wow-resources-retail = {
      url = "github:Ketho/BlizzardInterfaceResources/live";
      flake = false;
    };
    # wow-ui-sim's macOS release (Apple Silicon), run by tools/sim.sh. As an
    # input its hash is pinned in flake.lock, so a replaced download fails.
    # To update: change the version here, then `nix flake update wow-ui-sim`.
    wow-ui-sim = {
      url = "https://github.com/Osso/wow-ui-sim/releases/download/v0.1.41/wow-ui-sim-v0.1.41-forever-macos-aarch64.dmg";
      flake = false;
    };
  };

  outputs = inputs@{ nixpkgs, ... }:
    let
      forAllSystems = nixpkgs.lib.genAttrs [ "aarch64-darwin" "x86_64-darwin" ];
    in
    {
      devShells = forAllSystems (system:
        let pkgs = import nixpkgs { inherit system; };
        in {
          default = pkgs.mkShell {
            # ffmpeg records the Diva test sentences from the microphone
            # (tools/record-diva.sh); macOS has no recorder on the command line.
            # Pillow reads the game's BLP textures (tools/atlas-sheet.py).
            packages = [ pkgs.lua5_1 pkgs.lua-language-server pkgs.ffmpeg
              (pkgs.python3.withPackages (ps: [ ps.pillow ])) ];
            # .luarc.json and tools/ can't name a store path, so they use links.
            shellHook = ''
              ln -sfn ${inputs.wow-api} .wow-api
              ln -sfn ${inputs.wow-ui-source} .wow-ui-source
              ln -sfn ${inputs.wow-resources} .wow-resources
              ln -sfn ${inputs.wow-ui-source-retail} .wow-ui-source-retail
              ln -sfn ${inputs.wow-resources-retail} .wow-resources-retail
              ln -sfn ${inputs.wow-ui-sim} .wow-ui-sim.dmg
            '';
          };
        });
    };
}
