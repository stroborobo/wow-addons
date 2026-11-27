# Bo's WoW addons

My personal World of Warcraft addons, written for WoW Forever, the client
with `## Interface: 16001` in its TOC (Hush and Probe load in other clients
too). I play with a controller through the ConsolePort addon, so the
addons' own windows are built for its cursor, and the addons apply my own
defaults. Take this as code to read and borrow from, not as a package.

Each addon is its own folder, prefixed `Bo_` to avoid name clashes, grouped
under "Bo's stuff" in the addon list.

- `src/`: addons that work and get installed
- `wip/`: experiments or broken stuff, not installed
- `data/`: game data the addons and macros build on (`data/forever-spells/`:
  class spells and auto attack flags for Forever, with sources;
  `data/traces/`: event traces recorded in the game, replayed by tests)

## Read this before installing

**These are my settings, written without asking.** The addons are built for
one player (WoW Forever, controller, my macro names) and apply my defaults
as soon as they load. Nothing asks first, and most of it is not undone by
switching the addon off again. Take them as code to read and borrow from;
install one only after reading what it changes:

- **Quartermaster** creates macros and rewrites existing ones whose names
  match its scheme, in the account and character macro slots, at login and
  whenever spells or bags change.
- **Zap** keeps a macro named `0P Disenchant`.
- **Reflex** sets console variables (sound, self highlight) and the minimap
  tracking, the same townsfolk tracking on every character at each login.
- **Tea** changes the chat's font and channel names and replays old chat
  after `/reload`.
- **Stay** puts Blizzard windows back into the state it saved.
- **Fluffy** summons the character's last companion pet again whenever it
  is gone (after login, zoning, death, a taxi).
- **Hush** mutes sounds; **Glam** restyles text in Blizzard's UI.

Where an addon has an "Enabled" checkbox, it is under Options → AddOns →
Bo's stuff, and on by default.

## Install

```sh
./link.sh                 # all clients
./link.sh _retail_        # just one
```

Symlinks `src/*` into each client's `Interface/AddOns`, so edits show up after
`/reload`. Which client loads an addon is controlled by `## Interface` in its
TOC.

## Addons

Test commands run from the repo root in the dev shell (see Setup);
`tools/test.sh` runs them all.

| Addon | What it does | How to open | Test |
| --- | --- | --- | --- |
| Auren | Buff displays that work in combat (prototype) | shows at login | |
| Core | Shared code for the other addons | library | |
| Diva | Chat by voice and controller | key binding, category "Diva" | `lua tools/test-diva.lua` |
| Fluffy | Brings back the character's companion pet | `/fluffy` shows the remembered pet | |
| Glam | Readable text on the profession skill bars | nothing to open | `lua tools/glam-smoke.lua` |
| Hush | Mutes target change/loss sounds and the big cat yawn | nothing to open | |
| Nearby | Icons for crafting stations of your professions in range | `/nearby unlock`, `/nearby lock` | |
| Probe | Runs test snippets for an agent and saves what they log | `/probe`; minimap button menu | `lua tools/probe-smoke.lua` |
| Quartermaster | Class spell macros, consumable macros (`0C …`), minimap button | `/qm` | `lua tools/test-consumables.lua` |
| Rally | The group finder by controller | `/rally` or key binding, category "Rally" | `tools/sim.sh --test Bo_Rally` |
| Reflex | If this, then that: a setting changes in a situation | Options → AddOns → Bo's stuff | `lua tools/reflex-smoke.lua`, `tools/sim.sh --test Bo_Reflex` |
| Stay | Windows keep their state across `/reload` | nothing to open | `lua tools/stay-smoke.lua` |
| Tea | The chat: font, short channel names, chat back after `/reload` | shift-click a chat tab to copy | `lua tools/tea-smoke.lua` |
| Zap | Disenchanting by controller (needs Enchanting) | `/zap` or the macro `0P Disenchant` | `lua tools/disenchant-smoke.lua`, `tools/sim.sh --test Bo_Zap` |
| Deja-vu (`wip/`) | Experiment: friend and ignore lists shared by all characters | | `lua tools/dejavu-smoke.lua` |
| BuffCollapse (`wip/`) | Experiment, broken: collapse the Retail buff frame | | |

