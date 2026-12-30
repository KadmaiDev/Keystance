-- Keystance rules: apply a profile automatically when gear changes. A rule is
--   { when = "shield" }, { when = "twohand" }, { when = "item", id = itemID } or
--   { when = "set", set = "Healing" } (an equipment set; from = "itemrack" for one of
--   ItemRack's), each with profile = "Prot".
-- The first matching rule wins (the player orders them). Gear swaps fire several events,
-- so it checks once, 0.3 s after the last one. It acts only when the profile the rules want
-- changes (equipping a shield), not on every gear change: a profile the player picked by
-- hand, an Undo, or "Stay" to the question isn't overridden by swapping a trinket later.
-- Applying goes through ns.ApplyProfile, so in combat it waits for combat to end, and
-- shared keybinds are asked about first; a switch the player queued in combat isn't
-- replaced. Off with /kst auto off; "Ask before switching" makes each switch a question.
-- Gear changes Keystance makes itself (Gear.lua) are ignored, and a switch leaves the new
-- profile's gear alone.
--
-- Talent specs (dual spec): each of the character's two specs can have a profile of its own
-- (c.specs = { [1] = "Ret", [2] = "Prot" }, 1 the primary and 2 the secondary), applied when
-- the player switches to that spec. That is the player choosing a role, so the whole
-- profile goes on, gear included, as if they had clicked it. The same On/Off and "Ask
-- before switching" apply.
local ADDON, ns = ...
if ns.disabled then return end -- another copy of Keystance is running (Core.lua)
local L = ns.L

local ipairs, pairs, pcall, type = ipairs, pairs, pcall, type
local GetInventoryItemID, GetTime = GetInventoryItemID, GetTime

local MAIN_HAND, OFF_HAND = 16, 17
local WAIT = 0.3

local function Char() return ns.char end

function ns.AutoOn() return not ns.db.settings.autoOff end
function ns.AskFirst() return ns.db.settings.askSwitch and true or false end

---------------------------------------------------------------------------
-- What's equipped
---------------------------------------------------------------------------
local function Equipped(slot)
    local id = GetInventoryItemID("player", slot)
    if type(id) == "number" and not (issecretvalue and issecretvalue(id)) then return id end
end

local function ItemKind(id)
    if not id then return nil end
    local _, _, _, equipLoc, _, classID, subclassID = C_Item.GetItemInfoInstant(id)
    return equipLoc, classID, subclassID
end

local TESTS = {
    -- A shield in the off hand (equip location, or armour class 4 subclass 6).
    shield = function()
        local loc, class, sub = ItemKind(Equipped(OFF_HAND))
        return loc == "INVTYPE_SHIELD" or (class == 4 and sub == 6)
    end,
    twohand = function()
        return ItemKind(Equipped(MAIN_HAND)) == "INVTYPE_2HWEAPON"
    end,
    item = function(rule)
        for slot = 1, 19 do
            if rule.id and Equipped(slot) == rule.id then return true end
        end
        return false
    end,
    set = function(rule)
        if rule.from == "itemrack" then return ns.ItemRackEquipped(rule.set) end
        if not (C_EquipmentSet and C_EquipmentSet.GetEquipmentSetIDs) then return false end
        for _, id in ipairs(C_EquipmentSet.GetEquipmentSetIDs() or {}) do
            local name, _, _, isEquipped = C_EquipmentSet.GetEquipmentSetInfo(id)
            if name == rule.set and isEquipped then return true end
        end
        return false
    end,
}

-- False for a rule that can't match: one watching an ItemRack set while ItemRack isn't
-- loaded (disabled) or has no set of that name. Such rules are skipped, and shown in red.
-- Allocates nothing: it runs on gear events.
local function Usable(rule)
    if rule.when ~= "set" or rule.from ~= "itemrack" then return true end
    return ns.ItemRackReady() and type(ItemRackUser.Sets[rule.set]) == "table"
end

-- Why a rule is ignored ("ItemRack isn't loaded"), or nil if it isn't.
function ns.RuleProblem(rule)
    if Usable(rule) then return nil end
    if not ns.ItemRackReady() then return L["ItemRack isn't loaded"] end
    return L["ItemRack has no set called %s"]:format(tostring(rule.set))
end

-- The equipment sets' names, for the Rules tab.
function ns.EquipmentSetNames()
    local names = {}
    if C_EquipmentSet and C_EquipmentSet.GetEquipmentSetIDs then
        for _, id in ipairs(C_EquipmentSet.GetEquipmentSetIDs() or {}) do
            local name = C_EquipmentSet.GetEquipmentSetInfo(id)
            if name then names[#names + 1] = name end
        end
    end
    table.sort(names)
    return names
end

---------------------------------------------------------------------------
-- Rules as sentences
---------------------------------------------------------------------------
local function ItemName(id)
    return (C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)) or L["item %d"]:format(id or 0)
end

-- "a shield is equipped", "Lionheart Helm is equipped"...
function ns.RuleCondition(rule)
    if rule.when == "shield" then return L["a shield is equipped"] end
    if rule.when == "twohand" then return L["a two-handed weapon is equipped"] end
    if rule.when == "item" then return L["%s is equipped"]:format(ItemName(rule.id)) end
    if rule.when == "set" and rule.from == "itemrack" then
        return L["the ItemRack set %s is equipped"]:format(tostring(rule.set))
    end
    if rule.when == "set" then return L["the %s set is equipped"]:format(tostring(rule.set)) end
    return tostring(rule.when)
end

-- "When a shield is equipped, use Prot."
function ns.RuleText(rule)
    local missing = not ns.FindProfile(rule.profile)
    return L["When %s, use %s."]:format(ns.RuleCondition(rule), tostring(rule.profile))
        .. (missing and ("  |cffff5555" .. L["(no such profile)"] .. "|r") or "")
end

---------------------------------------------------------------------------
-- Editing
---------------------------------------------------------------------------
function ns.AddRule(rule)
    local c = Char()
    if not c then return nil, L["Not logged in yet."] end
    if not ns.FindProfile(rule.profile) then return nil, L["No profile called %s."]:format(tostring(rule.profile)) end
    if rule.when == "item" and not rule.id then return nil, L["Choose the item first."] end
    if rule.when == "set" and not rule.set then return nil, L["Choose the equipment set first."] end
    c.rules[#c.rules + 1] = rule
    ns.ProfilesChanged()
    return rule
end

function ns.MoveRule(i, delta)
    local rules = Char().rules
    local j = i + delta
    if not rules[i] or not rules[j] then return end
    rules[i], rules[j] = rules[j], rules[i]
    ns.ProfilesChanged()
end

function ns.DeleteRule(i)
    table.remove(Char().rules, i)
    ns.ProfilesChanged()
end

---------------------------------------------------------------------------
-- Checking
---------------------------------------------------------------------------
-- The first rule that matches the gear now and names an existing profile.
function ns.MatchingRule()
    local c = Char()
    if not c then return nil end
    for _, rule in ipairs(c.rules) do
        local test = TESTS[rule.when]
        if test and Usable(rule) and ns.FindProfile(rule.profile) and test(rule) then return rule end
    end
end

-- The player (or ItemRack) changed gear, so the profile's own gear stays off.
local function Switch(key)
    ns.ApplyProfile(key, nil, nil, true)
end

-- Asks before a switch. `reason` starts the question ("A shield is equipped"); withGear:
-- the profile's gear goes on too (a spec switch), else it's left alone (a gear rule).
local function AskSwitch(reason, key, withGear)
    ns.Dialog("KEYSTANCE_SWITCH", {
        text = L["%s: switch to %s?"],
        button1 = L["Switch"],
        button2 = L["Stay"],
        OnAccept = function(_, data)
            if data.withGear then ns.ApplyProfile(data.key) else Switch(data.key) end
        end,
    })
    StaticPopup_Show("KEYSTANCE_SWITCH", reason, key, { key = key, withGear = withGear })
end

-- "a shield is equipped" as the start of a sentence.
local function Reason(rule)
    local reason = ns.RuleCondition(rule)
    return reason:sub(1, 1):upper() .. reason:sub(2)
end

local scheduled, lastEvent, scheduledAt = false, 0, 0
local lastWanted -- the profile the rules wanted at the last check
local Evaluate
Evaluate = function()
    -- Another gear event came in meanwhile: wait until the gear has been still for WAIT.
    if lastEvent > scheduledAt then
        scheduledAt = lastEvent
        return C_Timer.After(WAIT, Evaluate)
    end
    scheduled = false
    local c = Char()
    if not (c and ns.AutoOn()) then return end
    local rule = ns.MatchingRule()
    local want = rule and ns.FindProfile(rule.profile)
    -- Gear Keystance put on itself (a profile's gear, or Undo) isn't the player's choice:
    -- what it matches is simply where things stand now.
    if ns.GearQuiet() or ns.GearBusy() then
        lastWanted = want
        return
    end
    if want == lastWanted then return end -- nothing the rules care about changed
    lastWanted = want
    if not want or want == c.active then return end
    if ns.pendingProfile then return end -- the player's own queued switch comes first
    if ns.AskFirst() then return AskSwitch(Reason(rule), want) end
    ns.Notify(L["%s: switching to %s."]:format(Reason(rule), want))
    Switch(want)
end

local function GearChanged()
    lastEvent = GetTime()
    if scheduled then return end
    scheduled, scheduledAt = true, lastEvent
    C_Timer.After(WAIT, Evaluate)
end
ns.On("PLAYER_EQUIPMENT_CHANGED", GearChanged)
ns.On("EQUIPMENT_SWAP_FINISHED", GearChanged)
-- ItemRack swaps one item at a time; it says when a whole set is on (Gear.lua hooks it).
ns.GearSetFinished = GearChanged

---------------------------------------------------------------------------
-- Talent specs
---------------------------------------------------------------------------
-- Forever has dual spec: two talent groups, the second unlocked later, read as its own
-- talent window reads them (Blizzard_PlayerSpells, Camelot ClassTalentsFrame):
-- C_SpecializationInfo.GetActiveSpecGroup() is 1 or 2 and GetNumSpecGroups() how many the
-- character has. Every call is guarded. The game keeps separate action bars for each spec
-- and swaps them itself (seen in a saved file from the live game, 2026-12-19); when the new
-- spec's spells arrive isn't measured.
local SPECS = 2
local SPEC_WAIT = 0.5 -- for the new spec's spells to be in the spellbook before bars are filled

-- False on a client without dual spec (the Rules tab then leaves its buttons out).
function ns.HasSpecs()
    return type(C_SpecializationInfo) == "table" and type(C_SpecializationInfo.GetActiveSpecGroup) == "function"
end

-- The talent group in use (1 or 2), or nil if the game can't or won't say.
function ns.ActiveSpecGroup()
    if not ns.HasSpecs() then return nil end
    local ok, group = pcall(C_SpecializationInfo.GetActiveSpecGroup)
    if not ok or (issecretvalue and issecretvalue(group)) then return nil end
    if group == 1 or group == 2 then return group end
end

-- How many specs the character has unlocked (1 when the game can't say).
function ns.SpecCount()
    if type(GetNumSpecGroups) ~= "function" then return 1 end
    local ok, n = pcall(GetNumSpecGroups)
    if not ok or (issecretvalue and issecretvalue(n)) or type(n) ~= "number" then return 1 end
    return n
end

function ns.SpecName(group)
    return group == 1 and L["Primary spec"] or L["Secondary spec"]
end

-- The profile linked to a spec, if it still exists.
function ns.SpecProfile(group)
    local c = Char()
    local name = c and c.specs and c.specs[group]
    return name and ns.FindProfile(name) or nil
end

-- Links a profile to a spec (nil: none). Returns the profile's name (true when cleared), or
-- nil and why not.
function ns.SetSpecProfile(group, name)
    local c = Char()
    if not c then return nil, L["Not logged in yet."] end
    if group ~= 1 and group ~= 2 then return nil, L["Choose spec 1 (primary) or 2 (secondary)."] end
    local key = true
    if name ~= nil then
        key = ns.FindProfile(name)
        if not key then return nil, L["No profile called %s."]:format(tostring(name)) end
    end
    c.specs = c.specs or {}
    c.specs[group] = name ~= nil and key or nil
    ns.ProfilesChanged()
    return key
end

-- A profile's links follow its new name, and go with it when it's deleted (Profiles.lua).
function ns.SpecProfileRenamed(old, new)
    local c = Char()
    for group, name in pairs(c and c.specs or {}) do
        if name == old then c.specs[group] = new end
    end
end

-- True if any spec has a profile linked (the guide's "a way to switch").
function ns.HasSpecLink()
    for group = 1, SPECS do
        if ns.SpecProfile(group) then return true end
    end
    return false
end

-- Several events can announce one switch, and none says for certain what the others will,
-- so each only asks for a look, half a second later, at the group now in use. A switch is
-- that group differing from the last one seen, or the game's own event naming it as new
-- (so an early wrong reading can't hide a switch). Like the gear rules, it acts only on the
-- change: a profile picked by hand afterwards stays until the next spec switch. A profile
-- already in use is applied too if it was put on the other spec's bars (one profile can be
-- both specs'). ns.activeGroup is the spec it was put on; at login, the one in use.
local specSeen, specHint, specScheduled

-- Applies the profile of the spec now in use. The first time, that spec's own bars are saved
-- before anything changes them (Snapshot.lua), so it waits for the game to have loaded them.
local LOAD_WAIT, LOAD_TRIES = 2, 3
local function ApplySpecProfile(tries)
    local group, c = ns.ActiveSpecGroup(), Char()
    if group ~= specSeen or not (c and ns.AutoOn()) then return end
    local want = ns.SpecProfile(group)
    if not want or (want == c.active and ns.activeGroup == group) then return end
    if ns.pendingProfile then return end -- the player's own queued switch comes first
    if not ns.TakeSnapshot() and tries < LOAD_TRIES then
        return C_Timer.After(LOAD_WAIT, function() ApplySpecProfile(tries + 1) end)
    end
    if ns.AskFirst() then return AskSwitch(ns.SpecName(group), want, true) end
    ns.Notify(L["%s: switching to %s."]:format(ns.SpecName(group), want))
    ns.ApplyProfile(want)
end

local function CheckSpec()
    specScheduled = false
    local hint = specHint
    specHint = nil
    local group = ns.ActiveSpecGroup()
    if not group then return end
    local changed = (specSeen ~= nil and group ~= specSeen) or hint == group
    specSeen = group
    if not changed then return end
    ns.ProfilesChanged() -- the Rules tab says which spec is in use; Undo belongs to one
    ApplySpecProfile(1)
end

local function SpecEvent()
    if specScheduled then return end
    specScheduled = true
    C_Timer.After(SPEC_WAIT, CheckSpec)
end

-- (new group, the one before)
ns.On("ACTIVE_TALENT_GROUP_CHANGED", function(curr, prev)
    if issecretvalue and (issecretvalue(curr) or issecretvalue(prev)) then return SpecEvent() end
    if (curr == 1 or curr == 2) and curr ~= prev then specHint = curr end
    SpecEvent()
end)
ns.On("ACTIVE_COMBAT_CONFIG_CHANGED", function() SpecEvent() end)
ns.On("PLAYER_TALENT_UPDATE", function() SpecEvent() end)
-- The spec in use at login, to tell a later change from.
ns.On("PLAYER_ENTERING_WORLD", function()
    if specSeen == nil then
        specSeen = ns.ActiveSpecGroup()
        ns.activeGroup = specSeen
    end
end)

ns.AddCommand("spec", function(arg)
    local group, name = (arg or ""):match("^(%d+)%s*(.-)%s*$")
    group = tonumber(group)
    if (group == 1 or group == 2) and name ~= "" then
        local clear = name:lower() == "none"
        local ok, why = ns.SetSpecProfile(group, not clear and name or nil)
        if not ok then return ns.Print(why) end
    elseif arg ~= "" then
        return ns.Print(L["Type /kst spec 1 Name (primary) or /kst spec 2 Name (secondary); none instead of a name removes it."])
    end
    for g = 1, SPECS do
        ns.Print(L["%s: %s"]:format(ns.SpecName(g), ns.SpecProfile(g) or L["no profile"]))
    end
end)

ns.AddCommand("auto", function(arg)
    arg = (arg or ""):lower()
    local on
    if arg == "on" then on = true elseif arg == "off" then on = false else on = not ns.AutoOn() end
    ns.db.settings.autoOff = not on or nil
    ns.Print(on and L["Automatic switching is on: your rules pick the profile when your gear changes."]
        or L["Automatic switching is off."])
    ns.ProfilesChanged()
end)
