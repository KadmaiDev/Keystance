-- Keystance profiles: a character's bars and bar keys saved under a name ("Ret", "Prot",
-- "Holy"), applied on request, with one-step undo and a way back to the "Before Keystance"
-- snapshot. Profiles belong to one character (spells differ by class). A profile can also
-- carry gear (Gear.lua): an ItemRack set (p.itemrack) or items of its own (p.gear), which go
-- on first; Undo puts the previous gear back.
--
-- A profile holds action slots 1-180 and the keys of bar buttons (commands that fire an
-- action slot); movement, windows and every other key are never part of it. Applying
-- changes only what differs; anything that can't be set is reported and its slot is left
-- as it was. Every change first records the whole setup, so Undo puts all of it back.
-- In combat, changes wait for combat to end.
local ADDON, ns = ...
if ns.disabled then return end -- another copy of Keystance is running (Core.lua)
local L = ns.L

local pairs, ipairs, type, time, next = pairs, ipairs, type, time, next
local GetCursorInfo = GetCursorInfo
local GetBindingAction, GetBindingKey, GetBindingText = GetBindingAction, GetBindingKey, GetBindingText

local MAX_NAME = 24

local function Print(msg) ns.Print(msg) end
local function Notify(msg) ns.Notify(msg) end

local function Copy(t)
    if type(t) ~= "table" then return t end
    local c = {}
    for k, v in pairs(t) do c[k] = Copy(v) end
    return c
end

local function Char() return ns.char end

