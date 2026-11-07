{
  description = "WoW addon development: Lua 5.1, lua-language-server with WoW API annotations";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    # The WoW API annotations from the VS Code extension; not in nixpkgs.
    wow-api = {
      url = "github:Ketho/vscode-wow-api";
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
            packages = [ pkgs.lua5_1 pkgs.lua-language-server ];
            # .luarc.json can't name a store path, so it points at this link.
            shellHook = ''
              ln -sfn ${inputs.wow-api} .wow-api
            '';
          };
        });
    };
}