- **Auren**: my TBC WeakAuras for the Paladin, rebuilt for Forever. In
  combat Forever hides aura data from addons, so Auren hands its widgets to
  Blizzard's aura containers, which fill them. Most other classes get
  missing-buff reminders, Warlocks soul shards under the portrait, every
  class a creature type badge on the target. Nothing keyed to the time left.
- **Core**: windows as UI panels (`BoCore.panel`), scroll lists for the
  controller (`BoCore.scrollList`), the Bo's stuff options page. Addons
  that use it list `## Dependencies: Bo_Core`. Kept small: a bug here
  breaks every addon on it.
- **Diva**: macOS dictation types into the chat box; Diva picks the channel
  from a keyword at the start ("party, ...", "whisper Kaal ...",
  "reply ...") when the message is sent, and follows your group. One key
  binding of your own opens or sends the chat.
- **Fluffy**: remembers the companion pet per character and summons it
  again when the game took it (zoning, death, taxi, stealth, mount). A pet
  you dismiss stays away until you summon one.
- **Glam**: Blizzard's standard font, two points bigger, thick outline and
  shadow on the profession skill bars. Restyles text only, no taint.
- **Hush**: re-applies the mutes on every target change, since other addons
  may unmute them.
- **Nearby**: a small icon bar, like the buff bar, for the Cooking Fire,
  Anvil, Forge and other stations in range. Only stations of your own
  professions show. No sound, no message. Unlocked, the bar can be dragged.
- **Probe**: runs the snippets in `src/Bo_Probe/Probes.lua` at login and on
  `/probe` and saves what they log in its SavedVariables, which the client
  writes on `/reload` or logout. Probes listed with `ns.menu` also run from
  the right-click menu of the Bo's stuff minimap button, so a controller
  player needs no keyboard.
- **Quartermaster**: one macro per class spell (`<CL> <Spell>`, highest
  rank, `/startattack` by rule), created once the character knows the spell
  (up to level 10 as account macros, above as character macros). Only names
  in its generated `Data.lua` are managed (see `data/forever-spells/`).
  Consumable macros: `0C Food`, `0C Water`, `0C Health`, `0C Mana`,
  `0C Bandage`, `0C Weapon`, `0B Open`, `0P Fishy`, `0P Fishy Buff`, each
  rewritten with the best item in the bags. A button on the character
  window writes the equipped weapons into `0B Weapons`. The Bo's stuff
  minimap button (click: options, right click: actions of other addons)
  lives here. `/qm` reruns everything by hand.
- **Rally**: list yourself with roles, play style and newcomers; the
  activities you listed last are ticked again. Category, play style and the
  activity pick are Blizzard dropdowns that write only Rally's own saved
  values. Categories
  that need a comment (Custom) are left out: Blizzard's comment box refuses
  addon text.
- **Reflex**: rules join situations (fishing, in combat, dead) to actions
  (console variables changed and put back, minimap tracking switched on
  again), each a checkbox. Today: louder effects while fishing, self
  highlight in combat, tracking back after death. A new rule is one entry in
  `src/Bo_Reflex/Rules.lua`. Townsfolk tracking (Mailbox, trainers, ...) is
  the same on all characters, set at each login (checkbox, on by default).
- **Stay**: per character. Professions: the recipe last selected in each
  profession (a recipe a toast or link opens wins). The group finder's play
  style is recorded but not put back: restoring it tainted Blizzard's
  search, so it is switched off in the code. No objective tracker, for the
  same reason.
- **Tea**: replaces BasicChatMods and stays off while it is loaded. Font
  face and outline, short channel names, the level before player names, an
  icon for newcomers. After `/reload` the chat comes back; talk older than
  15 minutes and the intro lines every load prints are left out.
- **Zap**: needs the Enchanting profession; without it there is no window
  and no macro. Learns every item you disenchant. A glowing button
  disenchants the next bag copy (soulbound first); below, the other copies
  in groups, with the ones an equipment set or an `/equip` line keeps in
  red. A tray shows what disenchanting gave since login. `/zap list`,
  `/zap forget N` and `/zap clear` edit the list.
