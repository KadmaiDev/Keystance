-- Keystance keyboard layouts, as data. Each row is a list of keys: { key, w = width in key
-- units (default 1), gap = space before it in key units, mod = true for Shift/Ctrl/Alt }.
-- `key` is the game's name for the key (what GetBindingAction takes). The function row
-- sits a little apart from the rest, like on a real keyboard.
-- Keys the game names differently on some keyboards simply don't match; bound keys that
-- aren't drawn are listed under the keyboard, so nothing is ever hidden.
local ADDON, ns = ...
if ns.disabled then return end -- another copy of Keystance is running (Core.lua)
local L = ns.L

local FROW = {
    { "ESCAPE" }, { "F1", gap = 1 }, { "F2" }, { "F3" }, { "F4" }, { "F5", gap = 0.5 }, { "F6" }, { "F7" }, { "F8" },
    { "F9", gap = 0.5 }, { "F10" }, { "F11" }, { "F12" },
}
-- The keys every keyboard has, shared by all of them (each costs memory once).
local DIGITS = { { "1" }, { "2" }, { "3" }, { "4" }, { "5" }, { "6" }, { "7" }, { "8" }, { "9" }, { "0" } }
local TOP = { { "Q" }, { "W" }, { "E" }, { "R" }, { "T" }, { "Y" }, { "U" }, { "I" }, { "O" }, { "P" } }
local HOME = { { "A" }, { "S" }, { "D" }, { "F" }, { "G" }, { "H" }, { "J" }, { "K" }, { "L" } }
local LOW = { { "Z" }, { "X" }, { "C" }, { "V" }, { "B" }, { "N" }, { "M" } }
local TAB, CAPS, BACKSPACE = { "TAB", w = 1.5 }, { "CAPSLOCK", w = 1.75 }, { "BACKSPACE", w = 2 }
local RIGHT_SHIFT = { "SHIFT", w = 2.75, mod = true }
local BOTTOM = {
    { "CTRL", w = 1.25, mod = true }, { "", w = 1.25 }, { "ALT", w = 1.25, mod = true }, { "SPACE", w = 6.25 },
    { "ALT", w = 1.25, mod = true }, { "", w = 1.25 }, { "", w = 1.25 }, { "CTRL", w = 1.25, mod = true },
}

