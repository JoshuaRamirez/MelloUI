--------------------------------------------------------------------------------
-- MelloUI - Map pins on a cropped minimap
--
-- MinimapPanel shows a square canvas cropped to Width x Height. Pin libraries
-- (HereBeDragons-Pins and its renamed copies) read the canvas, so a pin in a
-- cropped strip was drawn over the zone header or the Services row. Each such
-- pin is made invisible while it is past the shown part (alpha only; its
-- addon's own alpha is kept and given back), and one its addon keeps on the
-- edge (floatOnEdge) is moved to the shown edge instead. Nothing is done
-- while the whole canvas shows.
--------------------------------------------------------------------------------

local _, ns = ...
local MelloUI = ns.MelloUI
local Perf = MelloUI.Perf:Scope("MinimapPanel")
local C_Timer = Perf.C_Timer
local Safe = MelloUI.Safe
local Num = Safe.Number

local P = {
	hooked = setmetatable({}, { __mode = "k" }),   -- [pin] = its library's data table
	alpha = setmetatable({}, { __mode = "k" }),    -- [pin] = its own alpha, while hidden
	mouse = setmetatable({}, { __mode = "k" }),    -- [pin] = true: its mouse taken while hidden
	libs = setmetatable({}, { __mode = "k" }),     -- [library] = true: its adds watched
}
MelloUI.MinimapPins = P

-- half the shown part, in the Minimap's units; nil while the canvas is whole
local function Half()
	local panel = MelloUI:GetModule("MinimapPanel")
	local shown = panel and panel.MapFrame and panel:MapFrame()
	if not shown or shown == Minimap then
		return nil
	end
	local cw, ch = Num(Minimap:GetWidth()), Num(Minimap:GetHeight())
	local sw, sh = Num(shown:GetWidth()), Num(shown:GetHeight())
	if not (cw and ch and sw and sh) or (cw - sw < 1 and ch - sh < 1) then
		return nil
	end
	return sw / 2, sh / 2
end

local function SetAlpha(pin, a)
	P.writing = true
	pin:SetAlpha(a)
	P.writing = false
end

local function Show(pin)
	local a = P.alpha[pin]
	if a then
		P.alpha[pin] = nil
		SetAlpha(pin, a)
		if P.mouse[pin] then
			P.mouse[pin] = nil
			pin:EnableMouse(true)
		end
	end
end

function P.Fit(pin)
	if P.writing then
		return
	end
	local hw, hh = Half()
	local p, rel, rp, x, y = Safe.Call(pin, "GetPoint", 1)
	x, y = Num(x), Num(y)
	if not (hw and p == "CENTER" and rp == "CENTER" and rel == Minimap and x and y) then
		Show(pin)
		return
	end
	local s = Num(Safe.Call(pin, "GetScale")) or 1
	local rx = math.max(0, hw - (Num(Safe.Call(pin, "GetWidth")) or 0) * s / 2)
	local ry = math.max(0, hh - (Num(Safe.Call(pin, "GetHeight")) or 0) * s / 2)
	if math.abs(x * s) <= rx + 0.5 and math.abs(y * s) <= ry + 0.5 then
		Show(pin)
		return
	end
	local data = P.hooked[pin]
	if type(data) == "table" and data.floatOnEdge then
		Show(pin)
		P.writing = true
		pin:SetPoint("CENTER", Minimap, "CENTER", math.max(-rx, math.min(x * s, rx)) / s,
			math.max(-ry, math.min(y * s, ry)) / s)
		P.writing = false
	elseif not P.alpha[pin] then
		P.alpha[pin] = Num(Safe.Call(pin, "GetAlpha")) or 1
		SetAlpha(pin, 0)
		-- (unseen, it must not take the pointer from the row under it)
		if Safe.Call(pin, "IsMouseEnabled") then
			P.mouse[pin] = true
			pin:EnableMouse(false)
		end
	end
end

local function Hook(pin, data)
	local new = P.hooked[pin] == nil
	P.hooked[pin] = data or true
	if new then
		Perf.hooksecurefunc(pin, "SetPoint", P.Fit)
		Perf.hooksecurefunc(pin, "SetAlpha", function(self, a)
			if not P.writing and P.alpha[self] then
				P.alpha[self] = Num(a) or P.alpha[self]   -- (its addon's, given back later)
				SetAlpha(self, 0)
			end
		end)
	end
end

function P.Soon()
	if P.due then
		return
	end
	P.due = true
	C_Timer.After(0, function()
		P.due = false
		P.Scan()
	end)
end

-- every pin library loaded: LibStub's HereBeDragons-Pins and its renamed
-- copies, and Questie's own (a Questie module, not in LibStub)
local function Libraries()
	local out = {}
	local LS = rawget(_G, "LibStub")
	if type(LS) == "table" and type(LS.libs) == "table" then
		for name, lib in pairs(LS.libs) do
			if type(name) == "string" and name:match("^HereBeDragons.*Pins") and type(lib) == "table" then
				out[#out + 1] = lib
			end
		end
	end
	local loader = rawget(_G, "QuestieLoader")
	if type(loader) == "table" and type(loader.ImportModule) == "function" then
		local ok, lib = pcall(loader.ImportModule, loader, "HBDPins")
		if ok and type(lib) == "table" then
			out[#out + 1] = lib
		end
	end
	return out
end

-- true for a frame one of them holds as a minimap pin
function P.IsPin(f)
	for _, lib in ipairs(Libraries()) do
		if type(lib.minimapPins) == "table" and lib.minimapPins[f] then
			return true
		end
	end
	return false
end

-- their pins watched and fitted, their adds heard
function P.Scan()
	for _, lib in ipairs(Libraries()) do
		if not P.libs[lib] then
			P.libs[lib] = true
			for _, method in ipairs({ "AddMinimapIconMap", "AddMinimapIconWorld" }) do
				if type(lib[method]) == "function" then
					Perf.hooksecurefunc(lib, method, P.Soon)
				end
			end
		end
		for pin, data in pairs(type(lib.minimapPins) == "table" and lib.minimapPins or {}) do
			if type(pin) == "table" and pin.SetAlpha and not Safe.Call(pin, "IsProtected") then
				Hook(pin, data)
				P.Fit(pin)
			end
		end
	end
end

MelloUI:On("column", Perf.Shared("'column' on the bus: map pins", function()
	P.Soon()
end))

local events = CreateFrame("Frame")
Perf.SetScript(events, "OnEvent", function()
	P.Soon()
	C_Timer.After(5, P.Soon)   -- (libraries and pins made on a timer after the login)
end)
events:RegisterEvent("PLAYER_ENTERING_WORLD")
