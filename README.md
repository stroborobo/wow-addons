# Bo's WoW addons

Small personal tweaks. Each addon is its own folder, prefixed `Bo_` to avoid
name clashes, grouped under "Bo's stuff" in the addon list.

- `src/`: addons that work and get installed
- `wip/`: experiments or broken stuff, not installed

## Install

```sh
./link.sh                 # all clients
./link.sh _retail_        # just one
```

Symlinks `src/*` into each client's `Interface/AddOns`, so edits show up after
`/reload`. Which client loads an addon is controlled by `## Interface` in its TOC.

## Addons

- **Hush**: mutes target change/loss sounds and the big cat idle yawn.
- **Probe**: a remote eye for an agent. It runs the snippets in
  `src/Bo_Probe/Probes.lua` at login and on `/probe` and saves what they log
  in its SavedVariables, which the client writes on `/reload` or logout.
- **BuffCollapse** (wip): collapse the retail buff frame by default. Broken
  since the 12.x secret value/taint changes; Classic has no collapse button.

## Development

The dev shell (`flake.nix`, via direnv) has Lua 5.1 and lua-language-server
with the WoW API annotations from
[Ketho/vscode-wow-api](https://github.com/Ketho/vscode-wow-api), linked to
`.wow-api` and loaded by `.luarc.json`.

```sh
direnv exec . lua-language-server --check="$PWD" --checklevel=Warning
direnv exec . lua tools/probe-smoke.lua            # Probe outside the game
direnv exec . lua tools/probe-results.lua _forever_ 1   # newest Probe run
```

Claude Code gets the language server from the local plugin marketplace in
`.claude-plugin/` (registered as `wow-addons-local` in the user settings,
enabled in `.claude/settings.json`).
