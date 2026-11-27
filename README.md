# Bo's WoW addons

Small personal tweaks. Each addon is its own folder, prefixed `Bo_` to avoid
name clashes, grouped under "Bo's stuff" in the addon list.

- `src/`: addons that work and get installed
- `wip/`: experiments or broken stuff, not installed
- `data/`: game data the addons and macros build on (`data/forever-spells/`:
  class spells and auto attack flags for Forever, with sources)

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
- **Fluffy** summons a companion pet at login.
- **Hush** mutes sounds; **Glam** restyles text in Blizzard's UI.

Where an addon has an "Enabled" checkbox, it is under Options → AddOns →
Bo's stuff, and on by default.

## Install

```sh
./link.sh                 # all clients
./link.sh _retail_        # just one
```

Symlinks `src/*` into each client's `Interface/AddOns`, so edits show up after
`/reload`. Which client loads an addon is controlled by `## Interface` in its TOC.

## Addons

- **Core**: shared code, a dependency of the addons that use it (`##
  Dependencies: Bo_Core`): windows as UI panels (`BoCore.panel`), scroll
  lists for the controller (`BoCore.scrollList`), the Bo's stuff options
  page (`BoCore.settingsSection`, `BoCore.booleanSetting`). Kept small: a
  bug here breaks every addon on it. No section on the options page.
- **Hush**: mutes target change/loss sounds and the big cat idle yawn.
- **Quartermaster** (Forever, working title): one macro per class spell, created as soon as the
  character knows it (up to level 10 as account macros, above as character
  macros) and rewritten when its text drifts from the rules. Manages only
  macros whose name is in its generated `Data.lua`
  (`data/forever-spells/make-macros.py`); `/qm` reruns it and lists
  class spells it doesn't handle.
- **Zap** (Forever, draft; `/zap` or the macro `0P Disenchant`): the
  disenchant window, learns every item you disenchant. A glowing card disenchants the next
  bag copy (soulbound first), or with nothing ready starts Disenchant to
  pick an item by hand; below, the rest in groups (Next: listed ones, the
  card's included, with counts; Available: other green-or-better weapons
  and armour in the bags; Kept, per copy: the copy an equipment set holds
  and one copy for an `/equip` line unless one is worn, in red, the second
  press disenchants; Previously: listed, none in the bags), listed ones
  with an X to forget. A tray at the bottom shows every item
  disenchanting gave since login with what is in the bags now; a new
  result lights its tile up and "+N" rises from it (its art chosen with
  `tools/atlas-sheet.py`). Enchanting's skill bar under the title. A UI
  panel as high as the professions window, beside other windows, closes
  in combat. `/zap list`, `/zap forget N` and `/zap clear` edit
  the list; the list Quartermaster kept moves over once. Tests: `lua tools/disenchant-smoke.lua`,
  `tools/sim.sh --test Bo_Zap`.
- **Diva** (Forever): chat by voice and controller. macOS dictation types,
  Diva picks the channel from a keyword at the start ("party, ...",
  "whisper Kaal ...", "reply ..."), follows your group, and opens or sends the
  chat on a key binding of your own (section "Diva").
- **Stay** (Forever, working title): Blizzard windows keep their state
  across `/reload`, per character. Professions: the recipe last selected
  in each profession (put back once per opening; a recipe a toast or link
  opens wins). No objective tracker: restoring it tainted Blizzard's
  tracker updates. Group finder: the play style
  of a new listing. One rule per window.
- **Tea** (Forever): the chat as you read it, in place of BasicChatMods.
  Font face and outline (each window keeps its size), short channel names,
  the level before player names, an icon for newcomers, shift-click a chat tab to copy its text,
  no minimize button on windows pulled out of the dock,
  and after `/reload` the chat comes back without markers, talk (say,
  party, whispers, ...) older than 15 minutes left out, and the intro lines
  every load prints again (addon prints, guild MOTD and system lines of the
  first 5 seconds) only once, fresh. Stays off while
  BasicChatMods is loaded. Test: `lua tools/tea-smoke.lua`.
- **Glam** (Forever): Blizzard's UI made up where it is hard to read. For
  now the text on the profession skill bars: Blizzard's standard font, two
  points bigger, thick outline, shadow. Restyles text only, no taint. Test:
  `lua tools/glam-smoke.lua`.
