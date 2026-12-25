-- Tests for Modules/AddonRing.lua and its hand-over in Modules/Services.lua,
-- run outside the game on small stand-ins:  luajit Tools/test_addon_ring.lua
-- (from the addon's folder)

local fails, checks = 0, 0
local function ok(cond, what)
	checks = checks + 1
	if not cond then
		fails = fails + 1
		print("FAIL " .. what)
	end
end

-- anything the files touch and the tests do not care about
local function blank()
	local t = {}
	return setmetatable(t, {
		__index = function(self, k)
			local v = blank()
			rawset(self, k, v)
			return v
		end,
		__call = function() return blank() end,
	})
end

local timers, mouseDown, cursor, combat, waiting = {}, false, { 0, 0 }, false, {}
local function run()
	local n = 0
	while #timers > 0 and n < 50 do
		n = n + 1
		local due = timers
		timers = {}
		for _, fn in ipairs(due) do fn() end
	end
end

-- a frame: centre offsets on its parent's centre, or its own screen rect
local Frame = {}
Frame.__index = Frame
local function frame(name, parent, w, h)
	local f = setmetatable({ name = name, parent = parent, w = w or 31, h = h or 31, shown = true, points = {},
		scripts = {}, drag = false }, Frame)
	if name then _G[name] = f end
	return f
end
function Frame:GetName() return self.name end
function Frame:GetParent() return self.parent end
function Frame:SetParent(p) self.parent = p end
function Frame:IsShown() return self.shown end
function Frame:Show() self.shown = true end
function Frame:Hide() self.shown = false end
function Frame:SetShown(v) self.shown = v and true or false end
function Frame:GetWidth() return self.w end
function Frame:GetHeight() return self.h end
function Frame:GetScale() return 1 end
function Frame:GetEffectiveScale() return self.scale or (self.parent and self.parent:GetEffectiveScale()) or 1 end
function Frame:GetNumPoints() return #self.points end
function Frame:GetPoint() local p = self.points[1]; if p then return p[1], p[2], p[3], p[4], p[5] end end
function Frame:ClearAllPoints() self.points = {} end
function Frame:SetPoint(a, b, c, d, e)
	if self.points[1] and self.points[1][1] == a then self.points[1] = { a, b, c, d, e } return end
	self.points[#self.points + 1] = { a, b, c, d, e }
end
function Frame:GetRect() return self.l, self.b, self.w, self.h end
function Frame:GetCenter() return self.l + self.w / 2, self.b + self.h / 2 end
function Frame:GetChildren()
	local kids = {}
	for _, f in ipairs(self.kids or {}) do
		if f.parent == self then kids[#kids + 1] = f end
	end
	return unpack(kids)
end
function Frame:GetScript(n) return self.scripts[n] end
function Frame:SetScript(n, fn) self.scripts[n] = fn end
function Frame:HookScript(n, fn)
	local old = self.scripts[n]
	self.scripts[n] = function(...) if old then old(...) end fn(...) end
end
function Frame:RegisterForDrag() self.drag = true end
function Frame:IsMouseOver() return self.over end
function Frame:IsForbidden() return false end
function Frame:IsProtected() return false end
function Frame:RegisterEvent() end
function Frame:UnregisterAllEvents() end

local function hook(obj, method, fn)
	local old = obj[method]
	obj[method] = function(...) old(...); fn(...) end
end

-- the screen: 1600 x 900 in pixels, the UI at scale 1
_G.UIParent = frame(nil, nil, 1600, 900); UIParent.l, UIParent.b, UIParent.scale = 0, 0, 1
_G.MinimapCluster = frame("MinimapCluster", UIParent, 260, 300)
_G.Minimap = frame("Minimap", MinimapCluster, 250, 186)
_G.MinimapBackdrop = frame("MinimapBackdrop", MinimapCluster, 1, 1)
local function placeMap(l, b, w, h)
	Minimap.l, Minimap.b, Minimap.w, Minimap.h = l, b, w, h
	MinimapCluster.l, MinimapCluster.b, MinimapCluster.w, MinimapCluster.h = l - 5, b - 90, w + 10, h + 125
end
placeMap(1340, 660, 250, 186)
Minimap.kids = {}

_G.CreateFrame = function() local f = frame(nil, UIParent); f.scripts = {}; return f end
_G.InCombatLockdown = function() return combat end
_G.IsMouseButtonDown = function() return mouseDown end
_G.GetCursorPosition = function() return cursor[1], cursor[2] end
_G.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
_G.issecurevariable = function(name)
	local f = _G[name]
	if f and f.addon then return false, f.addon end
	return true
end
_G.GetMinimapShape = function() return "SQUARE" end
_G.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
_G.strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
_G.GameTooltip = blank()

local lib = { objects = {}, radius = 5 }
function lib.RegisterCallback() end
function lib:Show() end
function lib:Hide() end
_G.LibStub = { GetLibrary = function(_, major) if major == "LibDBIcon-1.0" then return lib end end }

local function button(name, addon, size)
	local f = frame(name, Minimap, size or 31, size or 31)
	f.addon = addon
	f.points = { { "CENTER", Minimap, "CENTER", 40, 40 } }
	f.scripts.OnClick = function() end
	Minimap.kids[#Minimap.kids + 1] = f
	return f
end

local modules = {}
local Safe = {}
function Safe.Number(v) if type(v) == "number" then return v end end
function Safe.Text(v) if type(v) == "string" then return v end end
function Safe.Value(v) return v end
function Safe.Call(o, m, ...) if type(o) == "table" and type(o[m]) == "function" then return o[m](o, ...) end end
function Safe.ScreenRect(f)
	if not (f and f.l) then return nil end
	local s = f:GetEffectiveScale()
	return f.l * s, f.b * s, (f.l + f.w) * s, (f.b + f.h) * s
end

local Perf = blank()
Perf.C_Timer = C_Timer
Perf.Shared = function(_, fn) return fn end
Perf.SetScript = function(f, n, fn) f:SetScript(n, fn) end
Perf.HookScript = function(f, n, fn) f:HookScript(n, fn) end
Perf.hooksecurefunc = hook

local MelloUI = blank()
MelloUI.Safe = Safe
MelloUI.Perf = { Scope = function() return Perf end }
MelloUI.Widgets = { IconPath = function(n) return n end, Tr = function(t) return t end }
MelloUI.On = function() end
MelloUI.Schedule = { WhenOutOfCombat = function(_, fn) waiting[#waiting + 1] = fn end }
function MelloUI:RegisterModule(name, def)
	def.isEnabled = true
	modules[name] = def
	return def
end
function MelloUI:GetModule(name) return modules[name] end

_G.SlashCmdList, _G.hooksecurefunc = {}, hook
MelloUI.MinimapPins = false   -- (loaded further down, as the pin tests need it)
local ns = { MelloUI = MelloUI }
assert(loadfile("Modules/Services.lua"))("MelloUI", ns)
assert(loadfile("Modules/AddonRing.lua"))("MelloUI", ns)
local R, S = MelloUI.AddonRing, modules.Services
S.db = { showBar = true, buttonLayout = "groups" }
for k, v in pairs(S.defaults) do if S.db[k] == nil then S.db[k] = v end end
ok(S.db.addonPlace == "ring", "the default is Around The Map")

--------------------------------------------------------------------------------
-- Layout
local function box(l, b, w, h, sw, sh)
	return { map = { l = l, b = b, r = l + w, t = b + h }, outer = { l = l - 12, b = b - 12, r = l + w + 12, t = b + h + 40 },
		w = sw or 1600, h = sh or 900 }
end
local function check(bx, n, size, label)
	local places = R.Layout(bx, n, size, 3)
	ok(#places == n, label .. ": a place for each")
	for i, p in ipairs(places) do
		local h = size / 2
		ok(p.x - h >= 0 and p.x + h <= bx.w and p.y - h >= 0 and p.y + h <= bx.h, label .. ": on the screen " .. i)
		local o = bx.outer
		ok(p.x + h <= o.l or p.x - h >= o.r or p.y + h <= o.b or p.y - h >= o.t, label .. ": outside the panel " .. i)
		ok(p.y >= bx.map.b, label .. ": never below the map " .. i)
		for j = i + 1, #places do
			local q = places[j]
			ok(math.abs(p.x - q.x) >= size or math.abs(p.y - q.y) >= size, label .. ": no overlap " .. i .. "/" .. j)
		end
	end
	return places
end
for _, n in ipairs({ 1, 4, 8, 9, 16, 25, 40 }) do
	check(box(1300, 600, 250, 186), n, 31, "room right and top, " .. n)
	check(box(1338, 660, 250, 186), n, 31, "against the screen's corner, " .. n)
	check(box(1338, 660, 180, 130), n, 31, "a small map, " .. n)
	check(box(10, 660, 250, 186), n, 31, "against the left edge, " .. n)
end
-- evenly spaced down the one side there is
do
	local p = check(box(1338, 660, 250, 186), 3, 31, "three")
	ok(math.abs((p[1].y - p[2].y) - (p[2].y - p[3].y)) < 0.01 and p[1].x == p[3].x, "evenly spaced on the left")
end

--------------------------------------------------------------------------------
-- Order
do
	local saved = {}
	local a = R.Order({ "C", "A", "B" }, saved)
	ok(table.concat(a) == "ABC", "new names in name order")
	ok(table.concat(R.Order({ "0", "A", "B", "C" }, saved)) == "ABC0", "a late one goes to the end")
	R.Move({ "A", "B", "C" }, saved, "C", 1)
	ok(table.concat(saved) == "CAB0", "moved, the absent one kept")
end

--------------------------------------------------------------------------------
-- The game's side
local coins = button("AuctionDealsMinimapButton", "AuctionDeals", 28)
local gk = button("GuildKeeperMinimapButton", "GuildKeeper")
local q = button("LibDBIcon10_Questie", "Questie")
q.scripts.OnDragStart, q.scripts.OnDragStop = function() end, function() end
lib.objects.Questie = q
q.db = { minimapPos = 148 }
local pin = button("SomePin", "Route", 14)

local function at(f)
	local p = f.points[1]
	return Minimap.l + Minimap.w / 2 + p[4], Minimap.b + Minimap.h / 2 + p[5]
end
local function outside(f)
	local x, y = at(f)
	local b = R.Box()
	local h = f.w / 2
	return x + h <= b.outer.l or x - h >= b.outer.r or y - h >= b.outer.t
end

S:AddonButtonsOnMap("lay"); run()
for _, f in ipairs({ coins, gk, q }) do ok(outside(f), f.name .. " stands outside the panel") end
ok(pin.points[1][4] == 40, "a map pin is left")
ok(#S.db.addonOrder == 3, "three names kept")

-- an addon places its own button again
gk:ClearAllPoints(); gk:SetPoint("CENTER", Minimap, "CENTER", 20, 20); run()
ok(outside(gk), "its own refresh is answered")

-- drag the last to the first place
local first, last = R.names[1], R.names[#R.names]
local lastButton = first == last and nil or (last == "Questie" and q or _G[last])
lastButton.scripts.OnDragStart(lastButton)
mouseDown = true
lastButton:ClearAllPoints(); lastButton:SetPoint("CENTER", Minimap, "CENTER", 1, 1); run()
ok(lastButton.points[1][4] == 1, "not moved while dragged")
mouseDown = false
cursor = { R.slots[1].x, R.slots[1].y }
lastButton.scripts.OnDragStop(lastButton); run()
ok(R.names[1] == last, "dropped where it was let go")
local x = at(lastButton)
ok(math.abs(x - R.slots[1].x) < 1 and outside(lastButton), "and stands in that place")

-- reload: fresh points, the same kept order
local kept = table.concat(S.db.addonOrder, ",")
for _, f in ipairs({ coins, gk, q }) do f.points = { { "CENTER", Minimap, "CENTER", 40, 40 } } end
S:AddonButtonsOnMap("lay"); run()
ok(table.concat(S.db.addonOrder, ",") == kept and R.names[1] == last, "the order survives a reload")

-- the panel moves and changes size
placeMap(700, 400, 320, 240)
S:AddonButtonsOnMap("lay"); run()
for _, f in ipairs({ coins, gk, q }) do ok(outside(f), f.name .. " follows the panel") end
placeMap(1340, 660, 180, 180)
S:AddonButtonsOnMap("lay"); run()
for _, f in ipairs({ coins, gk, q }) do ok(outside(f), f.name .. " follows a smaller panel") end

-- a late addon
local late = button("LueurMinimapButton", "Lueur")
S:AddonButtonsOnMap("lay"); run()
ok(outside(late) and R.names[#R.names] == "LueurMinimapButton", "a late button takes the last place")

-- hidden by its addon: the rest close up
late:Hide(); run()
ok(#R.names == 3, "a hidden button holds no place")
late:Show(); run()
ok(#R.names == 4, "shown again, placed again")

-- in a fight nothing moves until it ends
combat = true
gk:ClearAllPoints(); gk:SetPoint("CENTER", Minimap, "CENTER", 5, 5); run()
ok(gk.points[1][4] == 5 and #waiting > 0, "nothing moved in combat")
combat = false
for _, fn in ipairs(waiting) do fn() end
run()
ok(outside(gk), "placed after the fight")

-- the other setting: given back the points they had
S.db.addonPlace = "group"
ok(not S:AddonRingWanted(), "gathered: no ring")
R.Apply()
ok(not next(R.placed), "every point given back")
S.db.addonPlace = "ring"
R.Apply()
ok(outside(gk) and outside(coins), "and round the map again")
S.db.addonPlace, S.db.showBar = "group", false
ok(S:AddonRingWanted(), "with no bar to gather into, round the map")

--------------------------------------------------------------------------------
-- His report of 25 Dec: buttons on the old round path inside the square map
do
	S.db.addonPlace, S.db.showBar = "ring", true
	placeMap(1340, 660, 268, 198)
	R.Apply()
	-- the library lays it again round the game's 198 wide round map (a refresh)
	q:ClearAllPoints(); q:SetPoint("CENTER", Minimap, "CENTER", -84, 52); run()
	ok(outside(q), "a refresh onto the old circle is answered")
	q:Hide(); q:Show(); run()
	ok(outside(q), "hidden and shown again, still on the edge")
end

--------------------------------------------------------------------------------
-- Map pins on the cropped canvas (268 x 268, shown 268 x 198)
do
	local shown = frame(nil, MinimapCluster, 268, 198)
	Minimap.w, Minimap.h = 268, 268
	modules.MinimapPanel = { MapFrame = function() return shown end }
	local pins = { minimapPins = {}, AddMinimapIconMap = function() end }
	LibStub.libs = { ["HereBeDragons-Pins-2.0"] = pins }
	local function pin(y, data)
		local f = frame(nil, Minimap, 14, 14)
		f.a = 0.8
		f.GetAlpha = function(self) return self.a end
		f.SetAlpha = function(self, a) self.a = a end
		f.points = { { "CENTER", Minimap, "CENTER", 0, y } }
		pins.minimapPins[f] = data or {}
		return f
	end
	assert(loadfile("Modules/MinimapPins.lua"))("MelloUI", ns)
	local P = MelloUI.MinimapPins
	local inside, below, edge = pin(20), pin(-120), pin(-134, { floatOnEdge = true })
	P.Scan()
	ok(inside.a == 0.8, "a pin on the shown map is left")
	ok(below.a == 0, "a pin over the Services row is hidden")
	ok(edge.a == 0.8 and edge.points[1][5] == -92, "an edge pin stands on the shown edge")
	below:SetAlpha(0.5)
	ok(below.a == 0, "its addon's alpha does not show it")
	below:ClearAllPoints(); below:SetPoint("CENTER", Minimap, "CENTER", 0, 10)
	ok(below.a == 0.5, "back on the map, its own alpha again")
	modules.MinimapPanel = nil
	below:ClearAllPoints(); below:SetPoint("CENTER", Minimap, "CENTER", 0, -120)
	ok(below.a == 0.5, "nothing done on a whole canvas")
end

--------------------------------------------------------------------------------
-- The review's findings
do
	-- Questie's pins: its own library, not in LibStub
	local shown = frame(nil, MinimapCluster, 268, 198)
	modules.MinimapPanel = { MapFrame = function() return shown end }
	Minimap.w, Minimap.h = 268, 268
	local qpin = frame("QuestieFrame1", Minimap, 22, 22)
	qpin.addon = "Questie"
	qpin.scripts.OnClick = function() end
	qpin.a, qpin.mouse = 1, true
	qpin.GetAlpha = function(self) return self.a end
	qpin.SetAlpha = function(self, a) self.a = a end
	qpin.IsMouseEnabled = function(self) return self.mouse end
	qpin.EnableMouse = function(self, v) self.mouse = v end
	qpin.points = { { "CENTER", Minimap, "CENTER", 0, -120 } }
	Minimap.kids[#Minimap.kids + 1] = qpin
	local hbd = { minimapPins = { [qpin] = {} } }
	_G.QuestieLoader = { ImportModule = function() return hbd end }
	MelloUI.MinimapPins.Scan()
	ok(qpin.a == 0 and qpin.mouse == false, "a Questie pin past the edge is hidden and takes no pointer")
	R.Apply()
	ok(qpin.points[1][5] == -120, "a Questie pin never joins the ring")
	qpin:ClearAllPoints(); qpin:SetPoint("CENTER", Minimap, "CENTER", 0, 0)
	ok(qpin.a == 1 and qpin.mouse == true, "back on the map, shown and clickable")
	modules.MinimapPanel, _G.QuestieLoader = nil, nil

	-- drag scripts replaced under our hooks (LibDBIcon's Lock and Unlock)
	R.Apply()
	q.scripts.OnDragStart, q.scripts.OnDragStop = function() end, function() end
	q.scripts.OnMouseDown(q)
	mouseDown = true
	q:ClearAllPoints(); q:SetPoint("CENTER", Minimap, "CENTER", 3, 3); run()
	ok(q.points[1][4] == 3, "still followed as a drag after its scripts were replaced")
	mouseDown = false
	cursor = { R.slots[#R.slots].x, R.slots[#R.slots].y }
	run()
	ok(R.names[#R.names] == "Questie" and outside(q), "and dropped where it was let go")

	-- a button bag holds one when the ring is given up
	local bag = frame("SomeBag", UIParent)
	gk.points = { { "CENTER", bag, "CENTER", 7, 7 } }
	S.db.addonPlace, S.db.showBar = "group", true
	R.Apply()
	ok(gk.points[1][2] == bag, "a bag's button is left with the bag")
	S.db.addonPlace = "ring"

	-- Services off: on the edge of the map as it is, not the old places
	R.Apply()
	for _, f in ipairs({ coins, q }) do f.points = { { "CENTER", Minimap, "CENTER", 40, 40 } } end
	placeMap(1340, 660, 250, 250)
	R.Apply()
	q.points = { { "CENTER", Minimap, "CENTER", -84, 52 } }
	q.db.minimapPos = 180
	S.isEnabled = false
	S:OnDisable(); run()
	ok(math.abs(math.abs(q.points[1][4]) - 130) < 1, "Services off: a library button stands on the edge, x " .. q.points[1][4])
	S.isEnabled = true
end

print(string.format("%d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
