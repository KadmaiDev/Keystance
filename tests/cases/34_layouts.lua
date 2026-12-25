-- Tests: the keyboards drawn for each country (Layouts.lua): each key where it is on the
-- real keyboard, found by the name the game gives it. That the game names Å, ½ and the rest
-- by their own character is an assumption until seen on Forever.

local KEYBOARDS = { "ansi", "iso", "se", "no", "dk" }

-- A row of a layout's keys, left to right, without the modifiers and blanks.
local function rowKeys(ns, layoutKey, r)
    local keys = {}
    for _, info in ipairs(ns.LAYOUTS[layoutKey].rows[r]) do
        if info[1] ~= "" and not info.mod then keys[#keys + 1] = info[1] end
    end
    return table.concat(keys, " ")
end

test("the Nordic keyboards have each country's keys in their places", function()
    local ns = start(nil)
    local expected = {
        se = { "§ 1 2 3 4 5 6 7 8 9 0 + ´ BACKSPACE", "TAB Q W E R T Y U I O P Å ¨ ENTER",
            "CAPSLOCK A S D F G H J K L Ö Ä '", "< Z X C V B N M , . -" },
        no = { "| 1 2 3 4 5 6 7 8 9 0 + \\ BACKSPACE", "TAB Q W E R T Y U I O P Å ¨ ENTER",
            "CAPSLOCK A S D F G H J K L Ø Æ '", "< Z X C V B N M , . -" },
        dk = { "½ 1 2 3 4 5 6 7 8 9 0 + ´ BACKSPACE", "TAB Q W E R T Y U I O P Å ¨ ENTER",
            "CAPSLOCK A S D F G H J K L Æ Ø '", "< Z X C V B N M , . -" },
    }
    for layoutKey, rows in pairs(expected) do
        for i, keys in ipairs(rows) do eq(rowKeys(ns, layoutKey, i + 1), keys, layoutKey) end
    end
end)

test("the US and UK keyboards kept their keys", function()
    local ns = start(nil)
    eq(rowKeys(ns, "ansi", 2), "` 1 2 3 4 5 6 7 8 9 0 - = BACKSPACE")
    eq(rowKeys(ns, "ansi", 3), "TAB Q W E R T Y U I O P [ ] \\")
    eq(rowKeys(ns, "iso", 2), "` 1 2 3 4 5 6 7 8 9 0 - = BACKSPACE")
    eq(rowKeys(ns, "iso", 3), "TAB Q W E R T Y U I O P [ ] ENTER")
    eq(rowKeys(ns, "iso", 4), "CAPSLOCK A S D F G H J K L ; ' #")
    eq(rowKeys(ns, "iso", 5), "\\ Z X C V B N M , . /")
end)

test("every keyboard's rows line up, with no key drawn twice", function()
    local ns = start(nil)
    for _, layoutKey in ipairs(KEYBOARDS) do
        local seen = {}
        for r, row in ipairs(ns.LAYOUTS[layoutKey].rows) do
            local width = 0
            for _, info in ipairs(row) do
                width = width + (info.gap or 0) + (info.w or 1)
                if info[1] ~= "" and not info.mod then
                    eq(seen[info[1]], nil, layoutKey .. " " .. info[1])
                    seen[info[1]] = true
                end
            end
            eq(width, 15, layoutKey .. " row " .. r)
        end
    end
end)

test("on the Danish keyboard, binds on Æ, Ø, Å and < show on their keys, not in the list", function()
    loginWithSetup(nil)
    wow.bindings["Æ"], wow.bindings["SHIFT-Å"], wow.bindings["<"] = "ACTIONBUTTON2", "ACTIONBUTTON1", "TOGGLEWORLDMAP"
    local page = keyboardPage()
    assert(page.others.text:find("Æ", 1, true), "listed under a US keyboard, which has no Æ")
    click(choice(page.layoutRow, "DK"))
    eq(KeystanceDB.settings.layout, "dk")
    eq(page.layoutKey, "dk")
    eq(capFor(page, "Æ").slot, 2)
    eq(capFor(page, "Æ").label.text, "Æ")
    eq(capFor(page, "<").command, "TOGGLEWORLDMAP")
    assert(not page.others.text:find("Æ", 1, true), page.others.text)
    eq(capFor(page, "["), nil)
    click(page.toggles[1]) -- Shift
    eq(capFor(page, "Å").fullKey, "SHIFT-Å")
    eq(capFor(page, "Å").slot, 1)
end)

test("a chosen Nordic keyboard is kept at the next login", function()
    loginWithSetup({ settings = { layout = "no" } })
    eq(keyboardPage().layoutKey, "no")
end)

test("hovering a country's button names its keyboard", function()
    loginWithSetup(nil)
    local page = keyboardPage()
    local b = choice(page.layoutRow, "SE/FI")
    b.scripts.OnEnter(b)
    eq(GameTooltip.lines[1][1], "Swedish and Finnish keyboard")
end)

test("the keyboard buttons fit beside Numpad and Heat map in the window's width", function()
    loginWithSetup(nil)
    local page = keyboardPage()
    local used = page.layoutRow:GetWidth() + 10 + page.numpad:GetWidth() + 6 + page.heat:GetWidth()
    assert(used <= 720 - 2 * 8 - 2 * 16, used)
end)

test("the Norwegian | key is written so the game shows it instead of reading a colour code", function()
    local ns = start(nil)
    eq(ns.KeyLabel("|"), "||")
    eq(ns.ShortKey("SHIFT-|"), "s||")
end)

test("the heat map and Move your hand work on every keyboard, and left undoes right", function()
    local _, ns = loginWithSetup(nil)
    wow.bindings.A, wow.bindings.S, wow.bindings.D = "STRAFELEFT", "MOVEBACKWARD", "STRAFERIGHT"
    wow.fire("UPDATE_BINDINGS")
    local usE = ns.KeyReach("ansi", "E", "")
    for _, layoutKey in ipairs(KEYBOARDS) do
        eq(ns.KeyReach(layoutKey, "E", ""), usE, layoutKey)
        local to = ns.HandShiftMap(layoutKey, 1)
        local first = ns.LAYOUTS[layoutKey].rows[2][1][1]
        eq(to["7"], first, layoutKey .. ": the edge wraps to the key left of 1")
        local back = ns.HandShiftMap(layoutKey, -1, "F")
        for from, dest in pairs(to) do eq(back[dest], from, layoutKey .. " " .. dest) end
    end
    eq(ns.HandShiftMap("dk", 1)["<"], "Z")
end)
