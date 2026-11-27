#!/usr/bin/env python3
"""Rename or delete account macros in WoW's macros-cache.txt, keeping IDs.

Action bars point at the hex ID in a macro's VER line, not at its name or
position, so a rename that keeps the ID keeps every bar (tested in Retail on
2026-11-10). Run it only with WoW closed and after tools/wtf-backup.sh: the
client rewrites the file on logout.

Usage: tools/macro-rename.py PLAN.json [--write] [--wow DIR] [--account NAME]

PLAN.json maps a flavor folder to {old: new}; old is the exact macro name, or
"#<ID>" for a macro without a usable name; new is the new name, or null to
delete the macro:

    {"_retail_": {"0A All Trinkets": "0B Trinkets", "#000000000000000E": null}}

Every file is checked before any is written. A missing or ambiguous old name,
a new name that already exists or is longer than 16 characters, or an
unreadable file stops the run with exit code 1 and writes nothing. Without
--write it only prints what it would do. Line endings (CRLF) are kept.
"""
import json
import os
import re
import shutil
import sys
import tempfile
from pathlib import Path

HEAD = re.compile(r'^VER 3 ([0-9A-F]+) "([^"]*)" (.*)$')
MAX_NAME = 16


def parse(text):
    """Split a macros-cache.txt into [id, name, rest, lines] blocks."""
    out, cur = [], None
    for line in text.splitlines(keepends=True):
        bare = line.rstrip("\r\n")
        if cur is None:
            m = HEAD.match(bare)
            if not m:
                raise ValueError(f"unexpected line outside a macro: {bare!r}")
            cur = [m.group(1), m.group(2), m.group(3), [line]]
        else:
            cur[3].append(line)
            if bare == "END":
                out.append(cur)
                cur = None
    if cur is not None:
        raise ValueError("last macro has no END")
    return out


def check(flavor, blocks, mapping):
    """Return (actions, errors) for one file; actions pair a block with its new name."""
    names = {b[1] for b in blocks}
    actions, errors, targets = [], [], {}
    for old, new in mapping.items():
        hits = [b for b in blocks if (b[0] == old[1:] if old.startswith("#") else b[1] == old)]
        if len(hits) != 1:
            errors.append(f"{flavor}: {old!r} found {len(hits)} times")
            continue
        if new is not None and len(new) > MAX_NAME:
            errors.append(f"{flavor}: {new!r} is longer than {MAX_NAME} characters")
        if new is not None and new in names:
            errors.append(f"{flavor}: {new!r} already exists")
        if new is not None and targets.setdefault(new, old) != old:
            errors.append(f"{flavor}: {targets[new]!r} and {old!r} both become {new!r}")
        actions.append((hits[0], new))
    return actions, errors


def render(blocks, actions):
    todo = {id(b): new for b, new in actions}
    out = []
    for b in blocks:
        if id(b) in todo:
            new = todo[id(b)]
            if new is None:
                continue
            head = b[3][0]
            ending = head[len(head.rstrip("\r\n")):]
            b[3][0] = f'VER 3 {b[0]} "{new}" {b[2]}{ending}'
        out.extend(b[3])
    return "".join(out)


def main(argv):
    args = argv[1:]
    write = "--write" in args
    wow = Path(os.environ.get("WOW_DIR", "/Applications/World of Warcraft"))
    account = None
    if "--wow" in args:
        wow = Path(args[args.index("--wow") + 1])
    if "--account" in args:
        account = args[args.index("--account") + 1]
    plans = [a for a in args if a.endswith(".json")]
    if len(plans) != 1:
        print(__doc__, file=sys.stderr)
        return 1
    plan = json.loads(Path(plans[0]).read_text(encoding="utf-8"))

    checked, errors = [], []
    for flavor, mapping in plan.items():
        accounts = [p for p in (wow / flavor / "WTF" / "Account").glob("*") if (p / "macros-cache.txt").is_file()]
        if account:
            accounts = [p for p in accounts if p.name == account]
        if len(accounts) != 1:
            errors.append(f"{flavor}: {len(accounts)} accounts with macros; pass --account NAME")
            continue
        path = accounts[0] / "macros-cache.txt"
        try:
            with path.open(encoding="utf-8", newline="") as f:
                blocks = parse(f.read())
        except (OSError, ValueError) as e:
            errors.append(f"{path}: {e}")
            continue
        actions, errs = check(flavor, blocks, mapping)
        errors += errs
        checked.append((flavor, path, blocks, actions))
    if errors:
        print("\n".join(errors), file=sys.stderr)
        return 1

    for flavor, path, blocks, actions in checked:
        for b, new in actions:
            print(f"{flavor}: {b[0]} {b[1]!r} -> {'deleted' if new is None else repr(new)}")
        if write:
            # replace atomically: a crash must not leave a half-written macro file
            with tempfile.NamedTemporaryFile("w", encoding="utf-8", newline="", dir=path.parent, delete=False) as f:
                f.write(render(blocks, actions))
            shutil.copymode(path, f.name)
            os.replace(f.name, path)
    print("written" if write else "dry run, nothing written")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
