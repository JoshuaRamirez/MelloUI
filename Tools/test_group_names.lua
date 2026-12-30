-- Tests for the names on MelloUI's group frames (MelloUI_GroupFrames/
-- GroupButton.lua's Button.Name and Button.ShownName, with the real
-- MelloUI:UnitNameAs from Core/Core.lua), run outside the game on small
-- stand-ins:  luajit Tools/test_group_names.lua   (from the addon's folder)

local fails, checks = 0, 0
local function eq(got, want, what)
	checks = checks + 1
	if got ~= want then
		fails = fails + 1
		print(("FAIL %s: got %s, want %s"):format(what, tostring(got), tostring(want)))
	end
end

-- this client: UnitName gives the first name alone, NameUtil the surname too
local FULL = { party1 = "Siobhan Copperston", party2 = "Zoë Brightwater", npc = "Forest Spider" }
local arrived = true
function _G.UnitName(unit)
	if not arrived then return "Unknown" end
	return (FULL[unit]:match("^%S+"))
end
function _G.UnitIsPlayer(unit) return unit ~= "npc" end
_G.NameUtil = {
	FormatUnitNameForDisplay = function(unit) return arrived and FULL[unit] or "Unknown" end,
	GetUnitFirstName = _G.UnitName,
}

local ui = { isEnabled = true, db = { nameFormat = "both" } }
local MelloUI = {
	Widgets = {}, Meaning = { groupGrey = { 0.5, 0.5, 0.5 } },
	Safe = { IsSecret = function(v) return type(v) == "table" end, Text = function(v) return v end,
		Finite = function(v) return v end, Value = function(v) return v end },
	GetModule = function(_, name) return name == "UIModifications" and ui or nil end,
}
_G.MelloUI = MelloUI

-- UnitNameAs as Core.lua has it (the file itself needs the whole game)
local core = assert(io.open("Core/Core.lua")):read("*a")
local from = assert(core:find("local function PlainOrSecret", 1, true))
local upto = select(2, core:find("\nfunction MelloUI:UnitNameAs.-\nend\n", from))
assert(load("local MelloUI, Safe = ...\n" .. core:sub(from, upto)))(MelloUI, MelloUI.Safe)

local db = { nameColour = "white", nameLength = 0 }
local ns = { MelloUI = MelloUI, RD = { DB = function() return db end }, Looks = {} }
assert(loadfile("MelloUI_GroupFrames/GroupButton.lua"))("MelloUI_GroupFrames", ns)
local Button = ns.Button

local function frame(unit, sample)
	local f = { unit = unit, sample = sample }
	f.name = { SetText = function(_, t) f.text = t end, SetTextColor = function() end }
	return f
end
local function shown(unit)
	local f = frame(unit)
	Button.Name(f)
	return f.text
end

local CHOICES = {
	both = { "Siobhan Copperston", "Zoë Brightwater" },
	initial = { "S. Copperston", "Z. Brightwater" },
	firstinitial = { "Siobhan C.", "Zoë B." },
	first = { "Siobhan", "Zoë" },
	last = { "Copperston", "Brightwater" },
}
for mode, want in pairs(CHOICES) do
	ui.db.nameFormat = mode
	eq(shown("party1"), want[1], mode)
	eq(shown("party2"), want[2], mode .. ", a UTF-8 name")
	eq(Button.ShownName("party1"), want[1], mode .. ", the portrait frames' name")
	eq(shown("npc"), "Forest Spider", mode .. ", an NPC stays whole")
end

ui.db.nameFormat = "both"
db.nameLength = 10
eq(shown("party1"), "Siobhan Co", "the name length limit still cuts")
db.nameLength = 0

ui.isEnabled = false
ui.db.nameFormat = "first"
eq(shown("party1"), "Siobhan Copperston", "UI Modifications off: the full name")
ui.isEnabled = true
ui.db.nameFormat = "both"

arrived = false
eq(shown("party1"), "Unknown", "a name not here yet")
arrived = true
eq(shown("party1"), "Siobhan Copperston", "the same name once it has arrived")

-- a secret name (a table here: it cannot be cut into first and surname)
local secret = {}
local format = _G.NameUtil.FormatUnitNameForDisplay
_G.NameUtil.FormatUnitNameForDisplay = function() return secret end
for mode in pairs(CHOICES) do
	ui.db.nameFormat = mode
	if mode ~= "first" then
		eq(Button.ShownName("party1"), secret, mode .. ", a secret name stays whole")
	end
end
ui.db.nameFormat = "both"
_G.NameUtil.FormatUnitNameForDisplay = format

local util = _G.NameUtil
_G.NameUtil = nil
eq(shown("party1"), "Siobhan", "no NameUtil: UnitName")
_G.NameUtil = util

local f = frame(nil, { name = "Fellaria" })
Button.Name(f)
eq(f.text, "Fellaria", "the preview's made-up name as it is")

print(("%d checks, %d failed"):format(checks, fails))
os.exit(fails == 0 and 0 or 1)