- **Deja-vu** (`wip/`): works and has a test, but isn't needed in Forever:
  friends are Battle.net title friends there, so account-wide already.
  Kept as the home for Recent Allies details later.
- **BuffCollapse** (`wip/`): broken since the 12.x secret value and taint
  changes; Classic has no collapse button. Kept as an experiment.

## Setup

1. Install Nix with flakes enabled and direnv, then run `direnv allow` in
   the repo. `.envrc` loads the dev shell from `flake.nix` and then
   `.envrc.local` if it exists (not in git; a place for `WOW_DIR` and
   `DIVA_SENTENCES`). The shell is defined for macOS only.
2. The dev shell has Lua 5.1, lua-language-server, ffmpeg and Python with
   Pillow, and links three sources into the repo (see Development).
3. The WoW install is found at `/Applications/World of Warcraft` unless
   `WOW_DIR` is set; every script uses that one name.
4. `tools/sim.sh` needs macOS on Apple Silicon, a Forever install and the
   addons linked into it by `./link.sh`: it copies them from the install.
   The simulator image is the flake input `wow-ui-sim`, pinned in
   `flake.lock`.
5. `tools/pad.sh` needs OpenJoystickDriver (the `ojd` command, not in the
   flake) and a `/reload` macro bound to a pad button (North by default).
   `send` and `reload` refuse unless WoW is the frontmost app.
6. Optional, only for Claude Code users: `.claude-plugin/` is a local
   plugin marketplace with the plugin `lua-lsp-direnv`, which starts the
   language server through direnv. Register the folder as a marketplace
   named `wow-addons-local` in your Claude Code user settings;
   `.claude/settings.json` already enables the plugin.

## Development

The dev shell links three sources into the repo (not checked in):

