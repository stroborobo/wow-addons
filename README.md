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
- **BuffCollapse** (wip): collapse the retail buff frame by default. Broken
  since the 12.x secret value/taint changes; Classic has no collapse button.