-- A row: the keys before the shared ones, those, then the ones after.
local function Row(before, shared, after)
    local row = {}
    for _, keys in ipairs({ before, shared, after }) do
        for _, info in ipairs(keys) do row[#row + 1] = info end
    end
    return row
end

-- A European (ISO) QWERTY keyboard: Enter two rows tall, a key more by it and one by the left
-- Shift. `keys` are the ones that differ between countries, each list left to right: `numbers`
-- (left of 1, then the two after 0), `top` (after P), `home` (after L) and `low` (by the left
-- Shift, then the three after M).
local ISO_ENTER, ISO_ENTER_FOOT = { "ENTER", w = 1.5 }, { "", w = 1.25 }
local ISO_SHIFT = { "SHIFT", w = 1.25, mod = true }
local function Iso(name, keys)
    local n, t, h, l = keys.numbers, keys.top, keys.home, keys.low
    return {
        name = name,
        rows = {
            FROW,
            Row({ { n[1] } }, DIGITS, { { n[2] }, { n[3] }, BACKSPACE }),
            Row({ TAB }, TOP, { { t[1] }, { t[2] }, ISO_ENTER }),
            Row({ CAPS }, HOME, { { h[1] }, { h[2] }, { h[3] }, ISO_ENTER_FOOT }),
            Row({ ISO_SHIFT, { l[1] } }, LOW, { { l[2] }, { l[3] }, { l[4] }, RIGHT_SHIFT }),
            BOTTOM,
        },
    }
end

ns.LAYOUTS = {
    -- US and most of the world.
    ansi = {
        name = L["US keyboard"],
        rows = {
            FROW,
            Row({ { "`" } }, DIGITS, { { "-" }, { "=" }, BACKSPACE }),
            Row({ TAB }, TOP, { { "[" }, { "]" }, { "\\", w = 1.5 } }),
            Row({ CAPS }, HOME, { { ";" }, { "'" }, { "ENTER", w = 2.25 } }),
            Row({ { "SHIFT", w = 2.25, mod = true } }, LOW, { { "," }, { "." }, { "/" }, RIGHT_SHIFT }),
            BOTTOM,
        },
    },
    -- UK: a # key by Enter and a \ key by the left Shift (their game names aren't verified).
    iso = Iso(L["UK keyboard"], { numbers = { "`", "-", "=" }, top = { "[", "]" }, home = { ";", "'", "#" },
        low = { "\\", ",", ".", "/" } }),
    -- The Nordic keyboards. The game names a key by the character it types on its own, in
    -- capitals if it has any (KeyUI's German keyboard looks up its keys that way); these
    -- names haven't been checked on Forever.
    se = Iso(L["Swedish and Finnish keyboard"], { numbers = { "§", "+", "´" }, top = { "Å", "¨" },
        home = { "Ö", "Ä", "'" }, low = { "<", ",", ".", "-" } }),
    no = Iso(L["Norwegian keyboard"], { numbers = { "|", "+", "\\" }, top = { "Å", "¨" },
        home = { "Ø", "Æ", "'" }, low = { "<", ",", ".", "-" } }),
    dk = Iso(L["Danish keyboard"], { numbers = { "½", "+", "´" }, top = { "Å", "¨" },
        home = { "Æ", "Ø", "'" }, low = { "<", ",", ".", "-" } }),
}
-- A game controller, drawn as a diagram: an outline of one in the middle (media/controller.tga,
-- drawn by tools/make_controller.py in the same PAD_W x PAD_H pixels), and each button's
-- binding in a column to its left or right, joined to the button by a line. `at` is the
-- button's spot on the drawing, in those pixels from its top-left. Button names measured on
-- Forever (C_GamePad.ButtonIndexToBinding, 2026-09-28); their symbols come from
-- GetBindingText, which gives the connected controller's own icons. Stick directions
-- (usually movement), the extra buttons and paddles aren't drawn; bound ones show under
-- "Also bound".
ns.PAD_W, ns.PAD_H = 300, 218
ns.LAYOUTS.pad = {
    name = L["Controller"], pad = true,
    left = {
        { "PADLTRIGGER", at = { 72, 8 } }, { "PADLSHOULDER", at = { 40, 30 } }, { "PADBACK", at = { 126, 56 } },
        { "PADLSTICK", at = { 80, 84 } }, { "PADDUP", at = { 115, 124 } }, { "PADDLEFT", at = { 101, 138 } },
        { "PADDRIGHT", at = { 129, 138 } }, { "PADDDOWN", at = { 115, 152 } },
    },
    -- `via`: a bend on the way, where the straight line would cross another button.
    right = {
        { "PADRTRIGGER", at = { 228, 8 } }, { "PADRSHOULDER", at = { 260, 30 } }, { "PADFORWARD", at = { 174, 56 } },
        { "PAD4", at = { 228, 70 } }, { "PAD2", at = { 246, 88 } }, { "PAD1", at = { 228, 106 } },
        { "PAD3", at = { 210, 88 }, via = { 207, 112 } }, { "PADRSTICK", at = { 190, 138 } },
    },
}

-- The controller buttons set to act as Shift, Ctrl and Alt (the game's GamePadEmulate
-- settings): { [button] = "SHIFT"|"CTRL"|"ALT" }.
local padMods = {}
local EMULATE = { { "GamePadEmulateShift", "SHIFT" }, { "GamePadEmulateCtrl", "CTRL" }, { "GamePadEmulateAlt", "ALT" } }
function ns.PadModifiers()
    for k in pairs(padMods) do padMods[k] = nil end
    if not GetCVar then return padMods end
    for _, m in ipairs(EMULATE) do
        local ok, button = pcall(GetCVar, m[1])
        if ok and type(button) == "string" and button ~= "" and button ~= "none" then padMods[button] = m[2] end
    end
    return padMods
end

-- True while the player is playing with a controller (not merely one being set up:
-- gamepad support on with a controller known was true while playing with the keyboard).
local function PadActive()
    if not (C_GamePad and C_GamePad.IsEnabled and IsUsingGamepad) then return false end
    local ok, enabled = pcall(C_GamePad.IsEnabled)
    if not (ok and enabled) then return false end
    local okUsing, using = pcall(IsUsingGamepad)
    return okUsing and using and true or false
end

-- The navigation block and the numpad, drawn with the Numpad option. Keys are placed by
-- row (as the main keyboard's rows) and column `x` in key units within their block; `h` is
-- a key two rows tall. Most names were seen bound in game (NUMPAD0, NUMPAD5, NUMLOCK,
-- NUMPADDIVIDE, NUMPADMINUS, NUMPADPLUS, PRINTSCREEN, INSERT, DELETE, HOME, END, PAGEUP,
-- PAGEDOWN, UP, DOWN, LEFT, RIGHT); NUMPADMULTIPLY, NUMPADDECIMAL and NUMPADENTER aren't
-- confirmed (a wrong one just shows under "Also bound").
ns.NAV_KEYS = {
    { "PRINTSCREEN", row = 1, x = 0 }, { "SCROLLLOCK", row = 1, x = 1 }, { "PAUSE", row = 1, x = 2 },
    { "INSERT", row = 2, x = 0 }, { "HOME", row = 2, x = 1 }, { "PAGEUP", row = 2, x = 2 },
    { "DELETE", row = 3, x = 0 }, { "END", row = 3, x = 1 }, { "PAGEDOWN", row = 3, x = 2 },
    { "UP", row = 5, x = 1 },
    { "LEFT", row = 6, x = 0 }, { "DOWN", row = 6, x = 1 }, { "RIGHT", row = 6, x = 2 },
}
ns.NUMPAD_KEYS = {
    { "NUMLOCK", row = 2, x = 0 }, { "NUMPADDIVIDE", row = 2, x = 1 }, { "NUMPADMULTIPLY", row = 2, x = 2 },
    { "NUMPADMINUS", row = 2, x = 3 },
    { "NUMPAD7", row = 3, x = 0 }, { "NUMPAD8", row = 3, x = 1 }, { "NUMPAD9", row = 3, x = 2 },
    { "NUMPADPLUS", row = 3, x = 3, h = 2 },
    { "NUMPAD4", row = 4, x = 0 }, { "NUMPAD5", row = 4, x = 1 }, { "NUMPAD6", row = 4, x = 2 },
    { "NUMPAD1", row = 5, x = 0 }, { "NUMPAD2", row = 5, x = 1 }, { "NUMPAD3", row = 5, x = 2 },
    { "NUMPADENTER", row = 5, x = 3, h = 2 },
    { "NUMPAD0", row = 6, x = 0, w = 2 }, { "NUMPADDECIMAL", row = 6, x = 2 },
}

-- The mouse: middle button, side buttons and the wheel.
ns.MOUSE_KEYS = { "BUTTON3", "BUTTON4", "BUTTON5", "MOUSEWHEELUP", "MOUSEWHEELDOWN" }

-- The layout for the setting: "auto" picks the controller while one is in use, else UK for
-- an English (UK) game client, else US. The game has no Nordic languages to tell those
-- keyboards by, so they're picked by hand.
function ns.LayoutKey(setting)
    if ns.LAYOUTS[setting] then return setting end
    if PadActive() then return "pad" end
    return GetLocale() == "enGB" and "iso" or "ansi"
end

-- Short labels for key caps and bar buttons.
local SHORT = {
    ESCAPE = "Esc", BACKSPACE = "Bksp", CAPSLOCK = "Caps", ENTER = "Enter", SPACE = "Space", TAB = "Tab",
    SHIFT = "Shift", CTRL = "Ctrl", ALT = "Alt", BUTTON3 = "M3", BUTTON4 = "M4", BUTTON5 = "M5",
    MOUSEWHEELUP = "WhUp", MOUSEWHEELDOWN = "WhDn",
    PRINTSCREEN = "PrtSc", SCROLLLOCK = "ScrLk", PAUSE = "Pause", INSERT = "Ins", HOME = "Home",
    PAGEUP = "PgUp", DELETE = "Del", END = "End", PAGEDOWN = "PgDn", UP = "Up", DOWN = "Down",
    LEFT = "Left", RIGHT = "Right", NUMLOCK = "Num", NUMPADDIVIDE = "N/", NUMPADMULTIPLY = "N*",
    NUMPADMINUS = "N-", NUMPADPLUS = "N+", NUMPADENTER = "NEnt", NUMPADDECIMAL = "N.",
    NUMPAD0 = "N0", NUMPAD1 = "N1", NUMPAD2 = "N2", NUMPAD3 = "N3", NUMPAD4 = "N4", NUMPAD5 = "N5",
    NUMPAD6 = "N6", NUMPAD7 = "N7", NUMPAD8 = "N8", NUMPAD9 = "N9",
    ["|"] = "||", -- left of 1 on a Norwegian keyboard: doubled, as one alone starts a colour code
}
function ns.KeyLabel(key)
    if SHORT[key] then return SHORT[key] end
    -- A controller button: the game's own icon for it.
    if key:sub(1, 3) == "PAD" and GetBindingText then
        local text = GetBindingText(key)
        if type(text) == "string" and text ~= "" then return text end
    end
    return key
end

-- A bound key as bar buttons show it: modifiers as s, c, a ("SHIFT-1" is "s1"). Cached.
local short = {}
function ns.ShortKey(key)
    if not key then return nil end
    local s = short[key]
    if s then return s end
    local rest = key
    local mods = ""
    for _, m in ipairs({ { "ALT%-", "a" }, { "CTRL%-", "c" }, { "SHIFT%-", "s" } }) do
        local stripped, n = rest:gsub("^" .. m[1], "", 1)
        if n > 0 and stripped ~= "" then mods, rest = mods .. m[2], stripped end
    end
    s = mods .. ns.KeyLabel(rest)
    short[key] = s
    return s
end

-- Splits a bound key into its modifier prefix ("ALT-CTRL-SHIFT-", in the game's order)
-- and its base key. A lone "-" is a key, not a modifier.
-- Cached: keys are few and split every time the keyboard is redrawn.
local MODS = { "ALT-", "CTRL-", "SHIFT-" }
local splitPrefix, splitBase = {}, {}
function ns.SplitKey(key)
    local base = splitBase[key]
    if base then return splitPrefix[key], base end
    local prefix, rest = "", key
    for _, m in ipairs(MODS) do
        if rest:sub(1, #m) == m and #rest > #m then
            prefix, rest = prefix .. m, rest:sub(#m + 1)
        end
    end
    splitPrefix[key], splitBase[key] = prefix, rest
    return prefix, rest
end