-- A tidy profile name, or nil and why not.
function ns.CleanProfileName(name)
    name = (name or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then return nil, L["A profile needs a name."] end
    if #name > MAX_NAME then return nil, L["Profile names can be up to %d letters."]:format(MAX_NAME) end
    return name
end

-- The character's profiles as a sorted list of names.
function ns.ProfileNames()
    local names = {}
    for name in pairs(Char() and Char().profiles or {}) do names[#names + 1] = name end
    table.sort(names, function(a, b) return a:lower() < b:lower() end)
    return names
end

-- Finds a profile by name, ignoring case.
function ns.FindProfile(name)
    name = (name or ""):lower()
    for key in pairs(Char() and Char().profiles or {}) do
        if key:lower() == name then return key end
    end
end

-- The current bars and bar keys as a profile.
local function Capture()
    local state = ns.CurrentState()
    local binds, nBinds = {}, 0
    for command, keys in pairs(state.binds) do
        if ns.IsBarCommand(command) then
            binds[command] = keys
            nBinds = nBinds + #keys
        end
    end
    local nSlots = 0
    for _ in pairs(state.slots) do nSlots = nSlots + 1 end
    local now = time()
    return { slots = state.slots, binds = binds, nSlots = nSlots, nBinds = nBinds, created = now, updated = now }
end

-- Saves the current setup as a profile. Replaces one of that name only if `replace`.
-- Returns the name, or nil and why not.
function ns.SaveProfile(name, replace)
    local c = Char()
    if not c then return nil, L["Not logged in yet."] end
    local clean, why = ns.CleanProfileName(name)
    if not clean then return nil, why end
    local existing = ns.FindProfile(clean)
    if existing and not replace then return nil, L["There's already a profile called %s."]:format(existing) end
    local p = Capture()
    if existing then
        local old = c.profiles[existing]
        p.created, p.gear, p.itemrack, p.icon = old.created, old.gear, old.itemrack, old.icon -- Update keeps them
        -- With Keystance's own gear, Update saves the gear worn now too: the slots the profile
        -- has gear for (a weapons-only profile stays weapons-only; a slot worn empty now drops
        -- out). If the game hasn't loaded the items yet, the old gear stays.
        if ns.ProfileGear(old) == "items" then
            local items, why
            if ns.GearBusy() then
                why = L["your gear is still being changed; Update again once it's done"]
            else
                items, why = ns.CaptureGear(ns.GearSlotsOf(old.gear))
            end
            if items then
                p.gear = next(items) and items or nil
            else
                Print(L["Gear not saved: %s"]:format(why))
            end
        end
        c.profiles[existing] = nil
    end
    c.profiles[clean] = p
    ns.NameBindings()
    ns.ProfilesChanged()
    return clean
end

function ns.RenameProfile(old, new)
    local c = Char()
    local key = ns.FindProfile(old)
    if not key then return nil, L["No profile called %s."]:format(tostring(old)) end
    local clean, why = ns.CleanProfileName(new)
    if not clean then return nil, why end
    local other = ns.FindProfile(clean)
    if other and other ~= key then return nil, L["There's already a profile called %s."]:format(other) end
    if clean ~= key then c.profiles[clean], c.profiles[key] = c.profiles[key], nil end
    if c.active == key then c.active = clean end
    -- A switch to it waiting for combat to end follows the new name.
    if ns.pendingProfile == key then
        ns.pendingProfile = nil
        ns.ApplyProfile(clean)
    end
    for _, rule in ipairs(c.rules) do
        if rule.profile == key then rule.profile = clean end -- rules follow the rename
    end
    ns.SpecProfileRenamed(key, clean) -- so does a talent spec's link (Rules.lua)
    ns.ProfileRenamed(key, clean) -- and its key
    ns.ProfilesChanged()
    return clean
end

function ns.DuplicateProfile(name, new)
    local c = Char()
    local key = ns.FindProfile(name)
    if not key then return nil, L["No profile called %s."]:format(tostring(name)) end
    local clean, why = ns.CleanProfileName(new)
    if not clean then return nil, why end
    if ns.FindProfile(clean) then return nil, L["There's already a profile called %s."]:format(ns.FindProfile(clean)) end
    local p = Copy(c.profiles[key])
    p.created, p.updated = time(), time()
    c.profiles[clean] = p
    ns.NameBindings()
    ns.ProfilesChanged()
    return clean
end

-- Sets a profile's gear: items of its own ({ [slot] = item string }, or nil for none), or
-- an ItemRack set by name (nil for none).
function ns.SetProfileGear(name, items)
    local key = ns.FindProfile(name)
    if not key then return nil, L["No profile called %s."]:format(tostring(name)) end
    Char().profiles[key].gear = (items and next(items)) and items or nil
    ns.ProfilesChanged()
    return key
end

-- Sets a profile's icon (nil: automatic).
function ns.SetProfileIcon(name, icon)
    local key = ns.FindProfile(name)
    if not key then return nil end
    Char().profiles[key].icon = icon
    ns.ProfilesChanged()
    if ns.RefreshSpellPanel then ns.RefreshSpellPanel() end
    return key
end

-- Sets one slot of a profile's own gear (nil: leave that slot alone).
function ns.SetGearSlot(name, slot, item)
    local key = ns.FindProfile(name)
    if not key then return nil, L["No profile called %s."]:format(tostring(name)) end
    local p = Char().profiles[key]
    p.gear = p.gear or {}
    p.gear[slot] = item
    if not next(p.gear) then p.gear = nil end
    ns.ProfilesChanged()
    return key
end

function ns.SetProfileItemRack(name, set)
    local key = ns.FindProfile(name)
    if not key then return nil, L["No profile called %s."]:format(tostring(name)) end
    Char().profiles[key].itemrack = set
    ns.ProfilesChanged()
    return key
end

function ns.DeleteProfile(name)
    local c = Char()
    local key = ns.FindProfile(name)
    if not key then return nil, L["No profile called %s."]:format(tostring(name)) end
    c.profiles[key] = nil
    if c.active == key then c.active = nil end
    ns.SpecProfileRenamed(key, nil) -- a talent spec linked to it has no profile now
    ns.ProfileDeleted(key)
    ns.ProfilesChanged()
    return key
end

---------------------------------------------------------------------------
-- Applying, undo and restore
---------------------------------------------------------------------------
local function Report(what, slots, keys, failures)
    Notify(L["%s (%d slots, %d keys changed)."]:format(what, slots, keys))
    if #failures > 0 then
        Print(L["%d couldn't be set and were left as they were:"]:format(#failures))
        for i = 1, math.min(#failures, 6) do Print("  " .. failures[i]) end
        if #failures > 6 then Print(L["  and %d more."]:format(#failures - 6)) end
    end
end

-- What a change touched: the slots and keys that differ between `before` and now, and
-- every slot it wrote (one of two macros of a name looks the same as the other), so an undo
-- puts back those and nothing else (not changes the player made since).
local function Touched(before, written)
    local after = ns.CurrentState()
    local slots, keys = {}, {}
    for slot = 1, ns.MANAGED_SLOTS do
        if (written and written[slot]) or not ns.SameAction(before.slots[slot], after.slots[slot]) then
            slots[slot] = true
        end
    end
    local was, now = {}, {}
    for command, list in pairs(before.binds) do
        for _, key in ipairs(list) do was[key] = command end
    end
    for command, list in pairs(after.binds) do
        for _, key in ipairs(list) do now[key] = command end
    end
    for key, command in pairs(was) do
        if now[key] ~= command then keys[key] = true end
    end
    for key, command in pairs(now) do
        if was[key] ~= command then keys[key] = true end
    end
    return slots, keys
end

-- The undo record for a change from `before`: what it touched, with how things were.
-- `extra` adds what else it changed: gear (the gear it replaced), homes (where items it put
-- into empty slots came from), profileBinds (profiles' saved keys before), keySlots (which
-- profile each Profile N keybind belonged to before: { [n] = name or false }). `group` is the
-- talent spec it was made in: each has its own bars.
local function Record(before, label, extra)
    extra = extra or {}
    local slots, keys = Touched(before, extra.written)
    return { state = before, only = slots, keys = keys, gear = extra.gear, homes = extra.homes,
        profileBinds = extra.profileBinds, keySlots = extra.keySlots, label = label, at = time(),
        group = ns.ActiveSpecGroup() }
end

-- Applies a state now, recording the setup before it for Undo. `done` is said afterwards
-- ("Prot applied"); `undo` names the change for the Undo button ("applying Prot").
-- options.gearChanged says gear is going on too, options.gearBefore is the gear it
-- replaces and options.gearHomes where the items it puts into empty slots came from;
-- options.profileBinds and options.keySlots what else it changed (see Record); all kept for
-- Undo. `onDone` gets the slots left waiting for a spell (Apply.lua) and the undo record, if
-- one was made.
local function Change(state, options, done, undo, onDone)
    local c = Char()
    local before = ns.CurrentState()
    local ok, slots, keys, failures, written, unlearned = ns.ApplyState(state, options)
    if not ok then
        Print(L["Nothing changed: %s."]:format(slots))
        return false
    end
    local record
    if slots + keys > 0 or options.gearChanged or options.keySlots then
        record = Record(before, undo, { gear = options.gearBefore, homes = options.gearHomes,
            profileBinds = options.profileBinds, keySlots = options.keySlots, written = written })
        c.lastChange = record
        if ns.StatusStale then ns.StatusStale() end
    end
    if onDone then onDone(unlearned, record) end
    Report(done, slots, keys, failures)
    ns.ProfilesChanged()
    return true
end

ns.ApplyChange = Change

-- Records the setup from before a change made elsewhere (a drop), for Undo; `extra` as Record.
function ns.RecordChange(before, label, extra)
    local c = Char()
    if c then c.lastChange = Record(before, label, extra) end
    if ns.StatusStale then ns.StatusStale() end -- the strip's Undo follows
end

-- True if the change was to the bars of the talent spec not in use: undone here, it would
-- put that spec's bars over this one's. (A change to keys alone can be undone in either.)
local function OtherSpec(last)
    local group = ns.ActiveSpecGroup()
    if not (group and last.group) or last.group == group then return false end
    return last.only == nil or next(last.only) ~= nil
end

-- What the Undo button would undo ("applying Prot"), or nil.
function ns.UndoLabel()
    local c = Char()
    local last = c and c.lastChange
    return last and not OtherSpec(last) and last.label or nil
end

-- True if applying the profile would change keys shared by every character.
local function ChangesSharedKeys(p)
    if not ns.SharedKeybinds() then return false end
    local _, keyChanges = ns.CountChanges(p, "bars")
    return keyChanges > 0
end

---------------------------------------------------------------------------
-- Spells the profile in use has that the character hasn't learned yet: their slots were left
-- as they were, and each gets its spell once it's learned (a talent's spell can arrive a
-- moment after a spec switch). Only until another profile or spec is in use, or a /reload,
-- and never over something the player has put there meanwhile.
---------------------------------------------------------------------------
local LOOK_WAIT = 1 -- for the spellbook to settle after a spell is learned
-- { p = the profile, group = the talent spec, slots = { [slot] = what it held, or false },
-- record = the undo record of applying it, if it changed anything }
local waiting
local lookScheduled = false
local PlaceLearned

local function Look()
    lookScheduled = false
    if waiting then ns.OutOfCombat("learned", PlaceLearned) end
end
local function LookSoon()
    if not waiting or lookScheduled then return end
    lookScheduled = true
    C_Timer.After(LOOK_WAIT, Look)
end

PlaceLearned = function()
    local c, w = Char(), waiting
    if not w then return end
    -- Another profile, an undo, or the other talent spec, whose bars are its own.
    if c.profiles[c.active or ""] ~= w.p or ns.ActiveSpecGroup() ~= w.group then
        waiting = nil
        return
    end
    if GetCursorInfo() then return LookSoon() end -- placing would drop what the player holds
    local book = ns.ScanBook()
    local learned, names = {}, {}
    for slot, held in pairs(w.slots) do
        local want, have = w.p.slots[slot], ns.DescribeSlot(slot)
        if not want or ns.SameAction(want, have) or not ns.SameAction(held or nil, have) then
            w.slots[slot] = nil -- there already, or the player has changed the slot
        elseif not ns.Unlearned(want, book) then
            learned[slot], w.slots[slot] = true, nil
            names[#names + 1] = want.name or tostring(want.id)
        end
    end
    if not next(w.slots) then waiting = nil end
    if #names == 0 then return end
    local before = ns.CurrentState()
    local ok, slots, keys, failures, written = ns.ApplyState(w.p, { keys = false, only = learned })
    if not ok then return end
    table.sort(names)
    if w.record and c.lastChange == w.record then
        -- Part of the switch: one Undo takes back both.
        for slot in pairs(written) do w.record.only[slot] = true end
    elseif slots > 0 then
        ns.RecordChange(before, L["placing %s"]:format(table.concat(names, ", ")), { written = written })
    end
    Report(L["Learned and put in place: %s"]:format(table.concat(names, ", ")), slots, keys, failures)
    ns.ProfilesChanged()
end

local function WaitForSpells(p, unlearned, record)
    waiting = nil
    if not next(unlearned) then return end
    waiting = { p = p, group = ns.ActiveSpecGroup(), slots = unlearned, record = record }
    LookSoon() -- it may have been learned already, with no event to come
end

ns.On("SPELLS_CHANGED", function() LookSoon() end)
ns.On("LEARNED_SPELL_IN_SKILL_LINE", function() LookSoon() end)

-- Applies a profile, now or after combat: its gear first, then bars and keys. keys = false
-- leaves keys alone ("bars only"); noGear leaves gear alone (a rule switching because the
-- player changed gear mustn't undo that change). While this character shares the account's
-- keybinds, changing keys would change them for every character, so it asks first (owner's
-- decision, PLAN.md); `ownFirst` is the answer "own keybinds, then apply", done in the same
-- step as the apply, so nothing queued in between can write the shared keys. Whether keys
-- would change is checked again when it runs (after combat, things may differ).
function ns.ApplyProfile(name, keys, ownFirst, noGear)
    local c = Char()
    local key = ns.FindProfile(name)
    if not key then return Print(L["No profile called %s. /kst profiles lists them."]:format(tostring(name))) end
    if keys ~= false and not ownFirst and ChangesSharedKeys(c.profiles[key]) then
        return ns.AskSharedKeybinds(key, noGear)
    end
    local now = ns.OutOfCombat("apply", function()
        ns.pendingProfile = nil
        local p = c.profiles[key]
        if not p then return end -- deleted meanwhile
        -- Everything that could stop it is checked before the gear starts moving.
        local ok, why = ns.CanChange(p, keys ~= false)
        if not ok then return Print(L["%s not applied: %s."]:format(key, why)) end
        if keys ~= false and ns.SharedKeybinds() then
            if ownFirst then
                ns.OwnKeybindsFirst()
                Notify(L["This character now has its own keybinds. Your other characters keep theirs."])
            elseif ChangesSharedKeys(p) then
                return ns.AskSharedKeybinds(key, noGear)
            end
        end
        local gearBefore, gearChanged, gearHomes
        if not noGear then gearBefore, gearChanged, gearHomes = ns.StartProfileGear(p) end
        local done = Change(p, { keys = keys ~= false, scope = "bars", gearBefore = gearBefore, gearChanged = gearChanged,
            gearHomes = gearHomes, ownKeys = ownFirst },
            L["%s applied"]:format(key), L["applying %s"]:format(key), function(unlearned, record)
                c.active = key
                ns.activeGroup = ns.ActiveSpecGroup()
                WaitForSpells(p, unlearned, record)
            end)
        if done and waiting then Print(L["Spells you haven't learned yet go in their slots as soon as you learn them."]) end
    end)
    if not now then
        -- Shown on the profile switcher until combat ends (another click changes or cancels it).
        ns.pendingProfile = key
        Notify(L["%s will apply when combat ends."]:format(key))
        ns.ProfilesChanged()
    end
end

-- Drops a profile switch waiting for combat to end.
function ns.CancelPendingProfile()
    local key = ns.pendingProfile
    if not key then return false end
    ns.pendingProfile = nil
    ns.CancelWaiting("apply")
    Notify(L["Switching to %s cancelled."]:format(key))
    ns.ProfilesChanged()
    return true
end

-- True if the undo record is whole: { state, only = { [slot] = true }, keys = { [key] = true },
-- gear = { [slot] = item string or false }, homes = { [Key] = place }, profileBinds =
-- { [name] = binds }, keySlots = { [n] = name or false } } (all but state optional).
-- Else false and what's damaged.
local function CheckRecord(last)
    if type(last) ~= "table" or (last.group ~= nil and type(last.group) ~= "number") then
        return false, L["its record"]
    end
    local ok, why = ns.CheckState(last.state, true)
    if not ok then return false, why end
    local function Set(t, keyType)
        if t == nil then return true end
        if type(t) ~= "table" then return false end
        for k in pairs(t) do if type(k) ~= keyType then return false end end
        return true
    end
    if not (Set(last.only, "number") and Set(last.keys, "string")) then return false, L["its list of changes"] end
    if last.gear ~= nil then
        if type(last.gear) ~= "table" then return false, L["its gear"] end
        for slot, item in pairs(last.gear) do
            if type(slot) ~= "number" or (item ~= false and type(item) ~= "string") then return false, L["its gear"] end
        end
    end
    if last.homes ~= nil then
        if type(last.homes) ~= "table" then return false, L["its gear"] end
        for k, loc in pairs(last.homes) do
            if type(k) ~= "string" or type(loc) ~= "number" then return false, L["its gear"] end
        end
    end
    if last.profileBinds ~= nil then
        if type(last.profileBinds) ~= "table" then return false, L["its profiles' keys"] end
        for name, binds in pairs(last.profileBinds) do
            if type(name) ~= "string" or not ns.CheckBinds(binds) then return false, L["its profiles' keys"] end
        end
    end
    if last.keySlots ~= nil then
        if type(last.keySlots) ~= "table" then return false, L["its profile keys"] end
        for n, owner in pairs(last.keySlots) do
            if type(n) ~= "number" or (owner ~= false and type(owner) ~= "string") then return false, L["its profile keys"] end
        end
    end
    return true
end

-- Puts back the setup from before the last change (a second Undo redoes it).
function ns.Undo()
    local c = Char()
    if not (c and c.lastChange) then return Print(L["Nothing to undo."]) end
    ns.pendingProfile = nil -- Undo takes the queue's place
    local now = ns.OutOfCombat("apply", function()
        local last = c.lastChange
        if not last then return end
        -- Everything that could stop it is checked before anything changes (gear, profiles).
        local ok, why = CheckRecord(last)
        if ok and OtherSpec(last) then
            return Print(L["Nothing undone: %s was in your other talent spec, which has its own bars. Switch to it to undo that."]
                :format(tostring(last.label)))
        elseif ok then
            ok, why = ns.CanChange(last.state, true)
        else
            why = L["the saved setup is damaged (%s), so it was left alone"]:format(why)
        end
        if not ok then return Print(L["Nothing changed: %s."]:format(why)) end
        -- The gear from before goes back on, items taken off going back where they came from.
        -- What's worn now is recorded first, for a second Undo: if it can't be (an item still
        -- moving, not loaded or unreadable), nothing changes and this Undo stays for later.
        local needGear = last.gear and ns.GearChanges(last.gear) > 0
        local gearBefore, gearChanged, gearHomes
        if needGear then
            gearBefore, why = ns.CaptureGear(ns.GearSlotsTouched(last.gear), true)
            if not gearBefore then return Print(L["Nothing changed: %s."]:format((why:gsub("%.$", "")))) end
        end
        -- A swap still under way (the change's own, or a later one's) stops first: it would
        -- carry on putting on gear that's being undone.
        ns.CancelGear()
        if needGear then
            gearHomes = {}
            local ok, why = ns.EquipGear(last.gear, ns.GearReport, last.homes, gearHomes)
            gearChanged = ok
            if not ok then Print(L["Gear not changed: %s."]:format(why)) end
        end
        -- Profiles' saved keys, if the change moved them (moving the hand), go back too, as
        -- does which profile each Profile N keybind belongs to.
        local profileBinds, keySlots
        if last.profileBinds then
            profileBinds = {}
            for name, binds in pairs(last.profileBinds) do
                local p = c.profiles[name]
                if p then
                    profileBinds[name] = p.binds
                    p.binds = binds
                end
            end
        end
        if last.keySlots then
            keySlots = {}
            local slots = ns.ProfileKeySlots()
            for n, owner in pairs(last.keySlots) do
                keySlots[n] = slots[n] or false
                slots[n] = owner or nil
            end
        end
        -- Only what that change touched (records from before this was kept: everything). The
        -- account's shared keys are never written: the character gets its own first.
        local done = Change(last.state, { scope = "all", only = last.only, onlyKeys = last.only and (last.keys or {}),
            gearBefore = gearBefore, gearChanged = gearChanged, gearHomes = gearHomes, profileBinds = profileBinds,
            keySlots = keySlots, ownKeys = true },
            L["Undid %s"]:format(tostring(last.label)), L["the undo"], function() c.active = nil end)
        if not done then
            -- Nothing changed after all: the profiles keep what they had.
            for name, binds in pairs(profileBinds or {}) do c.profiles[name].binds = binds end
            local slots = ns.ProfileKeySlots()
            for n, owner in pairs(keySlots or {}) do slots[n] = owner or nil end
        end
        if keySlots then ns.NameBindings() end
    end)
    if not now then Notify(L["Undo will happen when combat ends."]) end
end

---------------------------------------------------------------------------
-- Moving the hand one key right or left (Ergonomics.lua's map): every keybind in the
-- left-hand block, in every Shift/Ctrl/Alt layer, and the keys the character's profiles
-- saved, so applying one afterwards keeps the new place. The original setup isn't touched.
-- One change: Undo puts it all back.
---------------------------------------------------------------------------
local LAYERS = { "", "SHIFT-", "CTRL-", "CTRL-SHIFT-", "ALT-", "ALT-SHIFT-", "ALT-CTRL-", "ALT-CTRL-SHIFT-" }

local function ShiftKey(key, to)
    local prefix, base = ns.SplitKey(key)
    local dest = to[base]
    return dest and (prefix .. dest) or key
end

local function ShiftHand(layoutKey, dir)
    local c = Char()
    local to, why = ns.HandShiftMap(layoutKey, dir)
    if not to then return Print(L["Keys not moved: %s."]:format(why)) end
    ns.OwnKeybindsFirst()
    local state = ns.CurrentState()
    local was, touched = {}, {}
    for command, keys in pairs(state.binds) do
        for _, key in ipairs(keys) do was[key] = command end
    end
    local now = {}
    for key, command in pairs(was) do now[key] = command end
    for from, dest in pairs(to) do
        for _, prefix in ipairs(LAYERS) do
            now[prefix .. dest] = was[prefix .. from]
            touched[prefix .. dest], touched[prefix .. from] = true, true
        end
    end
    local binds = {}
    for key, command in pairs(now) do
        binds[command] = binds[command] or {}
        table.insert(binds[command], key)
    end
    -- The profiles' keys, kept for Undo, then moved.
    local profileBinds = {}
    for name, p in pairs(c.profiles) do
        if ns.CheckBinds(p.binds) then -- a damaged one is left as it is
            profileBinds[name] = p.binds
            local moved = {}
            for command, keys in pairs(p.binds) do
                moved[command] = {}
                for i, key in ipairs(keys) do moved[command][i] = ShiftKey(key, to) end
            end
            p.binds = moved
        end
    end
    local map = ns.ReachMap(layoutKey)
    local dirName = dir > 0 and L["right"] or L["left"]
    local ok = Change({ slots = state.slots, binds = binds },
        { scope = "all", only = {}, onlyKeys = touched, profileBinds = profileBinds, ownKeys = true },
        L["Your keys moved one key %s"]:format(dirName), L["moving your keys %s"]:format(dirName))
    if not ok then
        for name, binds in pairs(profileBinds) do c.profiles[name].binds = binds end
        return
    end
    map = ns.ReachMap(layoutKey) -- read again: the movement keys moved
    Notify(L["Your movement keys are now %s."]:format(table.concat({ map.keys.forward, map.keys.left, map.keys.back,
        map.keys.right }, " ")))
end

-- The movement keys, and the edge keys that wrap round, after moving that way: for the question.
local function Describe(layoutKey, dir)
    local map = ns.ReachMap(layoutKey)
    local to = ns.HandShiftMap(layoutKey, dir)
    local k = map.keys
    local moves = table.concat({ to[k.forward], to[k.left], to[k.back], to[k.right] }, " ")
    local wraps, onto = {}, {}
    for from, dest in pairs(to) do
        -- A wrap: the key's binds land on the other side of the row.
        local pos = ns.KeyPosition(layoutKey, from)
        local there = ns.KeyPosition(layoutKey, dest)
        if pos and there and (pos[1] - there[1]) * dir > 0 then
            wraps[#wraps + 1], onto[#onto + 1] = from, dest
        end
    end
    table.sort(wraps)
    table.sort(onto)
    return moves, table.concat(wraps, " "), table.concat(onto, " ")
end

-- Asks first (what moves where), then moves the hand: dir 1 right, -1 left.
function ns.AskShiftHand(dir)
    local layoutKey = ns.LayoutKey(ns.db.settings.layout)
    local to, why = ns.HandShiftMap(layoutKey, dir)
    if not to then return Print(L["Keys not moved: %s."]:format(why)) end
    local moves, wraps, onto = Describe(layoutKey, dir)
    local text = L["Move every keybind on the left of your keyboard one key %s, in every Shift, Ctrl and Alt layer?\n\nYour movement keys go to %s. What's on %s goes round to %s. Your profiles' keys move too.\n\nUndo puts it all back."]
        :format(dir > 0 and L["right"] or L["left"], moves, wraps, onto)
    if ns.SharedKeybinds() then
        text = text .. "\n\n" .. L["Your keybinds are shared by all your characters, so this character gets its own first: the others keep theirs."]
    end
    ns.Dialog("KEYSTANCE_SHIFT_HAND", {
        text = "%s",
        button1 = L["Move"],
        button2 = CANCEL or L["Cancel"],
        OnAccept = function(_, data)
            local now = ns.OutOfCombat("apply", function() ShiftHand(data.layout, data.dir) end)
            if not now then Notify(L["Your keys will move when combat ends."]) end
        end,
    })
    StaticPopup_Show("KEYSTANCE_SHIFT_HAND", text, nil, { layout = layoutKey, dir = dir })
end

-- Puts back the bars and every key as they were before Keystance (undoable): the bars of the
-- talent spec in use. `specCopy`: see ns.OriginalSetup.
function ns.RestoreOriginal(specCopy)
    local c = Char()
    if not (c and c.snapshot) then return Print(L["Your original setup hasn't been saved yet."]) end
    ns.pendingProfile = nil -- Restore takes the queue's place
    local now = ns.OutOfCombat("apply", function()
        -- This spec's own bars are saved by now, if Keystance never changed them.
        if not ns.TakeSnapshot() then
            return Print(L["Nothing changed: %s."]:format(L["your bars and keys haven't loaded yet; try again in a moment"]))
        end
        -- The account's shared keys are never written: the character gets its own first.
        Change(ns.OriginalSetup(specCopy), { scope = "all", ownKeys = true }, L["Your original setup is back"],
            L["restoring your original setup"], function() c.active = nil end)
    end)
    if not now then Notify(L["Your original setup will come back when combat ends."]) end
end

---------------------------------------------------------------------------
-- Account-wide keybinds
---------------------------------------------------------------------------
-- True while this character uses the keybinds shared by the whole account.
function ns.SharedKeybinds()
    return GetCurrentBindingSet() == 1
end

-- Before a key is changed: the "Before Keystance" snapshot if it isn't taken yet, and this
-- character's own keybinds if it shares the account's (so other characters keep theirs).
-- False if the game hasn't loaded the bars and keys yet (then nothing changes). Out of
-- combat only (callers check).
function ns.OwnKeybindsFirst()
    if not ns.TakeSnapshot() then return false end
    if ns.SharedKeybinds() then SaveBindings(2) end
    return true
end

-- Gives this character its own keybinds: the current ones are copied, so nothing changes
-- on screen, and the account's set (what other characters use) is left untouched.
-- SaveBindings(2) does this (measured 2026-09-28: every bind kept, survives relog).
function ns.UseOwnKeybinds()
    if not ns.SharedKeybinds() then return Print(L["This character already has its own keybinds."]) end
    local now = ns.OutOfCombat("ownkeys", function()
        if not ns.OwnKeybindsFirst() then
            return Print(L["Nothing changed: %s."]:format(L["your bars and keys haven't loaded yet; try again in a moment"]))
        end
        Notify(L["This character now has its own keybinds. Your other characters keep theirs."])
        ns.ProfilesChanged()
    end)
    if not now then Notify(L["This character gets its own keybinds when combat ends."]) end
end

---------------------------------------------------------------------------
-- Keybinds (Bindings.xml, under Keystance in the game's Key Bindings): Next profile,
-- Profile 1-6 and Open Keystance. Each Profile N keybind belongs to one profile
-- (c.keySlots[N] = name), so a profile keeps its key when others are added or renamed.
-- A key is set from the profile's row (or the Actions panel), or in Key Bindings.
---------------------------------------------------------------------------
local BINDABLE = 6

local function SlotCommand(n) return "KEYSTANCE_PROFILE" .. n end
ns.ProfileSlotCommand = SlotCommand

-- The character's keybind slots: { [N] = profile name }. Made at first use from the keys
-- already bound, which followed name order before (keeps what the player set up).
local function Slots()
    local c = Char()
    if not c then return {} end
    if not c.keySlots then
        c.keySlots = {}
        local names = ns.ProfileNames()
        for n = 1, BINDABLE do
            if names[n] and GetBindingKey(SlotCommand(n)) then c.keySlots[n] = names[n] end
        end
    end
    return c.keySlots
end
ns.ProfileKeySlots = Slots

-- The keybind slot a profile has, or nil.
function ns.ProfileSlot(name)
    for n, owner in pairs(Slots()) do
        if owner == name then return n end
    end
end

-- The profile's slot, giving it a free one if it has none (nil when all six are taken).
function ns.AssignProfileSlot(name)
    local have = ns.ProfileSlot(name)
    if have then return have end
    local slots = Slots()
    for n = 1, BINDABLE do
        if not slots[n] then
            slots[n] = name
            return n, true
        end
    end
end

-- Applies the profile after the one in use (in name order, wrapping round).
function ns.NextProfile()
    local names = ns.ProfileNames()
    if #names == 0 then return Print(L["No profiles yet. /kst save Name saves your current bars and keys."]) end
    local c, at = Char(), 0
    for i, name in ipairs(names) do
        if name == c.active then at = i end
    end
    ns.ApplyProfile(names[at % #names + 1])
end

-- Names the numbered keybinds after their profiles ("Profile 1: Prot") in Key Bindings.
local function BindingLabel(n, slots)
    return slots[n] and L["Profile %d: %s"]:format(n, slots[n]) or L["Profile %d"]:format(n)
end
local function NameBindings()
    local slots = Char() and Slots() or {}
    BINDING_NAME_KEYSTANCE_PROFILE1, BINDING_NAME_KEYSTANCE_PROFILE2, BINDING_NAME_KEYSTANCE_PROFILE3 =
        BindingLabel(1, slots), BindingLabel(2, slots), BindingLabel(3, slots)
    BINDING_NAME_KEYSTANCE_PROFILE4, BINDING_NAME_KEYSTANCE_PROFILE5, BINDING_NAME_KEYSTANCE_PROFILE6 =
        BindingLabel(4, slots), BindingLabel(5, slots), BindingLabel(6, slots)
end
ns.NameBindings = NameBindings
BINDING_NAME_KEYSTANCE_NEXT = L["Next profile"]
BINDING_NAME_KEYSTANCE_TOGGLE = L["Open Keystance"]
NameBindings()

-- Keeps the slots in step with the profiles (a rename carries its slot; a deleted
-- profile's slot is freed).
function ns.ProfileRenamed(old, new)
    local n = ns.ProfileSlot(old)
    if n then Slots()[n] = new end
    NameBindings()
end
function ns.ProfileDeleted(name)
    local n = ns.ProfileSlot(name)
    if n then Slots()[n] = nil end
    NameBindings()
end

-- The key that switches to a profile, as the game shows it ("F2"), or nil.
function ns.ProfileKey(name)
    local n = ns.ProfileSlot(name)
    local key = n and GetBindingKey(SlotCommand(n))
    return key and GetBindingText(key) or nil
end

-- Makes `key` ("SHIFT-F2") the one key that switches to the profile, undoably. A key doing
-- something else is taken (and said); a slot reused from a deleted profile loses its old
-- keys. Not in combat.
function ns.SetProfileKey(name, key)
    local profile = ns.FindProfile(name)
    if not profile then return false end
    if ns.InCombat() then
        Print(L["Not in combat: try again when combat ends."])
        return false
    end
    local owners = {} -- each slot's owner before, for Undo
    for i = 1, BINDABLE do owners[i] = Slots()[i] or false end
    local n, fresh = ns.AssignProfileSlot(profile)
    if not n then
        Print(L["Up to %d profiles can have keys. Take one off another profile first."]:format(BINDABLE))
        return false
    end
    local command = SlotCommand(n)
    local was = GetBindingAction(key)
    if was == command then
        Notify(L["%s is already on %s."]:format(profile, key))
        return false
    end
    ns.OwnKeybindsFirst()
    local before = ns.CurrentState()
    local state = ns.CurrentState()
    for cmd, keys in pairs(state.binds) do
        for i = #keys, 1, -1 do
            if keys[i] == key then table.remove(keys, i) end
        end
        if #keys == 0 then state.binds[cmd] = nil end
    end
    state.binds[command] = { key }
    local ok, why = ns.ApplyState(state, { scope = "all" })
    if not ok then
        if fresh then Slots()[n] = nil end
        Print(L["Nothing changed: %s."]:format(why))
        return false
    end
    ns.RecordChange(before, L["putting %s on %s"]:format(profile, key), { keySlots = { [n] = owners[n] } })
    NameBindings()
    Notify(L["%s is now on %s."]:format(profile, key))
    if was and was ~= "" then Print(L["(%s was %s.)"]:format(key, ns.CommandName(was))) end
    ns.ProfilesChanged()
    return true
end

-- Takes a profile's key off (undoably) and frees its slot. Not in combat.
function ns.ClearProfileKey(name)
    local profile = ns.FindProfile(name)
    local n = profile and ns.ProfileSlot(profile)
    if not n then return false end
    if ns.InCombat() then
        Print(L["Not in combat: try again when combat ends."])
        return false
    end
    local before = ns.CurrentState()
    local state = ns.CurrentState()
    if state.binds[SlotCommand(n)] then
        ns.OwnKeybindsFirst()
        state.binds[SlotCommand(n)] = nil
        local ok, why = ns.ApplyState(state, { scope = "all" })
        if not ok then
            Print(L["Nothing changed: %s."]:format(why))
            return false
        end
        ns.RecordChange(before, L["taking %s's key off"]:format(profile), { keySlots = { [n] = profile } })
    end
    Slots()[n] = nil
    NameBindings()
    Notify(L["%s has no key now."]:format(profile))
    ns.ProfilesChanged()
    return true
end

ns.On("PLAYER_LOGIN", NameBindings)

-- What the keybinds run (Bindings.xml).
function Keystance_Binding(what)
    if what == "next" then return ns.NextProfile() end
    if what == "window" then return ns.ToggleWindow() end
    local name = Slots()[what]
    if not (name and ns.FindProfile(name)) then
        return Print(L["No profile is on this key yet: set one from the Profiles tab."])
    end
    ns.ApplyProfile(name)
end

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------
ns.AddCommand("save", function(arg)
    local name, why = ns.SaveProfile(arg)
    if not name and ns.FindProfile(arg) then
        return Print(why .. " " .. L["Use the Profiles tab's Update button to replace it."])
    end
    Print(name and L["Saved your bars and keys as %s."]:format(name) or why)
end)

ns.AddCommand("apply", function(arg) ns.ApplyProfile(arg) end)
ns.AddCommand("undo", function() ns.Undo() end)
ns.AddCommand("restore", function() ns.ConfirmRestore() end)
ns.AddCommand("ownkeys", function() ns.UseOwnKeybinds() end)
ns.AddCommand("profiles", function()
    local names = ns.ProfileNames()
    if #names == 0 then return Print(L["No profiles yet. /kst save Name saves your current bars and keys."]) end
    Print(L["Profiles: %s"]:format(table.concat(names, ", ")))
end)

---------------------------------------------------------------------------
-- Dialogs. Each is added to Blizzard's StaticPopupDialogs the first time it's needed, and
-- never by assigning the global itself (that taints it).
---------------------------------------------------------------------------
local Dialog = ns.Dialog

-- The text typed into a dialog's box (the field's name differs between client versions).
local function Typed(dialog)
    local box = dialog.editBox or dialog.EditBox or (dialog.GetEditBox and dialog:GetEditBox())
    return box and box:GetText() or ""
end

-- Asks what to do when a profile would change keybinds shared by every character. `noGear`
-- (a rule's switch) is carried through the answer.
function ns.AskSharedKeybinds(name, noGear)
    Dialog("KEYSTANCE_SHARED_KEYS", {
        text = L["Your keybinds are shared by all your characters, so %s would change them for everyone.\n\nKeystance recommends giving this character its own keybinds first: nothing changes on screen, and your other characters keep theirs."],
        button1 = L["Own keybinds, then apply"],
        button2 = CANCEL or "Cancel",
        button3 = L["Bars only"],
        OnAccept = function(_, data) ns.ApplyProfile(data.name, nil, true, data.noGear) end,
        OnAlt = function(_, data) ns.ApplyProfile(data.name, false, nil, data.noGear) end,
    })
    StaticPopup_Show("KEYSTANCE_SHARED_KEYS", name, nil, { name = name, noGear = noGear })
end

-- Asks before putting the original setup back.
function ns.ConfirmRestore()
    local c = Char()
    if not (c and c.snapshot) then return Print(L["Your original setup hasn't been saved yet."]) end
    ns.TakeSnapshot() -- the bars of the spec in use too, if they aren't saved yet
    local function Saved(setup)
        return type(setup) == "table" and type(setup.at) == "number" and date("%d %b %Y", setup.at) or "?"
    end
    local setup, sure = ns.OriginalSetup()
    local text = L["Put your bars and every keybind back as they were before Keystance (saved %s)?\n\nYou can undo this."]:format(Saved(setup))
    -- Saved before Keystance kept the two specs' bars apart: it can't tell whose these are, so
    -- the bars it has saved for this spec since are offered too.
    local own = not sure and ns.OriginalSetup(true)
    local choice = own and type(own.slots) == "table"
    if not sure then
        text = text .. "\n\n" .. L["That copy is from before Keystance kept your two talent specs' bars apart, so it could be your other spec's bars."]
        if choice then
            text = text .. " " .. L["This spec's copy was saved %s, maybe after Keystance had changed them."]:format(Saved(own))
        end
    elseif ns.SpecCount() == 2 then
        text = text .. "\n\n" .. L["These are the bars of the talent spec you're using now. Your other spec has its own: switch to it and restore there too."]
    end
    Dialog("KEYSTANCE_RESTORE", {
        text = "%s",
        button1 = choice and L["First copy"] or L["Restore"],
        button3 = choice and L["This spec's copy"] or nil,
        button2 = CANCEL or "Cancel",
        OnAccept = function() ns.RestoreOriginal() end,
        OnAlt = function() ns.RestoreOriginal(true) end,
    })
    if ns.SharedKeybinds() then
        text = text .. "\n\n" .. L["Your keybinds are shared by all your characters, so this character gets its own first: the others keep theirs."]
    end
    StaticPopup_Show("KEYSTANCE_RESTORE", text)
end

function ns.ConfirmDelete(name)
    Dialog("KEYSTANCE_DELETE", {
        text = L["Delete the profile %s? Your bars and keys stay as they are."],
        button1 = DELETE or "Delete",
        button2 = CANCEL or "Cancel",
        OnAccept = function(_, data)
            local ok, why = ns.DeleteProfile(data)
            if ok then Notify(L["Deleted %s."]:format(ok)) else Print(why) end
        end,
    })
    StaticPopup_Show("KEYSTANCE_DELETE", name, nil, name)
end

-- Asks for a name, then calls fn(name); `text` says what it's for.
local nameHandler
local function NameAccepted(dialog)
    local fn = nameHandler
    nameHandler = nil
    if fn then fn(Typed(dialog)) end
end
function ns.AskName(text, fn, default)
    Dialog("KEYSTANCE_NAME", {
        text = "%s",
        button1 = OKAY or "OK",
        button2 = CANCEL or "Cancel",
        hasEditBox = true,
        maxLetters = MAX_NAME,
        OnAccept = NameAccepted,
        EditBoxOnEnterPressed = function(box)
            local dialog = box:GetParent()
            NameAccepted(dialog)
            dialog:Hide()
        end,
        EditBoxOnEscapePressed = function(box) box:GetParent():Hide() end,
        OnShow = function(dialog)
            local box = dialog.editBox or dialog.EditBox or (dialog.GetEditBox and dialog:GetEditBox())
            if box then
                box:SetText(dialog.data or "")
                box:SetFocus()
                box:HighlightText()
            end
        end,
    })
    nameHandler = fn
    StaticPopup_Show("KEYSTANCE_NAME", text, nil, default or "")
end

-- New profile from the current setup: asks for a name; asks before replacing one.
function ns.NewProfile()
    ns.AskName(L["Name the profile (for example Ret, Prot or Holy):"], function(name)
        local saved, why = ns.SaveProfile(name)
        if saved then Notify(L["Saved your bars and keys as %s."]:format(saved)) else Print(why) end
    end)
end

function ns.AskRename(name)
    ns.AskName(L["New name for %s:"]:format(name), function(new)
        local ok, why = ns.RenameProfile(name, new)
        if ok then Notify(L["Renamed %s to %s."]:format(name, ok)) else Print(why) end
    end, name)
end

function ns.AskDuplicate(name)
    ns.AskName(L["Name for the copy of %s:"]:format(name), function(new)
        local ok, why = ns.DuplicateProfile(name, new)
        if ok then Notify(L["Copied %s as %s."]:format(name, ok)) else Print(why) end
    end, name .. " 2")
end

-- What Update saves: the gear too when the profile has Keystance's own gear and that's the
-- gear source in use.
function ns.UpdateSaves(name)
    local key = ns.FindProfile(name)
    local p = key and Char().profiles[key]
    return (p and ns.ProfileGear(p) == "items") and L["bars, keys and gear"] or L["bars and keys"]
end

-- Replaces a profile with the current setup, after asking.
function ns.ConfirmUpdate(name)
    local what = ns.UpdateSaves(name)
    Dialog("KEYSTANCE_UPDATE", {
        text = L["Replace %s with your %s as they are now?"],
        button1 = L["Replace"],
        button2 = CANCEL or "Cancel",
        OnAccept = function(_, data)
            local ok, why = ns.SaveProfile(data, true)
            if ok then Notify(L["Updated %s from your current setup."]:format(ok)) else Print(why) end
        end,
    })
    StaticPopup_Show("KEYSTANCE_UPDATE", name, what, name)
end
