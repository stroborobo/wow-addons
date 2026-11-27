# Traces

Event traces recorded in the game, so tests outside it can follow the real
client.

`reflex-tracking-login.txt`: Bo_Probe's watch topic "tracking"
(`src/Bo_Probe/Probes.lua`) logged Reflex's minimap tracking around three
logins in the game, on 25 and 26 November 2026. One line per event:

```
2026-11-25 22:46:21 "EVENT"  "alive"  "on: a, b"  "reflex: a"  ["guid: X"]
```

- time, then the event (`PLAYER_ALIVE`, `MINIMAP_UPDATE_TRACKING`, ...)
- `alive` or `dead`
- `on:` the tracking types that were on
- `reflex:` what Reflex had remembered for the character at that moment
- `guid:` the character, only in newer traces; this one has none, so the
  replay splits it into logins at each `PLAYER_ALIVE` after 10 s of silence

Replay it against Bo_Reflex with stubbed WoW API (exit 0 when every line
matches):

```sh
direnv exec . lua tools/replay-tracking.lua data/traces/reflex-tracking-login.txt
```

The key `name` in lines 3 and 4 is not a tracking type. It is a leftover
from Quartermaster's older saved format, whose entries also carried the
character's name. Reflex now drops every remembered key whose value is not
`true` (`saved()` in `src/Bo_Reflex/Tracking.lua`). The replay seeds each
listed key as `true`, so `name` stays in its run and the line still matches.
