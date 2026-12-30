-- Keystance's "Before Keystance" snapshot: at a character's first login with Keystance,
-- before Keystance has changed anything, a copy of every action slot, every keybinding and
-- which binding set is in use. Taken once, never overwritten, so a player can always get
-- their original setup back (PLAN.md section 7). Reading only: nothing here changes a
-- bar or a key.
local ADDON, ns = ...
if ns.disabled then return end -- another copy of Keystance is running (Core.lua)

local select, time, type, GetTime = select, time, type, GetTime

-- Every bound command and its keys: { [command] = { "1", "SHIFT-1" } }.
function ns.ReadBindings()
    local binds, count = {}, 0
    for i = 1, GetNumBindings() do
        local command, _, key1 = GetBinding(i)
        if command and key1 then
            binds[command] = { select(3, GetBinding(i)) }
            count = count + 1
        end
    end
    return binds, count
end

-- Bars and keybindings arrive from the game shortly after login, so empty bars mean "not
-- loaded yet" until the tries after entering the world are over; after that they're the
-- player's (a character can have empty bars). Keys always exist once loaded (the game's
-- defaults), so a snapshot is never taken without them: restoring one would unbind every key.
local settled = false

-- Forever keeps separate bars for each talent spec (Rules.lua). c.snapshot.group is the spec
-- whose bars the snapshot holds (nil: saved before Keystance kept them apart); the other
-- spec's own bars are saved the same way, before Keystance's first change to them, in
-- c.specSnapshots = { [group] = { at, slots, nSlots } }. Its keys are the snapshot's.
local SPEC_LOAD = 2 -- seconds a spec's bars get to load after switching to it
local switchedAt
local function SpecSwitched() switchedAt = GetTime() end
ns.On("ACTIVE_TALENT_GROUP_CHANGED", SpecSwitched)
ns.On("ACTIVE_COMBAT_CONFIG_CHANGED", SpecSwitched)
ns.On("PLAYER_TALENT_UPDATE", SpecSwitched)

local function SpecSnapshot(c, group)
    local all = c.specSnapshots
    if type(all) == "table" then return all[group] end
    return all -- damaged: kept, and refused if it's restored
end

local function ReadSlots()
    local slots, n = {}, 0
    for slot = 1, ns.MAX_SLOT do
        local action = ns.DescribeSlot(slot)
        if action then
            slots[slot] = action
            n = n + 1
        end
    end
    return slots, n
end

-- Takes the snapshot if this character has none, or the bars of the spec in use if they
-- aren't saved yet. Returns true once both are there; false means the game hasn't loaded
-- the bars and keys yet, and nothing may change them until it has.
function ns.TakeSnapshot()
    local c = ns.char
    if not c then return false end
    local group, first = ns.ActiveSpecGroup(), c.snapshot
    if first ~= nil then
        if type(first) ~= "table" or not group then return true end
        -- From before the spec was kept: with only one unlocked, it's that one.
        if first.group == nil and group == 1 and ns.SpecCount() == 1 then first.group = 1 end
        if first.group == group or SpecSnapshot(c, group) then return true end
        if switchedAt and GetTime() - switchedAt < SPEC_LOAD then return false end
    end
    local slots, nSlots = ReadSlots()
    local binds, nBinds = ns.ReadBindings()
    if nBinds == 0 or (nSlots == 0 and not settled) then return false end
    if first ~= nil then
        c.specSnapshots = c.specSnapshots or {}
        c.specSnapshots[group] = { at = time(), slots = slots, nSlots = nSlots }
    else
        c.snapshot = {
            at = time(), set = GetCurrentBindingSet(), group = group,
            slots = slots, binds = binds, nSlots = nSlots, nBinds = nBinds,
        }
    end
    -- An open window follows (the guide's first step, Restore), after whatever is running.
    if ns.ProfilesChanged then C_Timer.After(0, ns.ProfilesChanged) end
    return true
end

-- The setup from before Keystance for the spec in use, as a state to restore (nil: not saved
-- yet), and true if its bars are surely this spec's. A snapshot that doesn't say which spec
-- it's of could be either's: with `specCopy` the bars saved for this spec later are given.
function ns.OriginalSetup(specCopy)
    local c = ns.char
    local first = c and c.snapshot
    local group = ns.ActiveSpecGroup()
    if type(first) ~= "table" or not group or first.group == group then return first, true end
    if first.group == nil and not specCopy then return first, false end
    local own = SpecSnapshot(c, group)
    local known = type(own) == "table"
    return { slots = known and own.slots or own, binds = first.binds, at = known and own.at or first.at,
        nSlots = known and own.nSlots or nil, nBinds = first.nBinds }, true
end

-- A few tries after entering the world, a few seconds apart, until this session has seen
-- the setup saved (or the spec in use's bars, logging in on the other one).
local TRIES, WAIT = 10, 3
local trying, done = false, false
local function Try(n)
    if n >= TRIES then settled = true end
    done = ns.TakeSnapshot()
    if done or n >= TRIES then
        trying, settled = false, true
        return
    end
    C_Timer.After(WAIT, function() Try(n + 1) end)
end

ns.On("PLAYER_ENTERING_WORLD", function()
    if trying or done then return end
    trying = true
    C_Timer.After(WAIT, function() Try(1) end)
end)
