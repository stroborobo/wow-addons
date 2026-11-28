-- Macros an addon keeps: one call makes sure a macro exists with a body.
-- The caller decides when to call and how to retry; ensureMacro refuses
-- what would fail or do harm (combat, macros not loaded yet, no free slot)
-- and says why. The open macro window is left to the caller: it is a
-- question of when to run (Blizzard's window saves its text on close and
-- may overwrite an edit), and only the caller knows when to try again.

-- Early in the login the client hasn't loaded the macros: every lookup
-- misses, and creating then makes duplicates. They are loaded once any
-- macro exists or the client has announced them (UPDATE_MACROS); the event
-- is what tells an account without macros from one not loaded yet.
local announced = false
local events = CreateFrame("Frame")
events:RegisterEvent("UPDATE_MACROS")
events:SetScript("OnEvent", function() announced = true end)

function BoCore.macrosLoaded()
    local account, character = GetNumMacros()
    return announced or account > 0 or character > 0
end

local SCOPES = { account = true, character = true, characterOnly = true }

local function trim(s)
    return (s or ""):gsub("%s+$", "")
end

-- Account macros come first and GetMacroIndexByName returns the first
-- match, so a character's own macro is looked for among those only.
local function characterIndex(name)
    local _, character = GetNumMacros()
    local base = Constants.MacroConsts.MAX_ACCOUNT_MACROS
    for index = base + 1, base + character do
        if GetMacroInfo(index) == name then return index end
    end
end

local function find(name, scope)
    if scope == "characterOnly" then return characterIndex(name) end
    local index = GetMacroIndexByName(name)
    if index and index > 0 then return index end
end

-- spec:
--   name      the macro's name; a macro of this name is the one kept
--   body      its text; compared without trailing whitespace
--   icon      file id for a new macro, and for updates unless keepIcon
--   scope     "account" (the default): found by name, account macros first
--             as the client does, created among the account macros;
--             "character": found the same way, created among the
--             character's macros (a shared macro that needn't take an
--             account slot; one moved to the account by hand is kept);
--             "characterOnly": found and created among the character's
--             macros only (a body that differs per character; an account
--             macro of the same name is never touched)
--   keepIcon  true: an update leaves the icon as it is (one set by hand)
--   rewrite   true: write even when the body is equal (to reset the icon)
-- Returns "created", "updated" or "ok" (already so), or false and a
-- reason: "combat", "macros not loaded" (every lookup would miss and make
-- duplicates), "no free slot".
function BoCore.ensureMacro(spec)
    if type(spec) ~= "table" or type(spec.name) ~= "string" or spec.name == ""
        or type(spec.body) ~= "string" or spec.icon == nil
        or (spec.scope ~= nil and not SCOPES[spec.scope]) then
        error("BoCore.ensureMacro{ name =, body =, icon =, scope = } needs a name, a body string, an icon,"
            .. " and scope nil, \"account\", \"character\" or \"characterOnly\"", 2)
    end
    if InCombatLockdown() then return false, "combat" end
    if not BoCore.macrosLoaded() then return false, "macros not loaded" end
    local account, character = GetNumMacros()
    local scope = spec.scope or "account"
    local body = trim(spec.body)
    local index = find(spec.name, scope)
    if index then
        if not spec.rewrite and trim(GetMacroBody(index)) == body then return "ok" end
        EditMacro(index, nil, not spec.keepIcon and spec.icon or nil, body)
        return "updated"
    end
    local perCharacter = scope ~= "account"
    if perCharacter and character >= Constants.MacroConsts.MAX_CHARACTER_MACROS
        or not perCharacter and account >= Constants.MacroConsts.MAX_ACCOUNT_MACROS then
        return false, "no free slot"
    end
    CreateMacro(spec.name, spec.icon, body, perCharacter)
    return "created"
end
