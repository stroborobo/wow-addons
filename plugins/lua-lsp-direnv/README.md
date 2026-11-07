# lua-lsp-direnv

Starts `lua-language-server` as `direnv exec . lua-language-server`. Claude Code
spawns LSP servers with its own PATH, not the direnv environment, so the binary
from the dev shell in `../../flake.nix` would not be found otherwise.

The WoW API annotations come from the same dev shell: its `shellHook` links them
to `.wow-api`, and `.luarc.json` loads them from there.
