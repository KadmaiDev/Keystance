-- Tests: a profile linked to each talent spec (dual spec), applied when the player switches
-- spec, and its two buttons on the Rules tab.
---------------------------------------------------------------------------
-- Vespera with Ret and Prot (as rulesLogin), Ret in use, and her second spec unlocked.
function specLogin()
    local c, ns = rulesLogin()
    wow.specGroups = 2
    return c, ns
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
    wow.specGroups = 2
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

-- Lets every timer run, those started by timers too.
local function settle()
    for _ = 1, 6 do wow.runTimers() end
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
    eq(slotId(5), 777)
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
