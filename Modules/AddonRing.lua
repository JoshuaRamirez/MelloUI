--------------------------------------------------------------------------------
-- MelloUI - Addon buttons around the map
--
-- Every other addon's minimap button stood evenly round the outside of the
-- map (Services' setting "Addon Minimap Buttons": Around The Map). The sides
-- used are those with room on the screen: right, top (over the header) and
-- left, beside the header and the map -- never below the map, beside or under
-- the Services row and the objectives. More buttons than one ring holds start a second ring.
-- A button dragged and let go takes the place nearest the pointer; the order
-- is kept in Services' settings (addonOrder), so it survives /reload. An
-- addon that places its button again (its own refresh or drag) is answered
-- on the next frame. Positions only: no parent, show state or addon setting is
-- changed, and nothing is moved in combat.
--------------------------------------------------------------------------------

local _, ns = ...
local MelloUI = ns.MelloUI
local Perf = MelloUI.Perf:Scope("Services")
local C_Timer = Perf.C_Timer
local Safe = MelloUI.Safe
local Num = Safe.Number

local R = {
	GAP = 3,      -- UI units between two buttons, and from the panel's edge
	RINGS = 20,   -- never more rings than this
	SIZE = 31,    -- a button whose size cannot be read
	placed = {},  -- [button] = the one point it had before (given back)
	wrote = setmetatable({}, { __mode = "k" }),   -- [button] = the offsets we last gave it
	hooked = setmetatable({}, { __mode = "k" }),
	slots = {},   -- the places of the last layout, in path order (screen pixels)
	names = {},   -- the buttons of the last layout, in the same order
}
MelloUI.AddonRing = R

local ON = { "Minimap", "MinimapBackdrop", "MinimapCluster" }

--------------------------------------------------------------------------------
-- Geometry (no game calls: Tools/test_addon_ring.lua)
--------------------------------------------------------------------------------

-- The sides of ring `k` that have room, in path order: right (upward), top
-- (leftward), left (downward). `box`: { outer = the panel, map = the map,
-- w = screen width, h = screen height }, each rect { l, b, r, t }.
local function Sides(box, k, size, gap)
	local o, m = box.outer, box.map
	local off = gap + size / 2 + k * (size + gap)
	local height, width = o.t - m.b, m.r - m.l   -- (beside the header too)
	local sides = {}
	if o.r + off + size / 2 <= box.w then
		sides[#sides + 1] = { len = height, x = o.r + off, y = m.b, dx = 0, dy = 1 }
	end
	if o.t + off + size / 2 <= box.h then
		sides[#sides + 1] = { len = width, x = m.r, y = o.t + off, dx = -1, dy = 0 }
	end
	if o.l - off - size / 2 >= 0 then
		sides[#sides + 1] = { len = height, x = o.l - off, y = o.t, dx = 0, dy = -1 }
	end
	return sides
end

-- `take` buttons shared among sides holding cap each, in proportion
local function Share(sides, take, total)
	local given, order = 0, {}
	for i, s in ipairs(sides) do
		local quota = take * s.cap / total
		s.n = math.floor(quota)
		given = given + s.n
		order[i] = { s = s, rest = quota - s.n, i = i }
	end
	table.sort(order, function(a, b)
		if math.abs(a.rest - b.rest) > 1e-9 then
			return a.rest > b.rest
		end
		return a.i > b.i   -- (a tie: the left side first, the one beside the world)
	end)
	for i = 1, take - given do
		order[i].s.n = order[i].s.n + 1
	end
end

-- `count` places { x, y } round the box, evenly spaced on each side
function R.Layout(box, count, size, gap)
	local out = {}
	local pitch = size + gap
	local k = 0
	while #out < count and k < R.RINGS do
		local sides = Sides(box, k, size, gap)
		local total = 0
		for _, s in ipairs(sides) do
			s.cap = math.max(1, math.floor(s.len / pitch))
			total = total + s.cap
		end
		if total > 0 then
			local take = math.min(count - #out, total)
			Share(sides, take, total)
			for _, s in ipairs(sides) do
				for i = 1, s.n do
					local d = s.len * (i - 0.5) / s.n
					out[#out + 1] = { x = s.x + s.dx * d, y = s.y + s.dy * d }
				end
			end
		end
		k = k + 1
	end
	-- no room on any side (a map wider than the screen): down its left edge
	local i = 0
	while #out < count do
		i = i + 1
		out[#out + 1] = { x = size / 2, y = box.map.t - pitch * (i - 0.5) }
	end
	return out
end

-- The names in `present` in their kept order; one not kept yet is added at the
-- end of `saved` (in name order), so it stays where it first stood
function R.Order(present, saved)
	local rank, new = {}, {}
	for i, name in ipairs(saved) do
		rank[name] = i
	end
	for _, name in ipairs(present) do
		if not rank[name] then
			new[#new + 1] = name
		end
	end
	table.sort(new)
	for _, name in ipairs(new) do
		saved[#saved + 1] = name
		rank[name] = #saved
	end
	local out = {}
	for i, name in ipairs(present) do
		out[i] = name
	end
	table.sort(out, function(a, b)
		return rank[a] < rank[b]
	end)
	return out
end

-- `name` moved to place `index` among the shown `order`; the names in `saved`
-- that are not shown now (an addon switched off) keep their places in it
function R.Move(order, saved, name, index)
	local new, shown = {}, {}
	for _, n in ipairs(order) do
		shown[n] = true
		if n ~= name then
			new[#new + 1] = n
		end
	end
	if not shown[name] then
		return
	end
	table.insert(new, math.max(1, math.min(index, #new + 1)), name)
	local at = 0
	for i, n in ipairs(saved) do
		if shown[n] then
			at = at + 1
			saved[i] = new[at]
		end
	end
end

function R.Nearest(slots, x, y)
	local best, far
	for i, s in ipairs(slots) do
		local d = (s.x - x) ^ 2 + (s.y - y) ^ 2
		if not far or d < far then
			best, far = i, d
		end
	end
	return best
end

--------------------------------------------------------------------------------
-- The game's side
--------------------------------------------------------------------------------

local function Services()
	return MelloUI:GetModule("Services")
end

function R.Active()
	local s = Services()
	return (s and s.AddonRingWanted and s:AddonRingWanted()) and true or false
end

local function IsMapFrame(f)
	for _, key in ipairs(ON) do
		if f ~= nil and f == rawget(_G, key) then
			return true
		end
	end
	return false
end

-- on the map (not held by an addon's button bag, not hidden)
local function Standing(button)
	if not Safe.Call(button, "IsShown") or Safe.Call(button, "IsProtected") then
		return false
	end
	if not IsMapFrame(Safe.Call(button, "GetParent")) or Safe.Call(button, "GetNumPoints") ~= 1 then
		return false
	end
	local _, rel = Safe.Call(button, "GetPoint", 1)
	return IsMapFrame(rel)
end

local function Rect(region)
	local l, b, r, t = Safe.ScreenRect(region)
	if l then
		return { l = l, b = b, r = r, t = t }
	end
end

-- the screen, the map's shown part and the whole panel round it
function R.Box()
	local panel = MelloUI:GetModule("MinimapPanel")
	local shown = panel and panel.MapFrame and panel:MapFrame() or Minimap
	local map = Rect(shown)
	local screen = Rect(UIParent)
	if not (map and screen) then
		return nil
	end
	local outer = { l = map.l, b = map.b, r = map.r, t = map.t }
	-- the painted frame and the header stand past the map itself
	local frames = { panel and panel.OuterFrame and panel:OuterFrame() or nil, MinimapCluster }
	for i = 1, 2 do
		local r = frames[i] and Safe.Call(frames[i], "IsShown") and Rect(frames[i])
		if r then
			outer.t = math.max(outer.t, r.t)
			if i == 1 then
				outer.l, outer.r = math.min(outer.l, r.l), math.max(outer.r, r.r)
			end
		end
	end
	return { map = map, outer = outer, w = screen.r, h = screen.t }
end

function R.Soon()
	if R.due then
		return
	end
	R.due = true
	C_Timer.After(0, function()
		R.due = false
		R.Apply()
	end)
end

local function Cursor()
	return GetCursorPosition()   -- screen pixels, as Safe.ScreenRect answers
end

function R.Drop(button)
	R.dragged = nil
	local s = Services()
	local db = s and s.db
	if db and R.Active() then
		local x, y = Cursor()
		local index = R.Nearest(R.slots, x, y)
		local name = R.hooked[button]
		if index and name then
			db.addonOrder = db.addonOrder or {}
			R.Move(R.names, db.addonOrder, name, index)
		end
	end
	R.Soon()
end

local function IsHeld(button)
	return IsMouseButtonDown and IsMouseButtonDown("LeftButton")
		and (R.pressed == button or Safe.Call(button, "IsMouseOver"))
end

-- a drag whose scripts were replaced since we hooked them (LibDBIcon's lock
-- and unlock): followed until the button is let go
local function TrackDrag(button)
	if R.dragged ~= button then
		return
	end
	if IsMouseButtonDown and IsMouseButtonDown("LeftButton") then
		C_Timer.After(0.1, function() TrackDrag(button) end)
		return
	end
	R.Drop(button)
end

local function Moved(button)
	if R.placing or R.dragged == button or not R.Active() then
		return
	end
	if IsHeld(button) then
		R.dragged = button
		TrackDrag(button)
		return
	end
	R.Soon()
end

local function Hook(button, name)
	if R.hooked[button] then
		R.hooked[button] = name
		return
	end
	R.hooked[button] = name
	for _, method in ipairs({ "Show", "Hide", "SetShown" }) do
		if type(button[method]) == "function" then
			Perf.hooksecurefunc(button, method, function() if R.Active() then R.Soon() end end)
		end
	end
	Perf.hooksecurefunc(button, "SetPoint", Moved)
	if button.HookScript then
		-- (LibDBIcon's Refresh, Lock and Unlock replace the drag scripts and
		-- with them our hooks; the press is still heard)
		Perf.HookScript(button, "OnMouseDown", function(self) R.pressed = self end)
		if button.RegisterForDrag and button.GetScript and not button:GetScript("OnDragStart") then
			button:RegisterForDrag("LeftButton")
		end
		Perf.HookScript(button, "OnDragStart", function(self) R.dragged = self end)
		Perf.HookScript(button, "OnDragStop", function(self)
			if R.dragged == self then
				R.Drop(self)
			end
		end)
	end
end

local function Place(button, slot, cx, cy, scale)
	local x, y = (slot.x - cx) / scale, (slot.y - cy) / scale
	local p, rel, rp, ox, oy = button:GetPoint(1)
	if not R.placed[button] then
		R.placed[button] = { p, rel, rp, ox, oy }
	end
	R.wrote[button] = { x, y }
	if p == "CENTER" and rel == Minimap and rp == "CENTER" and math.abs(ox - x) < 0.5 and math.abs(oy - y) < 0.5 then
		return
	end
	R.placing = true
	button:ClearAllPoints()
	button:SetPoint("CENTER", Minimap, "CENTER", x, y)
	R.placing = false
end

-- every button given back the point it had when we first moved it
function R.Release()
	if not next(R.placed) then
		return
	end
	if InCombatLockdown() then
		MelloUI.Schedule:WhenOutOfCombat(R.Apply, "Services: the addons' buttons round the map")
		return
	end
	R.placing = true
	for button, at in pairs(R.placed) do
		-- one another addon has taken since (a button bag) is left with it
		local mine = R.wrote[button]
		local p, rel, _, x, y = button:GetPoint(1)
		if mine and p == "CENTER" and rel == Minimap and math.abs(x - mine[1]) < 0.5 and math.abs(y - mine[2]) < 0.5 then
			button:ClearAllPoints()
			button:SetPoint(at[1], at[2], at[3], at[4], at[5])
		end
		R.placed[button] = nil
	end
	R.placing = false
end

function R.Apply()
	if not R.Active() then
		R.Release()
		return
	end
	if InCombatLockdown() then
		MelloUI.Schedule:WhenOutOfCombat(R.Apply, "Services: the addons' buttons round the map")
		return
	end
	local s = Services()
	local found, present = {}, {}
	local size = 0
	s:EachAddonButton(function(button, name)
		if type(name) ~= "string" then
			return
		end
		Hook(button, name)   -- (a hidden one too: its Show is heard)
		if not found[name] and Standing(button) then
			found[name] = button
			present[#present + 1] = name
			local w, h = Num(Safe.Call(button, "GetWidth")), Num(Safe.Call(button, "GetHeight"))
			local es = Num(Safe.Call(button, "GetEffectiveScale")) or 1
			size = math.max(size, math.max(w or R.SIZE, h or R.SIZE) * es)
		end
	end)
	local db = s.db
	db.addonOrder = db.addonOrder or {}
	local names = R.Order(present, db.addonOrder)
	local box = R.Box()
	local cx, cy = Minimap:GetCenter()
	local ms = Num(Safe.Call(Minimap, "GetEffectiveScale"))
	if not (box and cx and cy and ms) then
		return
	end
	cx, cy = cx * ms, cy * ms
	local ui = Num(Safe.Call(UIParent, "GetEffectiveScale")) or 1
	R.names = names
	R.slots = R.Layout(box, #names, size, R.GAP * ui)
	for i, name in ipairs(names) do
		local button = found[name]
		if button ~= R.dragged then
			Place(button, R.slots[i], cx, cy, Num(Safe.Call(button, "GetEffectiveScale")) or 1)
		end
	end
end

-- the panel moved, resized or rescaled (MinimapPanel's one 'column' notice)
MelloUI:On("column", Perf.Shared("'column' on the bus: the addons' buttons", function()
	if R.Active() then
		R.Soon()
	end
end))
