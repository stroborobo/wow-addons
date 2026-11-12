# Forever class spells

Data for class macros on WoW Forever (client 1.60.1, build 70888): which
spells get a macro, and which of them need `/startattack`. Collected on
2026-11-12; the planned macro addon reads its exceptions from here.

## Plan it serves

- One macro per class spell, named `<CL> <Spell>`, `#showtooltip` and
  `/cast <Spell>`:
  - for attacks, with `/startattack` unless the spell starts auto attack
    itself;
  - for spells with ranks, so the highest rank sits on the bar. No automatic
    rank upgrade: lower ranks on purpose stay where they are.
- No macro for spells cast on others (ConsolePort's raid cursor doesn't
  target through macros), for self-replacing spells (Paladin auras, stances)
  or for rage/energy abilities that aren't attacks (their ranks replace
  each other).
- The addon walks the spellbook and applies these rules through the API;
  the files here are only for what the API can't tell.

## Files

- `class-spells.tsv`: candidate spells per class from Wowhead's Forever
  lists (`wowhead.com/forever/spells/abilities/<class>`, read as
  `g_listviews.spells.data` in a browser). Columns: `class spell type note
  ranks first_level attack macro`.
  - `type`: `ability` (rage/energy) or `spell` (mana), from the tooltip cost.
  - `note`: `friendly`, `self-replacing`, `self-replacing?` (unchecked:
    Hunter aspects, Mage armors and wards), `stance`.
  - `macro`: `startattack`, `rank` or empty.
  - Not authoritative: Wowhead's Forever lists include Season of Discovery
    rune spells and book ranks (one more rank than the trainer, e.g. Holy
    Light 9). Runes, passives and pet skills were removed by hand.
- `auto-attack.tsv`: for each attack spell of `class-spells.tsv`, how many
  of its spell IDs carry each auto attack flag, and the verdict
  `startattack_needed` (`yes`, `no`, `check` where a next-swing flag is
  also set).
- `fetch-flags.js`: recomputes `auto-attack.tsv` (see the file).

## Sources

- **Spell flags: wago.tools.** It publishes the client's DB2 tables for each
  build, Forever included (product `wowf`):
  `https://wago.tools/db2/<Table>/csv?build=1.60.1.70888`. Three tables:
  - `SpellMisc`: `Attributes_0` … `Attributes_16` bitfields, keyed by
    `SpellID`.
  - `SpellName`: names.
  - `SkillLineAbility`: which spells a skill line teaches; filters out
    NPC spells of the same name.
- **The bits**, as Wowhead names them under "Flags" on a spell page:
  - `Attributes_1 & 0x200`: "Initiates Combat (Enables Auto-Attack)"; auto
    attack starts when the key is pressed.
  - `Attributes_2 & 0x100000`: "Initiate Combat Post-Cast (Enables
    Auto-Attack)"; it starts after the cast.
  - `Attributes_0 & 0x4` or `0x400`: on next swing (Heroic Strike, Maul).
- **Checked in game** with the Probe (`src/Bo_Probe`, melee log, Paladin
  level 10, spell buttons without `/startattack`): Holy Strike and Judgement
  start auto attack themselves (Holy Strike already at the send event,
  Judgement only after), Seal of Righteousness doesn't. This matches the
  flags.
- **No in-game API** gives these flags (checked against the API
  documentation in `.wow-ui-source`). The spellbook API does answer the
  other rules: `C_Spell.IsSpellHarmful`, `IsSpellHelpful`, `IsSelfBuff`,
  `C_SpellBook.IsSpellBookItemLowRank`, `C_Spell.GetSpellPowerCost`.

## Open

- Partial counts (Claw 13 of 21, Swipe 6 of 16, Growl 7 of 15): probably
  pet or NPC spells with the same name that some skill line teaches; check
  by spell ID before relying on them.
- Hunter shots: melee `/startattack` is likely the wrong thing there; Auto
  Shot is a separate question.
- Which buffs replace each other (aspects, armors): the Probe's melee log
  records buffs removed and added per cast, out of combat only (auras are
  secret in combat).
