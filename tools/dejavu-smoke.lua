-- Smoke test for Bo_DejaVu with stubbed WoW API: two characters share
-- friends (with notes) and ignores; adds, removals, note changes and a
-- not-yet-loaded empty list. Usage: direnv exec . lua tools/dejavu-smoke.lua
local frames, char = {}, nil
local chars = { A = { guid = "Player-A", friends = {}, ignores = {} }, B = { guid = "Player-B", friends = {}, ignores = {} } }
function CreateFrame() local f = { ev = {} }; function f:RegisterEvent(e) self.ev[e] = true end
  function f:SetScript(_, fn) self.fn = fn end; table.insert(frames, f); return f end
local function fire(e, ...) for _, f in ipairs(frames) do if f.ev[e] then f.fn(f, e, ...) end end end
C_Timer = { After = function(_, fn) fn() end }
function time() return 1000 end
function UnitGUID() return char and char.guid end
function UnitName() return char and char.guid end
local function find(list, name) for i, e in ipairs(list) do if e.name == name then return i end end end
local guids = { ["Kaal Smith"] = "G-Y", ["Nic Doe"] = "G-L" }
C_FriendList = {
  ShowFriends = function() end,
  GetNumFriends = function() return #char.friends end,
  GetFriendInfoByIndex = function(i) local e = char.friends[i]; return { name = e.name, notes = e.notes, guid = guids[e.name] } end,
  AddFriend = function(n, notes) if not find(char.friends, n) then table.insert(char.friends, { name = n, notes = notes }) end end,
  RemoveFriend = function(n) local i = find(char.friends, n); if i then table.remove(char.friends, i) end end,
  SetFriendNotes = function(n, notes) char.friends[find(char.friends, n)].notes = notes end,
  GetNumIgnores = function() return #char.ignores end,
  GetIgnoreName = function(i) return char.ignores[i].name end,
  AddIgnore = function(n) if not find(char.ignores, n) then table.insert(char.ignores, { name = n }) end end,
  DelIgnore = function(n) local i = find(char.ignores, n); if i then table.remove(char.ignores, i) end end,
}
Settings = { RegisterVerticalLayoutCategory = function() return {}, { AddInitializer = function() end } end,
  RegisterAddOnCategory = function() end, VarType = { Boolean = 1 },
  RegisterProxySetting = function() return { SetValueChangedCallback = function() end } end, CreateCheckbox = function() end }
function CreateSettingsListSectionHeaderInitializer() end
-- a login reloads the addon state: only the saved variables carry over
local function login(c, events)
  char = chars[c]
  frames = {}; assert(loadfile("src/Bo_DejaVu/DejaVu.lua"))("Bo_DejaVu", {}); fire("ADDON_LOADED", "Bo_DejaVu")
  fire("PLAYER_LOGIN")
  for _, e in ipairs(events or { "FRIENDLIST_UPDATE", "IGNORELIST_UPDATE" }) do fire(e) end
  for _, e in ipairs(events or { "FRIENDLIST_UPDATE", "IGNORELIST_UPDATE" }) do fire(e) end -- the server answers our adds
end
local function change() fire("FRIENDLIST_UPDATE"); fire("IGNORELIST_UPDATE") end

chars.A.friends = { { name = "Kaal Smith", notes = "tank" } }
chars.A.ignores = { { name = "Spammer" } }
login("A")
assert(BoDejaVuDB.friends["G-Y"].source.guid == "Player-A", "source kept")
login("B")
assert(find(chars.B.friends, "Kaal Smith") and chars.B.friends[1].notes == "tank", "friend + note to B")
assert(find(chars.B.ignores, "Spammer"), "ignore to B")
chars.B.friends[1].notes = "tank, nice"; change()          -- note changed on B
C_FriendList.AddFriend("Nic Doe"); change()                -- new friend on B
C_FriendList.DelIgnore("Spammer"); change()                -- unignored on B
login("A")
assert(chars.A.friends[find(chars.A.friends, "Kaal Smith")].notes == "tank, nice", "note to A")
assert(find(chars.A.friends, "Nic Doe"), "new friend to A")
assert(not find(chars.A.ignores, "Spammer"), "unignore to A")
C_FriendList.RemoveFriend("Nic Doe"); change()             -- removed on A
local saved = chars.A.ignores; chars.A.ignores = { { name = "Troll" } }; change()
chars.A.ignores = {}; login("A", { "FRIENDLIST_UPDATE" }) -- ignore list not loaded yet
assert(not BoDejaVuDB.ignores["troll"].removed, "empty list is no removal")
chars.A.ignores = { { name = "Troll" } }; fire("IGNORELIST_UPDATE")
login("B")
assert(not find(chars.B.friends, "Nic Doe"), "removal to B")
C_FriendList.AddFriend("Nic Doe"); change()                -- added again on B
login("A")
assert(find(chars.A.friends, "Nic Doe"), "re-add to A")
print("ok")
