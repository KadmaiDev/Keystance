-- Tests: a profile linked to each talent spec (dual spec), applied when the player switches
-- spec, and its two buttons on the Rules tab.
---------------------------------------------------------------------------
-- Her second spec is unlocked and has been used before, so its own bars are saved already
-- (the first visit is tested below).
local function secondSpec(c)
    wow.specGroups = 2
    c.specSnapshots = { [2] = { at = 1, slots = {}, nSlots = 0 } }
end

-- Vespera with Ret and Prot (as rulesLogin), Ret in use, and her second spec unlocked.
function specLogin()
    local c, ns = rulesLogin()
    secondSpec(c)
    return c, ns
end

-- Lets time pass and every timer run, those started by timers too.
local function settle()
    for _ = 1, 6 do
        wow.clock = (wow.clock or 0) + 2
        wow.runTimers()
    end
end

local function gearItem(id) return "item:" .. id .. ":0:0:0:0:0:0:0:20" end

test("switching spec applies the profile linked to it, once the switch has settled", function()
    local c, ns = specLogin()
    eq(ns.SetSpecProfile(2, "prot"), "Prot", "found whatever the case")
    eq(ns.SetSpecProfile(1, "Ret"), "Ret")
    wow.switchSpec(2)
    eq(slotId(1), 1866, "not during the switch")
    wow.runTimers()
    eq(slotId(1), 647)
    eq(c.active, "Prot")
    assert(printed():find("Secondary spec: switching to Prot.", 1, true), printed())
    wow.switchSpec(1)
    wow.runTimers()
    eq(c.active, "Ret")
    eq(slotId(1), 1866)
    assert(printed():find("Primary spec: switching to Ret.", 1, true), printed())
end)

