# Agent guide

Read the section "Working with Bo" in [README.md](README.md) before you
start, and "Development" there for tools and tests. They are the rules;
this file only makes sure they are found.

- Run tools as `direnv exec . <command>` from the repo root.
- Done means `direnv exec . tools/test.sh --sim` exits 0: check the exit
  code itself, and commit only after it.
- Commit on your own branch, never on `main`; never push, never merge.
- Report what you changed, what you looked up and where, what you decided
  on your own, and what you could not verify.