- `.wow-ui-source`: Blizzard's UI code for Forever, the `forever` branch of
  [Gethe/wow-ui-source](https://github.com/Gethe/wow-ui-source), one commit per
  client build. Read this for how the Forever UI works.
- `.wow-resources`: lists of every global function, event and CVar in
  Forever, the `forever` branch of
  [Ketho/BlizzardInterfaceResources](https://github.com/Ketho/BlizzardInterfaceResources).
  `tools/api-check.lua` uses them.
- `.wow-api`: type annotations from
  [Ketho/vscode-wow-api](https://github.com/Ketho/vscode-wow-api), loaded by
  `.luarc.json`. They follow Retail, so completion and types are only close
  for Forever; trust the two sources above where they differ.

The main command runs every test that needs no game; `--sim` adds the
simulator tests:

```sh
direnv exec . tools/test.sh
direnv exec . tools/test.sh --sim
```

It runs every `tools/*-smoke.lua` and `tools/test-*.lua` and the Reflex
trace replay. `tools/stubs.lua` holds the WoW API stubs those tests share.

The other tools, each with usage in its header. Prefix them with
`direnv exec .` outside the dev shell.

Checks:

```sh
lua tools/api-check.lua            # calls Forever doesn't have
lua-language-server --check="$PWD" --checklevel=Warning
lua tools/replay-tracking.lua data/traces/reflex-tracking-login.txt
                                   # Reflex against a trace Probe recorded
```

Probe, the loop with the running game:

```sh
lua tools/probe-results.lua _forever_ 1   # newest Probe run
tools/wtf-backup.sh _forever_             # archive WTF before a test session
```

Controller, end to end in the game:

```sh
tools/pad.sh start                 # virtual Xbox pad (stop, status)
tools/pad.sh send frames.jsonl     # play inputs (WoW must be in front)
tools/pad.sh reload                # reload macro, wait for Probe's save
```

Diva recordings, to compare speech recognizers:

```sh
tools/record-diva.sh               # the test sentences (--status, --devices)
tools/diva-live.sh record          # a play session; then review (status, devices)
```

Macros:

```sh
tools/macro-rename.py plan.json    # rename macros, keeping IDs (dry run; --write)
```

`tools/macro-plans/` holds two applied rename plans, kept as examples of
the input format for `macro-rename.py`.

Simulator:

```sh
tools/sim.sh OPie                  # load addons offline, list Lua errors
tools/sim.sh --test Bo_Reflex      # run sim/tests/Bo_Reflex in the simulator
```

Art and WeakAuras:

```sh
python3 tools/atlas-sheet.py --match footer --width 250- --tile 40 --out /tmp/a.png
                                   # pick UI art by eye (--help)
lua tools/wa-describe.lua WeakAuras.lua   # WeakAuras as they render, as Markdown
```

`tools/test-wa-describe.lua` tests `wa-describe.lua`.

After a client patch:

```sh
nix flake update wow-ui-source wow-resources
```

Per-character data in SavedVariables is keyed by `UnitGUID("player")`, not
by name and realm: Forever's `UnitName` gives only the first name, and early
in the login `GetRealmName` is still empty. Quartermaster's
`ns.characterStore` (`src/Bo_Quartermaster/Store.lua`) shows the pattern,
including moving entries from old name-realm keys.

Own windows are made for the controller and look like Blizzard's:

- Build them with `BoCore.panel` (`src/Bo_Core/Core.lua`). It holds what a
  tool can: a UI panel the panel manager places on the left beside other
  windows and closes on Escape (layout as frame attributes, never written
  into `UIPanelWindows`, which would taint it), the character window's
  sounds, ConsolePort's cursor (`ConsolePort:AddInterfaceCursorFrame`), and
  for windows with secure buttons (`secure = true`): never open in combat,
  close when it starts. Add behaviour with `HookScript`, not `SetScript`.
- Lists scroll with `BoCore.scrollList`: rows scrolled out above hide, so
  the cursor doesn't stop on a sliver of one.
- One cursor stop per row, on a grid the d-pad can step through (shared
  column centres); no interactive widgets inside a row.
- Never Blizzard dropdowns (`Blizzard_Menu`) for values Blizzard's code
  reads: ConsolePort clicks their items by running the script from addon
  code, which taints what they set. Its click on an ordinary button counts
  as a hardware event, so use own buttons. Rally still has three
  dropdowns; they write only Rally's own saved values.
- The look of the nearest Blizzard window: its templates and atlases,
  picked with `tools/atlas-sheet.py` and then judged in the game; readable
  text through Glam where Blizzard's is hard to read.
- English text, with the usual WoW words.

`tools/sim.sh` runs [wow-ui-sim](https://github.com/Osso/wow-ui-sim) natively
from its macOS release; it only reads the install and writes SavedVariables to
a temporary folder. `sim/!BoSimShim` and `sim/!BoSimShimSecure` fill client
APIs the simulator lacks and are never linked into the game. Tests in
`sim/tests/<addon>/` drive the real addon with `A_Admin.FireEvent` and the
manual clock; where the simulator has no state of its own, they stub the API
with what Probe recorded in the game.

## Patches to other addons

`patches/` holds local fixes to third-party addons, as unified diffs against
the addon folder (`patch -p1 -d <AddOns>`). An addon manager update overwrites
them, so the patched addon is taken out of it. Patches to addons whose license
forbids redistribution stay local: they are gitignored and not in this repo.

- `opie-forever-gamepad.patch` (local only; OPie is "All rights reserved"):
  OPie 8.10.2 on Forever, two fixes for rings on the gamepad camera stick:
  - The camera stick still turned the camera, because Forever ignores OPie's
    camera-speed CVar writes; OPie now also swallows the stick's events, as
    it already does for the left stick.
  - Releasing, rotating or opening a nested ring ignored the stick's choice:
    OPie's secure code uses the stick only while the cursor sits exactly at
    its centered position, and on Forever it sat at y=0.600386 instead of
    0.6; the tolerance is now about one pixel.

## License

ISC, see `LICENSE`. Exception: the data tables in
`src/Bo_Quartermaster/Connoisseur/` are MIT, by Gogo1951 (see the `LICENSE`
there).