- **Rally** (Forever, working title): the group finder by controller. List
  yourself with roles, play style and newcomers; the activities
  you listed last are ticked again. Own buttons only, no dropdowns. Opens
  with `/rally` or a key binding (category "Rally"). No comment: Blizzard's
  comment box refuses addon text, so Custom is left out. Test:
  `tools/sim.sh --test Bo_Rally`.
- **Reflex** (Forever): if this, then that. Situations (fishing, in combat,
  dead) are joined to actions (change sound or other console variables and
  put them back afterwards, switch the minimap tracking on again) by rules,
  each a checkbox in its options. Today: louder effects while fishing, self
  highlight in combat, tracking back after death. A new rule is one line in
  `src/Bo_Reflex/Rules.lua`. Also: townsfolk tracking (Mailbox, trainers,
  ...) is the same on all characters, set at each login (checkbox, on by
  default).
- **Probe**: a remote eye for an agent. It runs the snippets in
  `src/Bo_Probe/Probes.lua` at login and on `/probe` and saves what they log
  in its SavedVariables, which the client writes on `/reload` or logout.
  Probes listed with `ns.menu` also run from the right-click menu of the
  Bo's stuff minimap button (Quartermaster), so a controller player needs
  no keyboard.
- **Deja-vu** (wip): friend and ignore lists shared by all characters.
  Not needed in Forever: friends are Battle.net title friends there, so
  account-wide already. Kept as the home for Recent Allies details later.
- **BuffCollapse** (wip): collapse the retail buff frame by default. Broken
  since the 12.x secret value/taint changes; Classic has no collapse button.

## Development

The dev shell (`flake.nix`, via direnv) has Lua 5.1, lua-language-server and
three sources, linked into the repo (not checked in):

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

```sh
direnv exec . lua tools/api-check.lua              # calls Forever doesn't have
direnv exec . lua-language-server --check="$PWD" --checklevel=Warning
direnv exec . lua tools/probe-smoke.lua            # Probe outside the game
direnv exec . lua tools/test-diva.lua              # Diva keywords and names
direnv exec . tools/record-diva.sh                 # record the Diva test sentences (--status, --devices)
direnv exec . tools/diva-live.sh record            # record a play session; then review (status, devices)
direnv exec . lua tools/probe-results.lua _forever_ 1   # newest Probe run
direnv exec . lua tools/replay-tracking.lua data/traces/reflex-tracking-login.txt  # Reflex against a trace Probe recorded
tools/wtf-backup.sh _forever_                       # archive WTF before a test session
tools/pad.sh start                                 # virtual Xbox pad for end-to-end tests
tools/pad.sh send frames.jsonl                     # play inputs (WoW must be in front)
tools/pad.sh reload                                # reload macro, wait for Probe's save
tools/macro-rename.py plan.json                    # rename macros, keeping IDs (dry run; --write)
tools/sim.sh OPie                                  # load addons offline in wow-ui-sim, list Lua errors
direnv exec . python3 tools/atlas-sheet.py --match footer --width 250- --tile 40 --out /tmp/a.png  # pick UI art by eye (--help)
tools/sim.sh --test Bo_Reflex                      # run sim/tests/Bo_Reflex in wow-ui-sim
nix flake update wow-ui-source wow-resources       # after a client patch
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
- Never Blizzard dropdowns (`Blizzard_Menu`): ConsolePort clicks their
  items by running the script from addon code, which taints what they set.
  Its click on an ordinary button counts as a hardware event, so use own
  buttons.
- The look of the nearest Blizzard window: its templates and atlases,
  picked with `tools/atlas-sheet.py` and then judged in the game; readable
  text through Glam where Blizzard's is hard to read.
- English text, with the usual WoW words.

`tools/sim.sh` runs [wow-ui-sim](https://github.com/Osso/wow-ui-sim) natively
from its macOS release; it only reads the install and writes SavedVariables to
a temporary folder. `sim/!BoSimShim` fills client APIs the simulator lacks and
is never linked into the game. Tests in `sim/tests/<addon>/` drive the real
addon with `A_Admin.FireEvent` and the manual clock; where the simulator has no
state of its own, they stub the API with what Probe recorded in the game.

Claude Code gets the language server from the local plugin marketplace in
`.claude-plugin/` (registered as `wow-addons-local` in the user settings,
enabled in `.claude/settings.json`).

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