test("a spec with no profile linked changes nothing", function()
    local c, ns = specLogin()
    ns.SetSpecProfile(1, "Ret")
    wow.calls = {}
    wow.switchSpec(2)
    wow.runTimers()
    eq(c.active, "Ret")
    eq(#wow.calls, 0)
    assert(not printed():find("switching to", 1, true), "nothing announced")
end)

test("a spec switch is undone with Undo like any other switch", function()
    local c, ns = specLogin()
    ns.SetSpecProfile(2, "Prot")
    wow.switchSpec(2)
    wow.runTimers()
    eq(slotId(1), 647)
    eq(ns.UndoLabel(), "applying Prot")
    ns.Undo()
    eq(slotId(1), 1866)
end)

test("a spec's profile puts its gear on too, unlike a gear rule", function()
    local c, ns = gearLogin()
    secondSpec(c)
    wow.slots[1] = { kind = "spell", id = 647 }
    ns.SaveProfile("Ret")
    ns.SetProfileGear("Ret", { [16] = gearItem(1680) })
    wow.slots[1] = { kind = "spell", id = 1866 }
    ns.SetSpecProfile(2, "Ret")
    wow.switchSpec(2)
    settleGear()
    eq(c.active, "Ret")
    eq(wow.inventory[16], 1680, "the profile's two-hander")
    eq(slotId(1), 647)
end)

test("a gear rule's question, once accepted, still leaves the profile's gear alone", function()
    local c, ns = gearLogin()
    wow.slots[1] = { kind = "spell", id = 647 }
    ns.SaveProfile("Ret")
    ns.SetProfileGear("Ret", { [1] = gearItem(1100) })
    wow.slots[1] = { kind = "spell", id = 1866 }
    KeystanceDB.settings.askSwitch = true
    ns.AddRule({ when = "twohand", profile = "Ret" })
    equip(16, 1680)
    wow.runTimers()
    eq(wow.popup.which, "KEYSTANCE_SWITCH")
    StaticPopupDialogs.KEYSTANCE_SWITCH.OnAccept(nil, wow.popup.data)
    settleGear()
    eq(c.active, "Ret")
    eq(slotId(1), 647)
    eq(wow.idOf(wow.inventory[1]), 1101, "the helm the player is wearing stays on")
end)

test("the spec is told from the game, whichever event says so, and only a change counts", function()
    local c, ns = specLogin()
    ns.SetSpecProfile(1, "Ret")
    ns.SetSpecProfile(2, "Prot")
    -- A talent point spent, or the event at login with the same group twice: no switch.
    c.active = nil
    wow.fire("PLAYER_TALENT_UPDATE")
    wow.fire("ACTIVE_TALENT_GROUP_CHANGED", 1, 1)
    wow.runTimers()
    eq(c.active, nil, "the spec didn't change")
    -- The spec changes and only the talents event comes: the group read is what counts.
    wow.specGroup = 2
    wow.fire("ACTIVE_COMBAT_CONFIG_CHANGED", 102)
    wow.runTimers()
    eq(c.active, "Prot")
    -- Several events for one switch make one check.
    wow.specGroup = 1
    wow.fire("ACTIVE_TALENT_GROUP_CHANGED", 1, 2)
    wow.fire("ACTIVE_COMBAT_CONFIG_CHANGED", 101)
    wow.fire("PLAYER_TALENT_UPDATE")
    eq(#wow.timers, 1)
    wow.runTimers()
    eq(c.active, "Ret")
end)

test("a first reading that was wrong doesn't hide a switch the game announces", function()
    local ns = wow.load(FILES)
    paladinSetup()
    wow.specGroups, wow.specGroup = 2, 2
    -- At login the game answers 1 for a moment, though the secondary spec is in use.
    local real = C_SpecializationInfo.GetActiveSpecGroup
    C_SpecializationInfo.GetActiveSpecGroup = function() return 1 end
    wow.login(nil)
    wow.fire("PLAYER_ENTERING_WORLD", true, false)
    wow.runTimers()
    C_SpecializationInfo.GetActiveSpecGroup = real
    wow.bindingSet = 2
    local c = KeystanceDB.chars["Vespera Ashward"]
    ns.SaveProfile("Ret")
    wow.slots[1] = { kind = "spell", id = 647 }
    ns.SetSpecProfile(1, "Ret")
    wow.switchSpec(1) -- from 2 to 1, which is what Keystance thought it was already
    wow.runTimers()
    eq(c.active, "Ret")
    eq(slotId(1), 1866)
end)

test("a spec the game won't reveal (secret, an error, no dual spec on this client) does nothing", function()
    local c, ns = specLogin()
    ns.SetSpecProfile(2, "Prot")
    C_SpecializationInfo.GetActiveSpecGroup = function() return wow.SECRET end
    wow.fire("ACTIVE_TALENT_GROUP_CHANGED", wow.SECRET, wow.SECRET)
    wow.runTimers()
    eq(c.active, "Ret")
    eq(ns.ActiveSpecGroup(), nil)
    C_SpecializationInfo.GetActiveSpecGroup = function() error("not now") end
    wow.fire("PLAYER_TALENT_UPDATE")
    wow.runTimers()
    eq(c.active, "Ret")
    C_SpecializationInfo = nil
    eq(ns.HasSpecs(), false)
    wow.fire("PLAYER_TALENT_UPDATE")
    wow.runTimers()
    eq(c.active, "Ret")
end)

test("switched off, spec links do nothing; with Ask before switching they ask", function()
    local c, ns = specLogin()
    ns.SetSpecProfile(1, "Ret")
    ns.SetSpecProfile(2, "Prot")
    slash("auto off")
    wow.switchSpec(2)
    wow.runTimers()
    eq(c.active, "Ret")
    slash("auto on")
    KeystanceDB.settings.askSwitch = true
    wow.switchSpec(1)
    wow.runTimers()
    eq(wow.popup, nil, "Ret is already in use")
    wow.switchSpec(2)
    wow.runTimers()
    eq(wow.popup.which, "KEYSTANCE_SWITCH")
    eq(wow.popup.text, "Secondary spec")
    eq(c.active, "Ret", "not until answered")
    StaticPopupDialogs.KEYSTANCE_SWITCH.OnAccept(nil, wow.popup.data)
    eq(c.active, "Prot")
end)

test("a profile picked by hand stays until the next spec switch; a queued switch isn't replaced", function()
    local c, ns = specLogin()
    ns.SaveProfile("Holy")
    ns.SetSpecProfile(2, "Prot")
    wow.switchSpec(2)
    wow.runTimers()
    eq(c.active, "Prot")
    ns.ApplyProfile("Holy")
    wow.fire("PLAYER_TALENT_UPDATE") -- a talent point spent in the same spec
    wow.runTimers()
    eq(c.active, "Holy")
    -- A switch the player queued in combat comes first.
    wow.switchSpec(1)
    wow.runTimers()
    wow.enterCombat()
    ns.ApplyProfile("Ret")
    wow.switchSpec(2)
    wow.runTimers()
    eq(ns.pendingProfile, "Ret")
    wow.leaveCombat()
    eq(c.active, "Ret")
    eq(#wow.blocked, 0)
end)

test("a spec's link follows a rename, goes with a deleted profile, and refuses a profile that isn't there", function()
    local c, ns = specLogin()
    ns.SetSpecProfile(2, "Prot")
    ns.RenameProfile("Prot", "Tank")
    eq(ns.SpecProfile(2), "Tank")
    ns.DeleteProfile("Tank")
    eq(ns.SpecProfile(2), nil)
    eq(c.specs[2], nil)
    local ok, why = ns.SetSpecProfile(2, "Nope")
    eq(ok, nil)
    eq(why, "No profile called Nope.")
    eq(ns.SetSpecProfile(3, "Ret"), nil, "only the two specs")
    ns.SetSpecProfile(1, "Ret")
    eq(ns.SetSpecProfile(1, nil), true, "cleared")
    eq(c.specs[1], nil)
end)

test("damaged spec links in the saved file are dropped at load, good ones kept", function()
    local ns = start({ v = 1, settings = {}, chars = {
        ["Vespera Ashward"] = { profiles = {}, rules = {}, specs = { [1] = "Ret", [2] = 7, [3] = "Prot", x = "Ret" } },
        ["Sabine Blackthorn"] = { profiles = {}, rules = {}, specs = "Ret" },
    } })
    local c = KeystanceDB.chars["Vespera Ashward"]
    eq(c.specs[1], "Ret")
    eq(c.specs[2], nil)
    eq(c.specs[3], nil)
    eq(c.specs.x, nil)
    eq(KeystanceDB.chars["Sabine Blackthorn"].specs, nil)
    eq(ns.SpecProfile(1), nil, "Ret doesn't exist: no link to follow, but it's kept for when it does")
end)

test("/kst spec shows and sets the links", function()
    local c, ns = specLogin()
    slash("spec 2 prot")
    eq(c.specs[2], "Prot")
    assert(printed():find("Secondary spec: Prot", 1, true), printed())
    slash("spec 1 Nope")
    assert(printed():find("No profile called Nope.", 1, true), printed())
    wow.printed = {}
    slash("spec")
    assert(printed():find("Primary spec: no profile", 1, true), printed())
    assert(printed():find("Secondary spec: Prot", 1, true), printed())
    slash("spec 2 none")
    eq(c.specs[2], nil)
    wow.printed = {}
    slash("spec 3 Ret")
    assert(printed():find("/kst spec 1 Name", 1, true), printed())
end)

---------------------------------------------------------------------------
-- Spells the character hasn't learned when a profile goes on (Profiles.lua): each goes in
-- its slot once it's learned.
local MENDING = 401859

-- specLogin, with Prayer of Mending in slot 4 of Prot, the secondary spec's profile, and
-- the character not knowing it. Slot 4 is empty.
local function mendingLogin()
    local c, ns = specLogin()
    c.profiles.Prot.slots[4] = { t = "spell", id = MENDING, name = "Prayer of Mending", rank = "Rank 1" }
    ns.SetSpecProfile(2, "Prot")
    return c, ns
end

local function learn(id, name)
    table.insert(wow.spellbook[2].spells, { id, name, "Rank 1" })
    wow.fire("SPELLS_CHANGED")
end

test("a spell the new spec learns a moment after the switch goes in its slot, and one Undo takes back both", function()
    local c, ns = mendingLogin()
    wow.switchSpec(2)
    settle()
    eq(c.active, "Prot")
    eq(slotId(1), 647)
    eq(slotId(4), nil, "not learned yet")
    assert(printed():find("go in their slots as soon as you learn them", 1, true), printed())
    learn(MENDING, "Prayer of Mending")
    settle()
    eq(slotId(4), MENDING)
    assert(printed():find("Learned and put in place: Prayer of Mending", 1, true), printed())
    eq(ns.UndoLabel(), "applying Prot")
    ns.Undo()
    eq(slotId(4), nil)
    eq(slotId(1), 1866)
end)

test("a spell learned with no event to say so is still found shortly after the switch", function()
    local c, ns = mendingLogin()
    wow.switchSpec(2)
    wow.runTimers() -- the profile goes on
    eq(slotId(4), nil)
    table.insert(wow.spellbook[2].spells, { MENDING, "Prayer of Mending", "Rank 1" })
    settle()
    eq(slotId(4), MENDING)
end)

test("a learned spell never goes over what the player has put in the slot since", function()
    local c, ns = mendingLogin()
    wow.switchSpec(2)
    settle()
    wow.slots[4] = { kind = "spell", id = 19834 }
    learn(MENDING, "Prayer of Mending")
    settle()
    eq(slotId(4), 19834)
end)

test("what a slot held when the profile went on gives way to its spell", function()
    local c, ns = mendingLogin()
    wow.slots[4] = { kind = "spell", id = 19834 }
    wow.switchSpec(2)
    settle()
    eq(slotId(4), 19834, "left as it was")
    learn(MENDING, "Prayer of Mending")
    settle()
    eq(slotId(4), MENDING)
    ns.Undo()
    eq(slotId(4), 19834)
end)

test("placing a learned spell on its own can be undone on its own", function()
    local c, ns = mendingLogin()
    ns.ApplyProfile("Prot")
    settle()
    ns.ApplyProfile("Prot") -- nothing left to change but the spell still missing
    c.lastChange = nil
    learn(MENDING, "Prayer of Mending")
    settle()
    eq(slotId(4), MENDING)
    eq(ns.UndoLabel(), "placing Prayer of Mending")
    ns.Undo()
    eq(slotId(4), nil)
    eq(slotId(1), 647, "the profile stays")
end)

test("after another profile or an Undo, a learned spell is left to the player", function()
    local c, ns = mendingLogin()
    ns.ApplyProfile("Prot")
    ns.ApplyProfile("Ret")
    learn(MENDING, "Prayer of Mending")
    settle()
    eq(slotId(4), nil, "Ret has nothing there")
    table.remove(wow.spellbook[2].spells)
    ns.ApplyProfile("Prot")
    ns.Undo()
    learn(MENDING, "Prayer of Mending")
    settle()
    eq(slotId(4), nil, "undone")
end)

test("a learned spell isn't put on the other spec's bars", function()
    local c, ns = mendingLogin()
    wow.specBars = { [2] = {} }
    wow.switchSpec(2)
    settle()
    eq(c.active, "Prot")
    wow.switchSpec(1) -- no profile linked: Prot is still the one in use, on the other bars
    learn(MENDING, "Prayer of Mending")
    settle()
    eq(slotId(1), 1866, "the first spec's own bars")
    eq(slotId(4), nil)
end)

test("a spell group (Blessings) that arrives late goes in its slot too", function()
    local c, ns = specLogin()
    c.profiles.Prot.slots[5] = { t = "flyout", id = 777, name = "Prayers" }
    ns.SetSpecProfile(2, "Prot")
    wow.switchSpec(2)
    settle()
    eq(slotId(5), nil)
    table.insert(wow.spellbook[2].spells, { 777, "Prayers", flyout = true })
    wow.fire("SPELLS_CHANGED")
    settle()
    eq(ns.DescribeSlot(5).t, "flyout"); eq(ns.DescribeSlot(5).id, 777)
end)

test("a spell learned in combat, or while holding something, waits; nothing is blocked or dropped", function()
    local c, ns = mendingLogin()
    wow.switchSpec(2)
    settle()
    wow.enterCombat()
    learn(MENDING, "Prayer of Mending")
    settle()
    eq(slotId(4), nil)
    eq(#wow.blocked, 0)
    wow.cursor = { "spell", 1, "spell", 19834 }
    wow.leaveCombat()
    settle()
    eq(slotId(4), nil)
    assert(wow.cursor, "still held")
    wow.cursor = nil
    settle()
    eq(slotId(4), MENDING)
end)

test("with nothing waiting, spellbook changes cost nothing", function()
    local c, ns = specLogin()
    ns.ApplyProfile("Prot")
    settle()
    wow.fire("SPELLS_CHANGED")
    eq(#wow.timers, 0)
end)

test("one profile for both specs goes on at each switch: the game swaps the bars under it", function()
    local c, ns = specLogin()
    wow.specBars = { [2] = { [1] = { kind = "spell", id = 19834 } } }
    ns.SetSpecProfile(1, "Ret")
    ns.SetSpecProfile(2, "Ret")
    wow.switchSpec(2)
    eq(slotId(1), 19834, "the second spec's own bars")
    settle()
    eq(slotId(1), 1866, "Ret's")
end)

test("coming back to a spec whose profile is already on its bars leaves changes made since", function()
    local c, ns = specLogin()
    wow.specBars = { [2] = {} }
    ns.SetSpecProfile(1, "Ret")
    wow.slots[6] = { kind = "spell", id = 19834 } -- added by hand, not saved
    wow.switchSpec(2)
    settle()
    wow.switchSpec(1)
    settle()
    eq(slotId(6), 19834)
end)

---------------------------------------------------------------------------
-- The game keeps separate bars for each spec: each has its own backup (Snapshot.lua), and a
-- change is undone only in the spec it was made in.

-- rulesLogin with both specs' profiles linked, and a second spec never used with Keystance:
-- its own bars have Blessing of Might in slots 1 and 2.
local function twoSpecs()
    local c, ns = rulesLogin()
    wow.specGroups = 2
    wow.specBars = { [2] = { [1] = { kind = "spell", id = 19834 }, [2] = { kind = "spell", id = 19834 } } }
    ns.SetSpecProfile(1, "Ret")
    ns.SetSpecProfile(2, "Prot")
    return c, ns
end

test("the first time in a spec, its own bars are saved, once loaded, before its profile goes on", function()
    local c, ns = twoSpecs()
    eq(c.snapshot.group, 1)
    local first = c.snapshot.slots
    wow.switchSpec(2)
    wow.runTimers()
    eq(slotId(1), 19834, "nothing changes while the bars may still be loading")
    eq(c.specSnapshots, nil)
    eq(ns.ApplyState({ slots = {}, binds = {} }, { keys = false }), false, "nor by hand")
    settle()
    eq(c.active, "Prot")
    eq(slotId(1), 647)
    eq(c.specSnapshots[2].slots[1].id, 19834)
    eq(c.specSnapshots[2].nSlots, 2)
    eq(c.snapshot.slots, first, "the first spec's copy is untouched")
    -- Never replaced afterwards.
    local own = c.specSnapshots[2]
    wow.switchSpec(1)
    settle()
    wow.switchSpec(2)
    settle()
    eq(c.specSnapshots[2], own)
    eq(c.specSnapshots[1], nil)
end)

test("Undo is kept to the spec its change was made in", function()
    local c, ns = twoSpecs()
    wow.switchSpec(2)
    settle()
    eq(ns.UndoLabel(), "applying Prot")
    slash("")
    eq(KeystanceFrame.status.undo:IsShown(), true)
    wow.switchSpec(1) -- the game puts the first spec's bars back: nothing to change
    settle()
    eq(slotId(1), 1866)
    eq(ns.UndoLabel(), nil)
    eq(KeystanceFrame.status.undo:IsShown(), false)
    ns.Undo()
    eq(slotId(1), 1866, "not the other spec's bars")
    eq(slotId(2), 647)
    assert(printed():find("applying Prot was in your other talent spec", 1, true), printed())
    wow.switchSpec(2)
    settle()
    ns.Undo()
    eq(slotId(1), 19834, "back in that spec it works")
    eq(slotId(2), 19834)
end)

test("the Undo button goes when the spec changes, even with no profile to put on", function()
    local c, ns = twoSpecs()
    c.specs = {}
    ns.ApplyProfile("Prot")
    slash("")
    settle() -- nothing else left that would redraw it
    eq(KeystanceFrame.status.undo:IsShown(), true)
    wow.switchSpec(2)
    settle()
    eq(KeystanceFrame.status.undo:IsShown(), false)
end)

test("a change to keys alone can be undone in either spec", function()
    local c, ns = twoSpecs()
    ns.SetProfileKey("Ret", "F5")
    assert(GetBindingAction("F5") ~= "", "bound")
    c.specs = {}
    wow.switchSpec(2)
    settle()
    assert(ns.UndoLabel(), "offered")
    ns.Undo()
    eq(GetBindingAction("F5"), "")
    eq(slotId(1), 19834, "bars untouched")
end)

test("an undo record from before the spec was kept still works; a damaged spec is refused", function()
    local c, ns = twoSpecs()
    ns.ApplyProfile("Prot")
    c.lastChange.group = "two"
    ns.Undo()
    eq(slotId(1), 647)
    assert(printed():find("damaged", 1, true), printed())
    c.lastChange.group = nil
    ns.Undo()
    eq(slotId(1), 1866)
end)

test("Restore original setup puts back each spec's own bars", function()
    local c, ns = twoSpecs()
    wow.slots[1] = { kind = "spell", id = 647 } -- changed since the first copy
    wow.switchSpec(2)
    settle()
    eq(slotId(1), 647)
    ns.ConfirmRestore()
    assert(wow.popup.text:find("Your other spec has its own", 1, true), wow.popup.text)
    eq(StaticPopupDialogs.KEYSTANCE_RESTORE.button3, nil)
    StaticPopupDialogs.KEYSTANCE_RESTORE.OnAccept()
    eq(slotId(1), 19834); eq(slotId(2), 19834); eq(slotId(3), nil)
    c.specs = {}
    wow.switchSpec(1)
    settle()
    ns.RestoreOriginal()
    eq(slotId(1), 1866); eq(slotId(2), 647); eq(slotId(3), 121)
end)

test("Restore in a spec Keystance never changed leaves its bars as they are", function()
    local c, ns = twoSpecs()
    c.specs = {}
    wow.switchSpec(2)
    settle()
    eq(c.specSnapshots, nil)
    wow.bindings["1"], wow.bindings.F9 = nil, "ACTIONBUTTON1"
    ns.RestoreOriginal()
    eq(slotId(1), 19834); eq(slotId(2), 19834)
    eq(GetBindingAction("1"), "ACTIONBUTTON1", "its keys go back all the same")
    eq(GetBindingAction("F9"), "")
end)

test("a second spec with empty bars is saved as empty", function()
    local c, ns = twoSpecs()
    wow.specBars = { [2] = {} }
    wow.switchSpec(2)
    settle()
    eq(slotId(1), 647)
    eq(c.specSnapshots[2].nSlots, 0)
    ns.RestoreOriginal()
    eq(next(wow.slots), nil)
end)

test("logging in on the other spec saves its bars too", function()
    local c = twoSpecs()
    local saved, own = KeystanceDB, wow.specBars[2]
    wow.load(FILES)
    paladinSetup()
    wow.specGroups, wow.specGroup, wow.slots = 2, 2, own
    wow.login(saved)
    wow.fire("PLAYER_ENTERING_WORLD", true, false)
    settle()
    c = KeystanceDB.chars["Vespera Ashward"]
    eq(c.snapshot.slots[1].id, 1866)
    eq(c.specSnapshots[2].slots[1].id, 19834)
end)

-- Logs in again with the save as an older version left it: a snapshot that doesn't say
-- which spec's bars it holds.
local function olderSave(specs)
    twoSpecs()
    local saved = KeystanceDB
    saved.chars["Vespera Ashward"].snapshot.group = nil
    local ns = wow.load(FILES)
    paladinSetup()
    wow.bindingSet, wow.specGroups = 2, specs
    wow.login(saved)
    wow.fire("PLAYER_ENTERING_WORLD", true, false)
    settle()
    return KeystanceDB.chars["Vespera Ashward"], ns
end

test("an older snapshot is the first spec's if that's the only one unlocked", function()
    local c, ns = olderSave(1)
    eq(c.snapshot.group, 1)
    eq(c.specSnapshots, nil)
end)

test("an older snapshot with both specs unlocked could be either's: Restore says so and offers both copies", function()
    local c, ns = olderSave(2)
    eq(c.snapshot.group, nil, "not guessed")
    eq(c.specSnapshots[1].slots[1].id, 1866)
    c.snapshot.slots[1] = { t = "spell", id = 647, name = "Holy Light" } -- tells the two copies apart
    wow.slots[1] = { kind = "spell", id = 19834 }
    ns.ConfirmRestore()
    assert(wow.popup.text:find("could be your other spec's bars", 1, true), wow.popup.text)
    local dialog = StaticPopupDialogs.KEYSTANCE_RESTORE
    eq(dialog.button1, "First copy"); eq(dialog.button3, "This spec's copy")
    dialog.OnAlt()
    eq(slotId(1), 1866)
    dialog.OnAccept()
    eq(slotId(1), 647)
    -- In the other spec, that spec's bars are saved by the time it asks.
    wow.specBars = { [2] = { [1] = { kind = "spell", id = 19834 } } }
    c.specs = {}
    wow.switchSpec(2)
    settle()
    eq(c.specSnapshots[2], nil)
    ns.ConfirmRestore()
    eq(StaticPopupDialogs.KEYSTANCE_RESTORE.button3, "This spec's copy")
    eq(c.specSnapshots[2].slots[1].id, 19834)
end)

test("a snapshot whose spec is damaged counts as an older one, bars and keys kept", function()
    twoSpecs()
    local saved = KeystanceDB
    local snap = saved.chars["Vespera Ashward"].snapshot
    snap.group = "two"
    wow.load(FILES)
    paladinSetup()
    wow.login(saved)
    eq(snap.group, nil)
    eq(KeystanceDB.chars["Vespera Ashward"].snapshot, snap)
    eq(snap.slots[1].id, 1866)
end)

test("a damaged backup of a spec's bars is refused, and kept", function()
    local c, ns = twoSpecs()
    c.specSnapshots = "oops"
    wow.switchSpec(2)
    settle()
    local before = slotId(1)
    ns.RestoreOriginal()
    eq(slotId(1), before)
    assert(printed():find("damaged", 1, true), printed())
    eq(c.specSnapshots, "oops")
end)

test("Settings says each spec has its own bars, with two of them", function()
    twoSpecs()
    slash("")
    click(tabNamed("Settings"))
    local text = pageFor("settings").snapshot.text
    assert(text:find("(6 slots, 5 keys)", 1, true), text)
    assert(text:find("restore in both", 1, true), text)
end)

---------------------------------------------------------------------------
-- The Rules tab
test("the Rules tab has a button per spec that steps through the profiles and back to none", function()
    local c, ns = specLogin()
    local page = rulesPage()
    eq(page.spec[1]:IsShown(), true)
    eq(page.spec[1].text, "Primary: no profile")
    eq(page.spec[2].text, "Secondary: no profile")
    click(page.spec[2])
    eq(c.specs[2], "Prot")
    eq(page.spec[2].text, "Secondary: Prot")
    click(page.spec[2])
    eq(c.specs[2], "Ret")
    click(page.spec[2])
    eq(c.specs[2], nil, "after the last profile, none again")
    eq(page.spec[2].text, "Secondary: no profile")
    -- Right-click clears at once.
    click(page.spec[1])
    eq(c.specs[1], "Prot")
    click(page.spec[1], "RightButton")
    eq(c.specs[1], nil)
    -- Its tooltip says which spec is in use.
    page.spec[1].scripts.OnEnter(page.spec[1])
    local tip = {}
    for _, line in ipairs(GameTooltip.lines) do tip[#tip + 1] = line[1] end
    assert(table.concat(tip, "\n"):find("This is the spec you're using now.", 1, true), table.concat(tip, "\n"))
end)

test("before the second spec is unlocked its button says so, and can still be set up", function()
    local c, ns = rulesLogin()
    local page = rulesPage()
    page.spec[2].scripts.OnEnter(page.spec[2])
    local tip = {}
    for _, line in ipairs(GameTooltip.lines) do tip[#tip + 1] = line[1] end
    assert(table.concat(tip, "\n"):find("You haven't unlocked your second spec yet", 1, true), table.concat(tip, "\n"))
    click(page.spec[2])
    eq(c.specs[2], "Prot")
end)

test("on a client without dual spec the Rules tab has no spec buttons and its rules sit where they did", function()
    local c, ns = rulesLogin()
    C_SpecializationInfo = nil
    local page = rulesPage()
    eq(page.spec, nil)
    eq(page.specLabel, nil)
end)

test("the spec buttons follow a profile made, renamed or deleted while the tab is open", function()
    local c, ns = specLogin()
    local page = rulesPage()
    ns.SetSpecProfile(1, "Prot")
    wow.runTimers()
    eq(page.spec[1].text, "Primary: Prot")
    ns.RenameProfile("Prot", "Tank")
    wow.runTimers()
    eq(page.spec[1].text, "Primary: Tank")
    ns.DeleteProfile("Tank")
    wow.runTimers()
    eq(page.spec[1].text, "Primary: no profile")
end)

test("a spec link counts as a way to switch in the guide", function()
    local c, ns = specLogin()
    local step
    for _, s in ipairs(ns.GUIDE_STEPS) do if s.key == "switch" then step = s end end
    eq(step.check(c), false)
    ns.SetSpecProfile(2, "Prot")
    eq(step.check(c), true)
end)
