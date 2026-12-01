#!/usr/bin/env python3
"""Generates src/Bo_Quartermaster/Data.lua from macros.tsv.

macros.tsv holds the decided macro set (which spells get a macro, the level
they are learned at, whether they get /startattack, and optionally a rank: a
macro for exactly that rank, casting "Name(Rank N)"; rules in README.md). This
script adds what the rules derive per spell: the short name, the stance a
Warrior ability needs, channels, ground spells, pet attack. Fails with exit
code 1 and writes nothing on a name over 16 characters or a name collision.

Usage: data/forever-spells/make-macros.py   (from anywhere)
"""
import csv
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
OUT = HERE.parent.parent / "src" / "Bo_Quartermaster" / "Data.lua"
SPELL_CHARS = 13  # 16 (macro name limit) minus "CL "

# Other macros cover these; no class macro of their own. Demon Skin/Armor:
# "WL Demon Armor" in src/Bo_Quartermaster/Fixed.lua upgrades by [known:].
EXCLUDE = {("WL", "Demon Skin"), ("WL", "Demon Armor")}

# Names Bo already uses that the scheme would cut worse.
NAMES = {("PA", "Seal of Righteousness"): "SoRighteous"}

# Cast name differs from the list name (Wowhead's disambiguation).
CAST = {"Feral Charge (Bear)": "Feral Charge"}

# SpellMisc Attributes_1 & 0x44 on Forever 1.60.1.70888 (wago.tools).
CHANNELS = {"Arcane Missiles", "Drain Life", "Drain Mana", "Drain Soul",
            "Health Funnel", "Hellfire", "Mind Control", "Mind Flay",
            "Mind Vision", "Penance", "Starshards", "Tranquility"}

# Ground AoE: cast at the cursor (Bo's macros), no /startattack.
GROUND = {"Blizzard", "Flamestrike", "Rain of Fire", "Hurricane", "Volley"}

# Buffs one button turns on and off, also in combat: the macro clicks the
# secure toggle button of src/Bo_Quartermaster/Toggles.lua (Bo, 14 Nov).
TOGGLES = {("PA", "Righteous Fury")}

# Spells used on the main target only (Bo: Affliction spreads DoTs, the pet
# must not follow every target switch).
PET_ATTACK = {("WL", "Shadow Bolt"), ("WL", "Immolate")}

# SpellShapeshift.ShapeshiftMask on Forever 1.60.1.70888 (wago.tools):
# allowed stances, 1 Battle, 2 Defensive, 3 Berserker. Not listed: any stance.
STANCES = {"Charge": [1], "Overpower": [1], "Mocking Blow": [1],
           "Retaliation": [1], "Sweeping Strikes": [1],
           "Taunt": [2], "Disarm": [2], "Revenge": [2], "Shield Block": [2],
           "Shield Wall": [2],
           "Intercept": [3], "Whirlwind": [3], "Pummel": [3],
           "Berserker Rage": [3], "Recklessness": [3],
           "Rend": [1, 2], "Shield Bash": [1, 2], "Thunder Clap": [1, 2],
           "Hamstring": [1, 3], "Execute": [1, 3]}
STANCE_NAME = {1: "Battle Stance", 2: "Defensive Stance", 3: "Berserker Stance"}


def camel(words):
    return "".join(w[0].upper() + w[1:] for w in words)


def short(spell, limit=SPELL_CHARS):
    """The name scheme, decided with Bo on 2026-11-12: first step that fits."""
    if spell.startswith("Seal of "):  # all seals as SoX, like Bo's (PA SoFury)
        return "So" + camel(spell[8:].replace("the ", "").split())[:limit - 2]
    if len(spell) <= limit:
        return spell
    t = re.sub(r"'|\s*\(.*\)|\bthe ", "", spell)
    steps = [t]
    t = re.sub(r"^(\w)\w* of (.*)$", lambda m: m[1] + "o" + camel(m[2].split()), t)
    t = re.sub(r"^(\w)\w* (\w)\w*: ", lambda m: m[1] + m[2] + " ", t)
    steps.append(t)
    t = t.replace("Resistance", "Res")
    steps.append(t)
    words = t.split()
    steps.append(camel(words))
    words = words[:-1] + [{"Totem": "T", "Weapon": "W"}.get(words[-1], words[-1])]
    steps.append(camel(words))
    if len(words) > 1:
        steps.append(camel([words[0][:3]] + words[1:]))
    for s in steps:
        if len(s) <= limit:
            return s
    return steps[2][:limit].rstrip()  # cut with spaces: "Create Health"


def body(cls, spell, startattack, rank=None):
    cast = CAST.get(spell, spell) + (f"(Rank {rank})" if rank else "")
    if (cls, spell) in TOGGLES:
        button = "BoQuToggle" + "".join(w[0] for w in cast.split())  # as Toggles.lua
        return f"#showtooltip {cast}\n/click {button}"
    lines = ["#showtooltip"]
    if startattack and spell not in GROUND:
        lines.append("/startattack")
    if (cls, spell) in PET_ATTACK:
        lines.append("/petattack")
    allowed = STANCES.get(spell) if cls == "WA" else None
    if allowed and len(allowed) == 1:
        lines.append(f"/cast [nostance:{allowed[0]}] {STANCE_NAME[allowed[0]]}")
    elif allowed:
        wrong = ",".join(f"stance:{s}" for s in (1, 2, 3) if s not in allowed)
        lines.append(f"/cast [{wrong}] {STANCE_NAME[allowed[0]]}")
    if spell in GROUND:
        lines.append(f"/cast [@cursor] {cast}")
    elif spell in CHANNELS:
        lines.append(f"/cast [nochanneling:{cast}] {cast}")
    else:
        lines.append(f"/cast {cast}")
    return "\n".join(lines)


def lua(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'


def main():
    rows = list(csv.DictReader(open(HERE / "macros.tsv"), delimiter="\t"))
    seen, errors, out = {}, [], {}
    for r in rows:
        cls, spell = r["class"], r["spell"]
        if (cls, spell) in EXCLUDE:
            continue
        rank = (r.get("rank") or "").strip() or None  # optional column
        # A ranked macro is named "<CL> <Spell> R<N>": the same scheme with
        # room left for " R<N>" (Earth Shock R1 -> "SH EarthShock R1").
        suffix = f" R{rank}" if rank else ""
        name = f"{cls} {NAMES.get((cls, spell)) or short(spell, SPELL_CHARS - len(suffix))}{suffix}"
        if len(name) > 16:
            errors.append(f"{name}: over 16 characters")
        if name in seen:
            errors.append(f"{name}: both {seen[name]} and {spell}")
        seen[name] = spell
        out.setdefault(cls, []).append(
            (name, CAST.get(spell, spell), int(r["level"]),
             body(cls, spell, r["startattack"] == "yes", rank), rank))
    if errors:
        print("\n".join(errors), file=sys.stderr)
        sys.exit(1)
    code = ["-- Generated by data/forever-spells/make-macros.py from macros.tsv; don't edit.",
            "local _, ns = ...", "ns.macros = {"]
    for cls in sorted(out):
        code.append(f"    {cls} = {{")
        for name, spell, level, b, rank in out[cls]:
            ranked = f" rank = {int(rank)}," if rank else ""
            code.append(f"        {{ name = {lua(name)}, spell = {lua(spell)}, level = {level},{ranked} body = {lua(b)} }},")
        code.append("    },")
    code.append("}")
    OUT.parent.mkdir(exist_ok=True)
    OUT.write_text("\n".join(code) + "\n")
    print(f"{OUT}: {sum(map(len, out.values()))} macros")


main()
