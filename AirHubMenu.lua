--!nonstrict
--[[
	Sanny hook — Blox Fruits Farm + UI build
	Owner: sahabartosh07-cpu
	Co-owner: jonnypups

	Industrial purple/black menu. The Farm tab is functional for Blox Fruits:
	Auto TP (quest mobs), Auto Quest, Auto Chest, Auto Fruit (with red
	NO FRUITS + 1s siren), Kill Aura and AUTO FARM ULTIMA. Teleport and
	Custom Skins (Tung Morph) tabs are included. All other tabs are inert UI
	previews and contain no gameplay logic.

	Toggle menu: PageUp
	Unload:      getgenv().SannyHook.Destroy()
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")

local okVU, VirtualUser = pcall(function()
	return game:GetService("VirtualUser")
end)
if not okVU then
	VirtualUser = nil
end

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

local VERSION = "2027.01.07-hook"

--// Environment

local env = _G
do
	local ok, g = pcall(function()
		return getgenv and getgenv()
	end)
	if ok and type(g) == "table" then
		env = g
	end
end

if type(env.SannyHook) == "table" and type(env.SannyHook.Destroy) == "function" then
	pcall(env.SannyHook.Destroy)
elseif type(env.SannyProject) == "table" and type(env.SannyProject.Destroy) == "function" then
	pcall(env.SannyProject.Destroy)
elseif type(env.AirHubUI) == "table" and type(env.AirHubUI.Destroy) == "function" then
	pcall(env.AirHubUI.Destroy)
end

print("[SannyHook] build " .. VERSION .. " loaded (Blox Fruits Farm)")

--// Theme (violet / graphite — high contrast so nothing looks black)

local Theme = {
	Black = Color3.fromRGB(12, 11, 20),
	Window = Color3.fromRGB(20, 17, 34),
	WindowTop = Color3.fromRGB(34, 27, 60),
	Panel = Color3.fromRGB(28, 24, 46),
	PanelAlt = Color3.fromRGB(38, 32, 60),
	HeaderA = Color3.fromRGB(52, 36, 92),
	HeaderB = Color3.fromRGB(24, 20, 40),
	Element = Color3.fromRGB(22, 19, 36),
	ElementHover = Color3.fromRGB(46, 36, 74),
	PopupBg = Color3.fromRGB(30, 26, 48),

	Border = Color3.fromRGB(94, 70, 150),
	BorderSoft = Color3.fromRGB(58, 48, 88),

	Accent = Color3.fromRGB(158, 104, 255),
	AccentBright = Color3.fromRGB(214, 194, 255),
	AccentDim = Color3.fromRGB(108, 72, 196),
	AccentDark = Color3.fromRGB(58, 38, 108),
	Glow = Color3.fromRGB(134, 84, 255),

	Text = Color3.fromRGB(246, 243, 255),
	TextSoft = Color3.fromRGB(204, 198, 226),
	TextDim = Color3.fromRGB(146, 138, 174),
	TextMuted = Color3.fromRGB(106, 98, 134),

	White = Color3.fromRGB(255, 255, 255),
	Danger = Color3.fromRGB(255, 82, 112),
}

--// Layout

local WIN_W, WIN_H = 940, 660
local TOP_H = 96
local SIDE_W = 200
local PAGE_PAD = 16
local COL_GAP = 14
local CONTENT_W = WIN_W - SIDE_W
local CONTENT_H = WIN_H - TOP_H
local COL_W = math.floor((CONTENT_W - PAGE_PAD * 2 - COL_GAP) / 2)

--// Helpers

local connections = {}

local function connect(signal, fn)
	local conn = signal:Connect(fn)
	table.insert(connections, conn)
	return conn
end

local function create(className, props, children)
	local inst = Instance.new(className)
	for k, v in pairs(props or {}) do
		inst[k] = v
	end
	for _, child in ipairs(children or {}) do
		child.Parent = inst
	end
	return inst
end

local function corner(parent, radius)
	return create("UICorner", { CornerRadius = UDim.new(0, radius or 2), Parent = parent })
end

local function stroke(parent, color, thickness, transparency)
	return create("UIStroke", {
		Color = color or Theme.Border,
		Thickness = thickness or 1,
		Transparency = transparency or 0,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Parent = parent,
	})
end

local function makeLabel(parent, text, pos, size, opts)
	local props = {
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Text = text or "",
		Font = Enum.Font.Gotham,
		TextColor3 = Theme.Text,
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
		RichText = false,
		Position = pos,
		Size = size,
		ZIndex = 2,
		Parent = parent,
	}
	for k, v in pairs(opts or {}) do
		props[k] = v
	end
	return create("TextLabel", props)
end

--// State / registries

local State = {}
local Setters = {}
local Defaults = {}
local Actions = {}
local StatusLabels = {}
local headerStatusLabel = nil
local fruitBarLabel = nil

local activeSlider = nil
local visible = true
local forceCursor = true
local dragging = false
local dragStart = Vector2.zero
local dragStartCenter = Vector2.zero
local destroyed = false

-- Forward declarations (assigned later, referenced by callbacks)
local scheduleSave
local closePopup
local beginPopup
local selectTab
local setVisible

--// Config persistence (UI settings only; needs executor file API)

local CONFIG_FILE = "SannyHook_config.txt"
local hasFileApi = (type(writefile) == "function" and type(readfile) == "function")

local function isColorValue(v)
	return typeof(v) == "Color3" or (type(v) == "table" and v.R ~= nil and v.G ~= nil and v.B ~= nil)
end

local function escapeString(s)
	return (tostring(s):gsub("\\", "\\\\"):gsub("\n", "\\n"):gsub("\r", "\\r"))
end

local function unescapeString(s)
	return (tostring(s):gsub("\\(.)", function(c)
		if c == "n" then
			return "\n"
		elseif c == "r" then
			return "\r"
		elseif c == "\\" then
			return "\\"
		end
		return c
	end))
end

local function serializeValue(v)
	local t = type(v)
	if t == "boolean" then
		return v and "b:1" or "b:0"
	elseif t == "number" then
		return "n:" .. string.format("%.17g", v)
	elseif t == "string" then
		return "s:" .. escapeString(v)
	elseif isColorValue(v) then
		return string.format("c:%d,%d,%d", math.floor(v.R * 255 + 0.5), math.floor(v.G * 255 + 0.5), math.floor(v.B * 255 + 0.5))
	end
	return nil
end

local function deserializeValue(s)
	local tag = string.sub(s, 1, 2)
	local rest = string.sub(s, 3)
	if tag == "b:" then
		return rest == "1"
	elseif tag == "n:" then
		return tonumber(rest)
	elseif tag == "s:" then
		return unescapeString(rest)
	elseif tag == "c:" then
		local r, g, b = string.match(rest, "(%d+),(%d+),(%d+)")
		if r and g and b then
			return Color3.fromRGB(
				math.clamp(tonumber(r) or 0, 0, 255),
				math.clamp(tonumber(g) or 0, 0, 255),
				math.clamp(tonumber(b) or 0, 0, 255)
			)
		end
	end
	return nil
end

local function saveConfig()
	if not hasFileApi then
		return
	end
	local lines = {}
	for id, value in pairs(State) do
		local encoded = serializeValue(value)
		if encoded then
			lines[#lines + 1] = tostring(id) .. "=" .. encoded
		end
	end
	table.sort(lines)
	pcall(writefile, CONFIG_FILE, table.concat(lines, "\n"))
end

local saveScheduled = false
scheduleSave = function()
	if not hasFileApi or saveScheduled then
		return
	end
	saveScheduled = true
	task.delay(0.4, function()
		saveScheduled = false
		saveConfig()
	end)
end

local function loadConfig()
	if not hasFileApi then
		return false
	end
	local ok, data = pcall(readfile, CONFIG_FILE)
	if not ok or type(data) ~= "string" or data == "" then
		return false
	end
	local loaded = false
	for line in string.gmatch(data, "[^\r\n]+") do
		local id, encoded = string.match(line, "^([^=]+)=(.+)$")
		if id and encoded then
			local value = deserializeValue(encoded)
			if value ~= nil then
				local setter = Setters[id]
				if setter then
					setter(value)
					loaded = true
				elseif State[id] ~= nil then
					State[id] = value
					loaded = true
				end
			end
		end
	end
	return loaded
end

--// ScreenGui

local gui = create("ScreenGui", {
	Name = "SannyHookUI",
	IgnoreGuiInset = true,
	ResetOnSpawn = false,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	DisplayOrder = 100,
	Parent = PlayerGui,
})

local overlay = create("Frame", {
	Name = "Overlay",
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Size = UDim2.fromScale(1, 1),
	Position = UDim2.fromOffset(0, 0),
	ZIndex = 200,
	Parent = gui,
})

local root = create("Frame", {
	Name = "Window",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(WIN_W, WIN_H),
	BackgroundColor3 = Theme.Window,
	BackgroundTransparency = 0,
	BorderSizePixel = 0,
	ZIndex = 1,
	Parent = gui,
})
corner(root, 10)
stroke(root, Theme.AccentDim, 1, 0.05)
create("UIGradient", {
	Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Theme.WindowTop),
		ColorSequenceKeypoint.new(0.45, Theme.Window),
		ColorSequenceKeypoint.new(1, Theme.Black),
	}),
	Rotation = 90,
	Parent = root,
})

local scaleObj = create("UIScale", { Scale = 1, Parent = root })

--// Farm notification overlay (independent from the menu window)

local noFruitsBanner = create("Frame", {
	Name = "NoFruitsBanner",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.new(0.5, 0, 0.17, 0),
	Size = UDim2.fromOffset(420, 82),
	BackgroundColor3 = Theme.Black,
	BackgroundTransparency = 0.18,
	BorderSizePixel = 0,
	Visible = false,
	ZIndex = 300,
	Parent = gui,
})
corner(noFruitsBanner, 12)
stroke(noFruitsBanner, Theme.Danger, 2)

create("TextLabel", {
	Name = "NoFruitsLabel",
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Size = UDim2.fromScale(1, 1),
	Text = "NO FRUITS",
	Font = Enum.Font.GothamBlack,
	TextSize = 38,
	TextColor3 = Theme.Danger,
	TextStrokeColor3 = Theme.Black,
	TextStrokeTransparency = 0,
	TextXAlignment = Enum.TextXAlignment.Center,
	TextYAlignment = Enum.TextYAlignment.Center,
	ZIndex = 301,
	Parent = noFruitsBanner,
})

local sirenSound = create("Sound", {
	Name = "NoFruitsSiren",
	Volume = 2,
	Looped = false,
	PlayOnRemove = false,
	Parent = gui,
})

local blissSound = create("Sound", {
	Name = "UltimaBliss",
	Volume = 2,
	Looped = false,
	PlayOnRemove = false,
	Parent = gui,
})

local tungSound = create("Sound", {
	Name = "TungSahurSound",
	Volume = 2,
	Looped = false,
	PlayOnRemove = false,
	Parent = gui,
})

--// Popups (dropdowns / color pickers are rendered above the window)

local popupFrame = nil
local clickCatcher = nil
local popupCleanup = nil
local openPopupId = nil

closePopup = function()
	if popupCleanup then
		local fn = popupCleanup
		popupCleanup = nil
		pcall(fn)
	end
	openPopupId = nil
	activeSlider = nil
	if popupFrame then
		popupFrame:Destroy()
		popupFrame = nil
	end
	if clickCatcher then
		clickCatcher:Destroy()
		clickCatcher = nil
	end
end

beginPopup = function(id)
	closePopup()
	openPopupId = id
	clickCatcher = create("TextButton", {
		Name = "ClickCatcher",
		Text = "",
		AutoButtonColor = false,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.fromScale(1, 1),
		ZIndex = 1,
		Active = true,
		Parent = overlay,
	})
	clickCatcher.Activated:Connect(closePopup)
end

--// Control builders

local function noteHeight(text)
	local lines = 0
	for part in string.gmatch(tostring(text) .. "\n", "([^\n]*)\n") do
		lines = lines + math.max(1, math.ceil(#part / 42))
	end
	return math.max(24, lines * 15 + 8)
end

local function controlHeight(spec)
	local t = spec.type
	if t == "toggle" then
		return 34
	elseif t == "slider" then
		return 46
	elseif t == "dropdown" or t == "colorpicker" or t == "textbox" or t == "button" then
		return 36
	elseif t == "status" then
		return 64
	elseif t == "note" then
		return noteHeight(spec.label)
	end
	return 30
end

local function buildToggle(parent, spec, y)
	local row = create("Frame", {
		Name = "Toggle_" .. tostring(spec.id),
		BackgroundColor3 = Theme.PanelAlt,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(10, y),
		Size = UDim2.new(1, -20, 0, 34),
		ZIndex = 2,
		Parent = parent,
	})
	makeLabel(row, spec.label, UDim2.fromOffset(0, 0), UDim2.new(1, -96, 1, 0), {
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 3,
	})
	local stateLbl = makeLabel(row, "OFF", UDim2.new(1, -98, 0, 0), UDim2.fromOffset(38, 34), {
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = Theme.TextDim,
		TextSize = 10,
		Font = Enum.Font.RobotoMono,
		ZIndex = 3,
	})
	local track = create("Frame", {
		Name = "Track",
		BackgroundColor3 = Theme.Black,
		BorderSizePixel = 0,
		Position = UDim2.new(1, -52, 0.5, -11),
		Size = UDim2.fromOffset(52, 22),
		ZIndex = 4,
		Parent = row,
	})
	corner(track, 11)
	local trackStroke = stroke(track, Theme.Border, 1)
	local fill = create("Frame", {
		Name = "Fill",
		BackgroundColor3 = Theme.Accent,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(1, 1),
		Size = UDim2.fromOffset(0, 20),
		ZIndex = 5,
		Parent = track,
	})
	corner(fill, 10)
	create("UIGradient", {
		Color = ColorSequence.new(Theme.Accent, Theme.AccentBright),
		Rotation = 0,
		Parent = fill,
	})
	local knob = create("Frame", {
		Name = "Knob",
		BackgroundColor3 = Theme.TextSoft,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 3, 0.5, 0),
		Size = UDim2.fromOffset(16, 16),
		ZIndex = 6,
		Parent = track,
	})
	corner(knob, 8)
	stroke(knob, Theme.Black, 1, 0.6)
	local hit = create("TextButton", {
		Name = "Hit",
		Text = "",
		AutoButtonColor = false,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.fromScale(1, 1),
		ZIndex = 10,
		Parent = row,
	})

	local current = spec.default == true
	local function apply(v)
		current = v == true
		State[spec.id] = current
		if spec.id == "crosshair.mouseCursor" then
			forceCursor = current
		end
		fill.Size = UDim2.fromOffset(current and 50 or 0, 20)
		knob.Position = UDim2.new(0, current and 33 or 3, 0.5, 0)
		knob.BackgroundColor3 = current and Theme.White or Theme.TextSoft
		stateLbl.Text = current and "ON" or "OFF"
		stateLbl.TextColor3 = current and Theme.AccentBright or Theme.TextDim
		trackStroke.Color = current and Theme.Accent or Theme.Border
		track.BackgroundColor3 = current and Theme.AccentDark or Theme.Black
	end

	hit.MouseEnter:Connect(function()
		row.BackgroundTransparency = 0.55
	end)
	hit.MouseLeave:Connect(function()
		row.BackgroundTransparency = 1
	end)
	hit.Activated:Connect(function()
		apply(not current)
		scheduleSave()
	end)

	Defaults[spec.id] = spec.default
	Setters[spec.id] = apply
	apply(spec.default)
end

local function buildSlider(parent, spec, y)
	local row = create("Frame", {
		Name = "Slider_" .. tostring(spec.id),
		BackgroundColor3 = Theme.PanelAlt,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(10, y),
		Size = UDim2.new(1, -20, 0, 46),
		ZIndex = 2,
		Parent = parent,
	})
	makeLabel(row, spec.label, UDim2.fromOffset(0, 2), UDim2.new(1, -78, 0, 18), {
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 3,
	})
	local valLbl = makeLabel(row, "", UDim2.new(1, -78, 0, 2), UDim2.fromOffset(78, 18), {
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = Theme.AccentBright,
		TextSize = 11,
		ZIndex = 3,
	})
	local track = create("Frame", {
		Name = "Track",
		BackgroundColor3 = Theme.Black,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, 30),
		Size = UDim2.new(1, 0, 0, 6),
		ZIndex = 4,
		Parent = row,
	})
	corner(track, 3)
	stroke(track, Theme.Border, 1)
	local fill = create("Frame", {
		BackgroundColor3 = Theme.Accent,
		BorderSizePixel = 0,
		Size = UDim2.new(0, 0, 1, 0),
		ZIndex = 5,
		Parent = track,
	})
	corner(fill, 3)
	create("UIGradient", {
		Color = ColorSequence.new(Theme.AccentDim, Theme.AccentBright),
		Rotation = 0,
		Parent = fill,
	})
	local thumb = create("Frame", {
		BackgroundColor3 = Theme.White,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.fromOffset(14, 14),
		ZIndex = 6,
		Parent = track,
	})
	corner(thumb, 7)
	stroke(thumb, Theme.Accent, 2)
	local hit = create("TextButton", {
		Name = "Hit",
		Text = "",
		AutoButtonColor = false,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.fromScale(1, 1),
		ZIndex = 10,
		Parent = row,
	})

	local decimals = spec.decimals or 0
	local mult = 10 ^ decimals
	local function formatValue(v)
		return string.format("%." .. tostring(decimals) .. "f", v)
	end
	local function clampValue(v)
		v = tonumber(v)
		if not v then
			v = spec.default
		end
		return math.clamp(v, spec.min, spec.max)
	end
	local function apply(v)
		v = clampValue(v)
		State[spec.id] = v
		local pct = 0
		if spec.max > spec.min then
			pct = (v - spec.min) / (spec.max - spec.min)
		end
		pct = math.clamp(pct, 0, 1)
		fill.Size = UDim2.new(pct, 0, 1, 0)
		thumb.Position = UDim2.new(pct, 0, 0.5, 0)
		valLbl.Text = formatValue(v)
	end
	local function updateFromX(x)
		local absX = track.AbsolutePosition.X
		local w = track.AbsoluteSize.X
		if w <= 0 then
			return
		end
		local pct = math.clamp((x - absX) / w, 0, 1)
		local raw = spec.min + pct * (spec.max - spec.min)
		local snapped = math.floor(raw * mult + 0.5) / mult
		apply(snapped)
	end

	hit.MouseEnter:Connect(function()
		row.BackgroundTransparency = 0.55
	end)
	hit.MouseLeave:Connect(function()
		row.BackgroundTransparency = 1
	end)
	hit.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			activeSlider = { update = updateFromX }
			updateFromX(input.Position.X)
			scheduleSave()
		end
	end)

	Defaults[spec.id] = spec.default
	Setters[spec.id] = apply
	apply(spec.default)
end

local function buildDropdown(parent, spec, y)
	local row = create("Frame", {
		Name = "Dropdown_" .. tostring(spec.id),
		BackgroundColor3 = Theme.PanelAlt,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(10, y),
		Size = UDim2.new(1, -20, 0, 36),
		ZIndex = 2,
		Parent = parent,
	})
	makeLabel(row, spec.label, UDim2.fromOffset(0, 0), UDim2.new(1, -166, 1, 0), {
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 3,
	})
	local box = create("TextButton", {
		Name = "Box",
		Text = "",
		AutoButtonColor = false,
		BackgroundColor3 = Theme.Element,
		BorderSizePixel = 0,
		Position = UDim2.new(1, -158, 0.5, -13),
		Size = UDim2.fromOffset(158, 26),
		ZIndex = 4,
		Parent = row,
	})
	corner(box, 2)
	local boxStroke = stroke(box, Theme.Border, 1)
	local valueLbl = makeLabel(box, "", UDim2.fromOffset(8, 0), UDim2.new(1, -28, 1, 0), {
		TextSize = 11,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 5,
	})
	makeLabel(box, "▾", UDim2.new(1, -18, 0, 0), UDim2.fromOffset(14, 26), {
		TextSize = 10,
		TextColor3 = Theme.AccentBright,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 5,
	})

	local function resolve(v)
		for _, opt in ipairs(spec.options) do
			if opt == v then
				return opt
			end
		end
		return spec.default or spec.options[1]
	end
	local function apply(v)
		local resolved = resolve(v)
		State[spec.id] = resolved
		valueLbl.Text = tostring(resolved)
	end

	local function openDropdown()
		beginPopup(spec.id)
		local options = spec.options
		local itemH = 26
		local visibleCount = math.min(#options, 8)
		local w = 172
		local h = visibleCount * itemH + 4
		local vp = gui.AbsoluteSize
		local bx, by = box.AbsolutePosition.X, box.AbsolutePosition.Y
		local bw = box.AbsoluteSize.X
		local x = math.clamp(bx + bw - w, 4, math.max(4, vp.X - w - 4))
		local yPos = by + box.AbsoluteSize.Y + 2
		if yPos + h > vp.Y - 4 then
			yPos = by - h - 2
		end
		yPos = math.clamp(yPos, 4, math.max(4, vp.Y - h - 4))

		local popup = create("Frame", {
			Name = "DropdownPopup",
			BackgroundColor3 = Theme.PopupBg,
			BorderSizePixel = 0,
			Position = UDim2.fromOffset(x, yPos),
			Size = UDim2.fromOffset(w, h),
			ZIndex = 2,
			Parent = overlay,
		})
		corner(popup, 2)
		stroke(popup, Theme.AccentDim, 1)
		popupFrame = popup

		local scroll = create("ScrollingFrame", {
			Name = "List",
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Position = UDim2.fromOffset(2, 2),
			Size = UDim2.new(1, -4, 1, -4),
			CanvasSize = UDim2.new(0, 0, 0, #options * itemH),
			ScrollBarThickness = 2,
			ScrollBarImageColor3 = Theme.Accent,
			ScrollingDirection = Enum.ScrollingDirection.Y,
			ElasticBehavior = Enum.ElasticBehavior.Never,
			ZIndex = 3,
			Parent = popup,
		})

		for i, opt in ipairs(options) do
			local selected = State[spec.id] == opt
			local item = create("TextButton", {
				Name = "Option",
				Text = "",
				AutoButtonColor = false,
				BackgroundColor3 = selected and Theme.AccentDark or Theme.PopupBg,
				BackgroundTransparency = selected and 0.15 or 0,
				BorderSizePixel = 0,
				Position = UDim2.fromOffset(0, (i - 1) * itemH),
				Size = UDim2.new(1, 0, 0, itemH),
				ZIndex = 4,
				Parent = scroll,
			})
			makeLabel(item, tostring(opt), UDim2.fromOffset(10, 0), UDim2.new(1, -14, 1, 0), {
				TextSize = 11,
				TextColor3 = selected and Theme.AccentBright or Theme.TextSoft,
				TextTruncate = Enum.TextTruncate.AtEnd,
				ZIndex = 5,
			})
			if selected then
				create("Frame", {
					BackgroundColor3 = Theme.Accent,
					BorderSizePixel = 0,
					Position = UDim2.fromOffset(0, 4),
					Size = UDim2.fromOffset(2, itemH - 8),
					ZIndex = 6,
					Parent = item,
				})
			end
			item.MouseEnter:Connect(function()
				if not selected then
					item.BackgroundColor3 = Theme.ElementHover
				end
			end)
			item.MouseLeave:Connect(function()
				if not selected then
					item.BackgroundColor3 = Theme.PopupBg
				end
			end)
			item.Activated:Connect(function()
				apply(opt)
				closePopup()
				scheduleSave()
			end)
		end
	end

	box.MouseEnter:Connect(function()
		boxStroke.Color = Theme.Accent
		box.BackgroundColor3 = Theme.PanelAlt
	end)
	box.MouseLeave:Connect(function()
		boxStroke.Color = Theme.Border
		box.BackgroundColor3 = Theme.Element
	end)
	box.Activated:Connect(function()
		if openPopupId == spec.id then
			closePopup()
		else
			openDropdown()
		end
	end)

	Defaults[spec.id] = spec.default
	Setters[spec.id] = apply
	apply(spec.default)
end

local PRESET_COLORS = {
	{ 139, 92, 246 }, { 176, 146, 255 }, { 99, 102, 241 }, { 192, 132, 252 }, { 124, 58, 237 }, { 76, 29, 149 },
	{ 255, 255, 255 }, { 208, 206, 218 }, { 150, 148, 166 }, { 88, 86, 102 }, { 38, 36, 48 }, { 0, 0, 0 },
	{ 224, 72, 104 }, { 244, 114, 182 }, { 250, 204, 21 }, { 34, 197, 94 }, { 56, 189, 248 }, { 249, 115, 22 },
}

local function toHex(color)
	return string.format("#%02X%02X%02X", math.floor(color.R * 255 + 0.5), math.floor(color.G * 255 + 0.5), math.floor(color.B * 255 + 0.5))
end

local function luminance(color)
	return color.R * 0.299 + color.G * 0.587 + color.B * 0.114
end

local function buildColorPicker(parent, spec, y)
	local row = create("Frame", {
		Name = "Color_" .. tostring(spec.id),
		BackgroundColor3 = Theme.PanelAlt,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(10, y),
		Size = UDim2.new(1, -20, 0, 36),
		ZIndex = 2,
		Parent = parent,
	})
	makeLabel(row, spec.label, UDim2.fromOffset(0, 0), UDim2.new(1, -112, 1, 0), {
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 3,
	})
	local swatch = create("TextButton", {
		Name = "Swatch",
		Text = "",
		AutoButtonColor = false,
		BackgroundColor3 = spec.default,
		BorderSizePixel = 0,
		Position = UDim2.new(1, -100, 0.5, -12),
		Size = UDim2.fromOffset(100, 24),
		ZIndex = 4,
		Parent = row,
	})
	corner(swatch, 2)
	local swatchStroke = stroke(swatch, Theme.Border, 1)
	local swatchLbl = makeLabel(swatch, "", UDim2.fromScale(0, 0), UDim2.fromScale(1, 1), {
		TextXAlignment = Enum.TextXAlignment.Center,
		TextSize = 10,
		ZIndex = 5,
	})

	local syncPopup = nil
	local function apply(v)
		local color = v
		if typeof(color) ~= "Color3" and type(color) == "table" and color.R ~= nil and color.G ~= nil and color.B ~= nil then
			color = Color3.new(color.R, color.G, color.B)
		end
		if typeof(color) ~= "Color3" then
			color = spec.default
		end
		color = Color3.new(math.clamp(color.R, 0, 1), math.clamp(color.G, 0, 1), math.clamp(color.B, 0, 1))
		State[spec.id] = color
		swatch.BackgroundColor3 = color
		swatchLbl.Text = toHex(color)
		swatchLbl.TextColor3 = luminance(color) > 0.55 and Theme.Black or Theme.Text
		if syncPopup then
			syncPopup(color)
		end
	end

	local function openPopup()
		beginPopup(spec.id)
		local POP_W = 220
		local PAD = 10
		local itemSize, gap = 30, 4
		local rows = 3
		local gridH = rows * itemSize + (rows - 1) * gap
		local channelsH = 3 * 24
		local totalH = PAD + 18 + 8 + gridH + 10 + channelsH + PAD
		local vp = gui.AbsoluteSize
		local sx, sy = swatch.AbsolutePosition.X, swatch.AbsolutePosition.Y
		local x = math.clamp(sx + swatch.AbsoluteSize.X - POP_W, 4, math.max(4, vp.X - POP_W - 4))
		local yPos = sy + swatch.AbsoluteSize.Y + 2
		if yPos + totalH > vp.Y - 4 then
			yPos = sy - totalH - 2
		end
		yPos = math.clamp(yPos, 4, math.max(4, vp.Y - totalH - 4))

		local popup = create("Frame", {
			Name = "ColorPopup",
			BackgroundColor3 = Theme.PopupBg,
			BorderSizePixel = 0,
			Position = UDim2.fromOffset(x, yPos),
			Size = UDim2.fromOffset(POP_W, totalH),
			ZIndex = 2,
			Parent = overlay,
		})
		corner(popup, 2)
		stroke(popup, Theme.AccentDim, 1)
		popupFrame = popup

		local hexLbl = makeLabel(popup, "", UDim2.fromOffset(PAD, PAD), UDim2.new(1, -PAD * 2, 0, 16), {
			TextColor3 = Theme.TextSoft,
			TextSize = 11,
			ZIndex = 4,
		})

		local gridY = PAD + 18 + 8
		for i, rgb in ipairs(PRESET_COLORS) do
			local col = (i - 1) % 6
			local rowI = math.floor((i - 1) / 6)
			local cell = create("TextButton", {
				Name = "Preset",
				Text = "",
				AutoButtonColor = false,
				BackgroundColor3 = Color3.fromRGB(rgb[1], rgb[2], rgb[3]),
				BorderSizePixel = 0,
				Position = UDim2.fromOffset(PAD + col * (itemSize + gap), gridY + rowI * (itemSize + gap)),
				Size = UDim2.fromOffset(itemSize, itemSize),
				ZIndex = 4,
				Parent = popup,
			})
			corner(cell, 2)
			local cellStroke = stroke(cell, Theme.Border, 1)
			cell.MouseEnter:Connect(function()
				cellStroke.Color = Theme.AccentBright
			end)
			cell.MouseLeave:Connect(function()
				cellStroke.Color = Theme.Border
			end)
			cell.Activated:Connect(function()
				apply(Color3.fromRGB(rgb[1], rgb[2], rgb[3]))
				scheduleSave()
			end)
		end

		local channelsY = gridY + gridH + 10
		local channelUpdaters = {}

		local function makeChannel(channel, idx, labelText)
			local ry = channelsY + (idx - 1) * 24
			makeLabel(popup, labelText, UDim2.fromOffset(PAD, ry), UDim2.fromOffset(12, 24), {
				TextColor3 = Theme.TextSoft,
				TextSize = 10,
				ZIndex = 4,
			})
			local trackX = PAD + 16
			local trackW = POP_W - PAD * 2 - 16 - 40
			local track = create("Frame", {
				BackgroundColor3 = Theme.Black,
				BorderSizePixel = 0,
				Position = UDim2.fromOffset(trackX, ry + 9),
				Size = UDim2.fromOffset(trackW, 6),
				ZIndex = 4,
				Parent = popup,
			})
			corner(track, 1)
			stroke(track, Theme.Border, 1)
			local fill = create("Frame", {
				BackgroundColor3 = Theme.Accent,
				BorderSizePixel = 0,
				Size = UDim2.new(0, 0, 1, 0),
				ZIndex = 5,
				Parent = track,
			})
			corner(fill, 1)
			local thumb = create("Frame", {
				BackgroundColor3 = Theme.AccentBright,
				BorderSizePixel = 0,
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.new(0, 0, 0.5, 0),
				Size = UDim2.fromOffset(6, 14),
				ZIndex = 6,
				Parent = track,
			})
			corner(thumb, 1)
			local valLbl = makeLabel(popup, "0", UDim2.fromOffset(POP_W - PAD - 36, ry), UDim2.fromOffset(36, 24), {
				TextXAlignment = Enum.TextXAlignment.Right,
				TextColor3 = Theme.AccentBright,
				TextSize = 10,
				ZIndex = 4,
			})
			local hit = create("TextButton", {
				Name = "ChannelHit",
				Text = "",
				AutoButtonColor = false,
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				Position = UDim2.fromOffset(trackX - 4, ry),
				Size = UDim2.fromOffset(trackW + 8, 24),
				ZIndex = 10,
				Parent = popup,
			})

			local function setFromX(px)
				local absX = track.AbsolutePosition.X
				local w = track.AbsoluteSize.X
				if w <= 0 then
					return
				end
				local pct = math.clamp((px - absX) / w, 0, 1)
				local v = math.floor(pct * 255 + 0.5) / 255
				local cur = State[spec.id]
				local newColor
				if channel == "R" then
					newColor = Color3.new(v, cur.G, cur.B)
				elseif channel == "G" then
					newColor = Color3.new(cur.R, v, cur.B)
				else
					newColor = Color3.new(cur.R, cur.G, v)
				end
				apply(newColor)
			end

			hit.InputBegan:Connect(function(input)
				if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
					activeSlider = { update = setFromX }
					setFromX(input.Position.X)
					scheduleSave()
				end
			end)

			local function sync(color)
				local v = color.B
				if channel == "R" then
					v = color.R
				elseif channel == "G" then
					v = color.G
				end
				fill.Size = UDim2.new(v, 0, 1, 0)
				thumb.Position = UDim2.new(v, 0, 0.5, 0)
				valLbl.Text = tostring(math.floor(v * 255 + 0.5))
			end
			channelUpdaters[#channelUpdaters + 1] = sync
		end

		makeChannel("R", 1, "R")
		makeChannel("G", 2, "G")
		makeChannel("B", 3, "B")

		syncPopup = function(color)
			hexLbl.Text = toHex(color)
			for _, fn in ipairs(channelUpdaters) do
				fn(color)
			end
		end
		popupCleanup = function()
			syncPopup = nil
			activeSlider = nil
		end
		apply(State[spec.id])
	end

	swatch.MouseEnter:Connect(function()
		swatchStroke.Color = Theme.Accent
	end)
	swatch.MouseLeave:Connect(function()
		swatchStroke.Color = Theme.Border
	end)
	swatch.Activated:Connect(function()
		if openPopupId == spec.id then
			closePopup()
		else
			openPopup()
		end
	end)

	Defaults[spec.id] = spec.default
	Setters[spec.id] = apply
	apply(spec.default)
end

local function buildTextbox(parent, spec, y)
	local row = create("Frame", {
		Name = "Textbox_" .. tostring(spec.id),
		BackgroundColor3 = Theme.PanelAlt,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(10, y),
		Size = UDim2.new(1, -20, 0, 36),
		ZIndex = 2,
		Parent = parent,
	})
	makeLabel(row, spec.label, UDim2.fromOffset(0, 0), UDim2.new(1, -166, 1, 0), {
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 3,
	})
	local box = create("Frame", {
		Name = "Box",
		BackgroundColor3 = Theme.Element,
		BorderSizePixel = 0,
		Position = UDim2.new(1, -158, 0.5, -13),
		Size = UDim2.fromOffset(158, 26),
		ZIndex = 4,
		Parent = row,
	})
	corner(box, 2)
	local boxStroke = stroke(box, Theme.Border, 1)
	local input = create("TextBox", {
		Name = "Input",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(8, 0),
		Size = UDim2.new(1, -16, 1, 0),
		Text = "",
		PlaceholderText = "...",
		PlaceholderColor3 = Theme.TextMuted,
		ClearTextOnFocus = false,
		Font = Enum.Font.RobotoMono,
		TextSize = 11,
		TextColor3 = Theme.Text,
		TextXAlignment = Enum.TextXAlignment.Right,
		TextYAlignment = Enum.TextYAlignment.Center,
		ZIndex = 5,
		Parent = box,
	})

	local function apply(v)
		local text = tostring(v == nil and "" or v)
		State[spec.id] = text
		input.Text = text
	end

	input.Focused:Connect(function()
		boxStroke.Color = Theme.Accent
		box.BackgroundColor3 = Theme.PanelAlt
	end)
	input.FocusLost:Connect(function()
		boxStroke.Color = Theme.Border
		box.BackgroundColor3 = Theme.Element
		apply(input.Text)
		scheduleSave()
	end)

	Defaults[spec.id] = spec.default
	Setters[spec.id] = apply
	apply(spec.default)
end

local function buildButton(parent, spec, y)
	local btn = create("TextButton", {
		Name = "Button_" .. tostring(spec.id),
		Text = "",
		AutoButtonColor = false,
		BackgroundColor3 = Theme.Element,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(10, y + 2),
		Size = UDim2.new(1, -20, 0, 32),
		ZIndex = 2,
		Parent = parent,
	})
	corner(btn, 6)
	local btnStroke = stroke(btn, Theme.AccentDim, 1, 0.15)
	local btnGrad = create("UIGradient", {
		Color = ColorSequence.new(Color3.fromRGB(34, 26, 58), Color3.fromRGB(18, 15, 30)),
		Rotation = 90,
		Parent = btn,
	})
	local lbl = makeLabel(btn, string.upper(spec.label), UDim2.fromScale(0, 0), UDim2.fromScale(1, 1), {
		TextXAlignment = Enum.TextXAlignment.Center,
		TextSize = 11,
		Font = Enum.Font.GothamSemibold,
		ZIndex = 3,
	})
	btn.MouseEnter:Connect(function()
		btnGrad.Color = ColorSequence.new(Color3.fromRGB(88, 54, 170), Color3.fromRGB(42, 28, 82))
		btnStroke.Color = Theme.Accent
		lbl.TextColor3 = Theme.AccentBright
	end)
	btn.MouseLeave:Connect(function()
		btnGrad.Color = ColorSequence.new(Color3.fromRGB(34, 26, 58), Color3.fromRGB(18, 15, 30))
		btnStroke.Color = Theme.AccentDim
		lbl.TextColor3 = Theme.Text
	end)
	btn.Activated:Connect(function()
		local fn = Actions[spec.action]
		if fn then
			fn()
		end
	end)
end

local function buildNote(parent, spec, y)
	local h = noteHeight(spec.label)
	makeLabel(parent, spec.label, UDim2.fromOffset(10, y + 1), UDim2.new(1, -20, 0, h - 2), {
		TextWrapped = true,
		TextSize = 10,
		TextColor3 = Theme.TextDim,
		TextYAlignment = Enum.TextYAlignment.Top,
		ZIndex = 2,
	})
end

local function buildStatus(parent, spec, y)
	local row = create("Frame", {
		Name = "Status_" .. tostring(spec.id),
		BackgroundColor3 = Theme.Element,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(10, y),
		Size = UDim2.new(1, -20, 0, 60),
		ZIndex = 2,
		Parent = parent,
	})
	corner(row, 6)
	stroke(row, Theme.BorderSoft, 1)
	makeLabel(row, string.upper(spec.label), UDim2.fromOffset(10, 6), UDim2.new(1, -20, 0, 14), {
		TextSize = 9,
		TextColor3 = Theme.TextMuted,
		ZIndex = 3,
	})
	local valueLbl = makeLabel(row, spec.default or "-", UDim2.fromOffset(10, 22), UDim2.new(1, -20, 0, 32), {
		TextSize = 11,
		TextColor3 = Theme.AccentBright,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		ZIndex = 3,
	})
	StatusLabels[spec.id] = valueLbl
end

local builders = {
	toggle = buildToggle,
	slider = buildSlider,
	dropdown = buildDropdown,
	colorpicker = buildColorPicker,
	textbox = buildTextbox,
	button = buildButton,
	status = buildStatus,
	note = buildNote,
}

--// Menu definition (Farm is functional; other tabs are inert previews)

local LOCK_PARTS = {
	"Head", "HumanoidRootPart", "Torso", "Left Arm", "Right Arm", "Left Leg", "Right Leg",
	"LeftHand", "RightHand", "LeftLowerArm", "RightLowerArm", "LeftUpperArm", "RightUpperArm",
	"LeftFoot", "LeftLowerLeg", "UpperTorso", "LeftUpperLeg", "RightFoot", "RightLowerLeg",
	"LowerTorso", "RightUpperLeg",
}
local FONTS = { "UI", "System", "Plex", "Monospace" }
local TRACER_TYPES = { "Bottom", "Center", "Mouse" }

local function Toggle(id, label, default)
	return { type = "toggle", id = id, label = label, default = default }
end
local function Slider(id, label, min, max, default, decimals)
	return { type = "slider", id = id, label = label, min = min, max = max, default = default, decimals = decimals or 0 }
end
local function Dropdown(id, label, options, default)
	return { type = "dropdown", id = id, label = label, options = options, default = default }
end
local function ColorPicker(id, label, r, g, b)
	return { type = "colorpicker", id = id, label = label, default = Color3.fromRGB(r, g, b) }
end
local function Textbox(id, label, default)
	return { type = "textbox", id = id, label = label, default = default }
end
local function Button(id, label, action)
	return { type = "button", id = id, label = label, action = action }
end
local function Note(label)
	return { type = "note", label = label }
end
local function Status(id, label, default)
	return { type = "status", id = id, label = label, default = default }
end

--// Blox Fruits quest database (Sea 1 / Sea 2 / Sea 3)

local function Q(sea, level, id, tier, mob, x, y, z)
	return { sea = sea, level = level, id = id, tier = tier, mob = mob, x = x, y = y, z = z, label = mob .. " [Lv. " .. level .. "]" }
end

local QUESTS = {
	-- Sea 1
	Q(1, 1, "BanditQuest1", 1, "Bandit", 1059, 16, 1546),
	Q(1, 10, "JungleQuest", 1, "Monkey", -1598, 37, 153),
	Q(1, 15, "JungleQuest", 2, "Gorilla", -1598, 37, 153),
	Q(1, 30, "BuggyQuest1", 1, "Pirate", -1141, 5, 3831),
	Q(1, 40, "BuggyQuest1", 2, "Brute", -1141, 5, 3831),
	Q(1, 60, "DesertQuest", 1, "Desert Bandit", 894, 6, 4392),
	Q(1, 75, "DesertQuest", 2, "Desert Officer", 894, 6, 4392),
	Q(1, 90, "SnowQuest", 1, "Snow Bandit", 1389, 88, -1298),
	Q(1, 100, "SnowQuest", 2, "Snowman", 1389, 88, -1298),
	Q(1, 120, "MarineQuest2", 1, "Chief Petty Officer", -5039, 27, 4324),
	Q(1, 150, "SkyQuest", 1, "Sky Bandit", -4839, 717, -2619),
	Q(1, 175, "SkyQuest", 2, "Dark Master", -4839, 717, -2619),
	Q(1, 190, "PrisonerQuest", 1, "Prisoner", 5308, 2, 475),
	Q(1, 210, "PrisonerQuest", 2, "Dangerous Prisoner", 5308, 2, 475),
	Q(1, 250, "ColosseumQuest", 1, "Toga Warrior", -1580, 7, -2986),
	Q(1, 275, "ColosseumQuest", 2, "Gladiator", -1580, 7, -2986),
	Q(1, 300, "MagmaQuest", 1, "Military Soldier", -5313, 12, 8515),
	Q(1, 325, "MagmaQuest", 2, "Military Spy", -5313, 12, 8515),
	Q(1, 375, "FishmanQuest", 1, "Fishman Warrior", 61122, 18, 1569),
	Q(1, 400, "FishmanQuest", 2, "Fishman Commando", 61122, 18, 1569),
	Q(1, 450, "SkyExp1Quest", 1, "God's Guard", -4721, 843, -1949),
	Q(1, 475, "SkyExp1Quest", 2, "Shanda", -7859, 5544, -381),
	Q(1, 525, "SkyExp2Quest", 1, "Royal Squad", -7906, 5634, -1411),
	Q(1, 550, "SkyExp2Quest", 2, "Royal Soldier", -7906, 5634, -1411),
	Q(1, 625, "FountainQuest", 1, "Galley Pirate", 5259, 37, 4050),
	Q(1, 650, "FountainQuest", 2, "Galley Captain", 5259, 37, 4050),
	-- Sea 2
	Q(2, 700, "Area1Quest", 1, "Raider", -429, 73, 1836),
	Q(2, 725, "Area1Quest", 2, "Mercenary", -429, 73, 1836),
	Q(2, 775, "Area2Quest", 1, "Swan Pirate", 638, 73, 918),
	Q(2, 800, "Area2Quest", 2, "Factory Staff", 638, 73, 918),
	Q(2, 875, "MarineQuest3", 1, "Marine Lieutenant", -2440, 73, -3216),
	Q(2, 900, "MarineQuest3", 2, "Marine Captain", -2440, 73, -3216),
	Q(2, 950, "ZombieQuest", 1, "Zombie", -5497, 48, -795),
	Q(2, 975, "ZombieQuest", 2, "Vampire", -5497, 48, -795),
	Q(2, 1000, "SnowMountainQuest", 1, "Snow Trooper", 609, 401, -5372),
	Q(2, 1050, "SnowMountainQuest", 2, "Winter Warrior", 609, 401, -5372),
	Q(2, 1100, "IceSideQuest", 1, "Lab Subordinate", -6064, 16, -4902),
	Q(2, 1125, "IceSideQuest", 2, "Horned Warrior", -6064, 16, -4902),
	Q(2, 1175, "FireSideQuest", 1, "Magma Ninja", -5428, 16, -5299),
	Q(2, 1200, "FireSideQuest", 2, "Lava Pirate", -5428, 16, -5299),
	Q(2, 1250, "ShipQuest1", 1, "Ship Deckhand", 1037, 125, 32911),
	Q(2, 1275, "ShipQuest1", 2, "Ship Engineer", 1037, 125, 32911),
	Q(2, 1300, "ShipQuest2", 1, "Ship Steward", 968, 125, 33244),
	Q(2, 1325, "ShipQuest2", 2, "Ship Officer", 968, 125, 33244),
	Q(2, 1350, "FrostQuest", 1, "Arctic Warrior", 5667, 26, -6486),
	Q(2, 1375, "FrostQuest", 2, "Snow Lurker", 5667, 26, -6486),
	Q(2, 1425, "ForgottenQuest", 1, "Sea Soldier", -3054, 237, -10142),
	Q(2, 1450, "ForgottenQuest", 2, "Water Fighter", -3054, 237, -10142),
	-- Sea 3
	Q(3, 1500, "PiratePortQuest", 1, "Pirate Millionaire", -290, 43, 5580),
	Q(3, 1525, "PiratePortQuest", 2, "Pistol Billionaire", -290, 43, 5580),
	Q(3, 1575, "AmazonQuest", 1, "Dragon Crew Warrior", 5832, 51, -1101),
	Q(3, 1600, "AmazonQuest", 2, "Dragon Crew Archer", 5832, 51, -1101),
	Q(3, 1625, "AmazonQuest2", 1, "Female Islander", 5446, 601, 749),
	Q(3, 1650, "AmazonQuest2", 2, "Giant Islander", 5446, 601, 749),
	Q(3, 1700, "MarineTreeIsland", 1, "Marine Commodore", 2180, 28, -6740),
	Q(3, 1725, "MarineTreeIsland", 2, "Marine Rear Admiral", 2180, 28, -6740),
	Q(3, 1775, "DeepForestIsland3", 1, "Fishman Raider", -10581, 331, -8761),
	Q(3, 1800, "DeepForestIsland3", 2, "Fishman Captain", -10581, 331, -8761),
	Q(3, 1825, "DeepForestIsland", 1, "Forest Pirate", -13234, 332, -7625),
	Q(3, 1850, "DeepForestIsland", 2, "Mythological Pirate", -13234, 332, -7625),
	Q(3, 1900, "DeepForestIsland2", 1, "Jungle Pirate", -12680, 389, -9902),
	Q(3, 1925, "DeepForestIsland2", 2, "Musketeer Pirate", -12680, 389, -9902),
	Q(3, 1975, "HauntedQuest1", 1, "Reborn Skeleton", -9479, 142, 5566),
	Q(3, 2000, "HauntedQuest1", 2, "Living Zombie", -9479, 142, 5566),
	Q(3, 2025, "HauntedQuest2", 1, "Demonic Soul", -9516, 172, 6078),
	Q(3, 2050, "HauntedQuest2", 2, "Posessed Mummy", -9516, 172, 6078),
	Q(3, 2075, "NutsIslandQuest", 1, "Peanut Scout", -2104, 38, -10194),
	Q(3, 2100, "NutsIslandQuest", 2, "Peanut President", -2104, 38, -10194),
	Q(3, 2125, "IceCreamIslandQuest", 1, "Ice Cream Chef", -820, 65, -10965),
	Q(3, 2150, "IceCreamIslandQuest", 2, "Ice Cream Commander", -820, 65, -10965),
	Q(3, 2200, "CakeQuest1", 1, "Cookie Crafter", -2021, 37, -12028),
	Q(3, 2225, "CakeQuest1", 2, "Cake Guard", -2021, 37, -12028),
	Q(3, 2250, "CakeQuest2", 1, "Baking Staff", -1927, 37, -12842),
	Q(3, 2275, "CakeQuest2", 2, "Head Baker", -1927, 37, -12842),
	Q(3, 2300, "ChocQuest1", 1, "Cocoa Warrior", 233, 29, -12201),
	Q(3, 2325, "ChocQuest1", 2, "Chocolate Bar Battler", 233, 29, -12201),
	Q(3, 2350, "ChocQuest2", 1, "Sweet Thief", 150, 30, -12774),
	Q(3, 2375, "ChocQuest2", 2, "Candy Rebel", 150, 30, -12774),
	Q(3, 2400, "CandyQuest1", 1, "Candy Pirate", -1150, 20, -14446),
	Q(3, 2425, "CandyQuest1", 2, "Snow Demon", -1150, 20, -14446),
	Q(3, 2450, "TikiQuest1", 1, "Isle Outlaw", -16547, 55, -173),
	Q(3, 2475, "TikiQuest1", 2, "Island Boy", -16547, 55, -173),
	Q(3, 2500, "TikiQuest2", 1, "Sun-kissed Warrior", -16539, 55, 1051),
	Q(3, 2525, "TikiQuest2", 2, "Isle Champion", -16539, 55, 1051),
}

local QUEST_LABELS = {}
for _, q in ipairs(QUESTS) do
	QUEST_LABELS[#QUEST_LABELS + 1] = q.label
end

--// Island teleport database (Sea 1 / Sea 2 / Sea 3)

local ISLANDS = {
	-- Sea 1
	{ sea = 1, name = "Windmill", pos = Vector3.new(979, 17, 1429) },
	{ sea = 1, name = "Marine", pos = Vector3.new(-2566, 7, 2045) },
	{ sea = 1, name = "Middle Town", pos = Vector3.new(-690, 15, 1582) },
	{ sea = 1, name = "Jungle", pos = Vector3.new(-1612, 37, 149) },
	{ sea = 1, name = "Pirate Village", pos = Vector3.new(-1181, 5, 3803) },
	{ sea = 1, name = "Desert", pos = Vector3.new(944, 21, 4373) },
	{ sea = 1, name = "Snow Island", pos = Vector3.new(1347, 105, -1319) },
	{ sea = 1, name = "MarineFord", pos = Vector3.new(-4914, 51, 4281) },
	{ sea = 1, name = "Colosseum", pos = Vector3.new(-1427, 7, -2792) },
	{ sea = 1, name = "Sky Island 1", pos = Vector3.new(-4869, 733, -2667) },
	{ sea = 1, name = "Sky Island 2", pos = Vector3.new(-4607, 873, -1667) },
	{ sea = 1, name = "Sky Island 3", pos = Vector3.new(-7894, 5547, -380) },
	{ sea = 1, name = "Prison", pos = Vector3.new(4875, 6, 734) },
	{ sea = 1, name = "Magma Village", pos = Vector3.new(-5247, 13, 8504) },
	{ sea = 1, name = "Underwater Island", pos = Vector3.new(61163, 12, 1819) },
	{ sea = 1, name = "Fountain City", pos = Vector3.new(5127, 60, 4105) },
	{ sea = 1, name = "Shank Room", pos = Vector3.new(-1442, 30, -28) },
	{ sea = 1, name = "Mob Island", pos = Vector3.new(-2850, 7, 5355) },
	-- Sea 2
	{ sea = 2, name = "The Cafe", pos = Vector3.new(-380, 77, 255) },
	{ sea = 2, name = "First Spot", pos = Vector3.new(-11, 29, 2771) },
	{ sea = 2, name = "Dark Area", pos = Vector3.new(3780, 23, -3498) },
	{ sea = 2, name = "Flamingo Mansion", pos = Vector3.new(-483, 332, 595) },
	{ sea = 2, name = "Flamingo Room", pos = Vector3.new(2285, 15, 905) },
	{ sea = 2, name = "Green Zone", pos = Vector3.new(-2448, 73, -3210) },
	{ sea = 2, name = "Factory", pos = Vector3.new(424, 211, -427) },
	{ sea = 2, name = "Colosseum", pos = Vector3.new(-1504, 220, 1369) },
	{ sea = 2, name = "Zombie Island", pos = Vector3.new(-5622, 492, -781) },
	{ sea = 2, name = "Two Snow Mountain", pos = Vector3.new(753, 408, -5274) },
	{ sea = 2, name = "Punk Hazard", pos = Vector3.new(-6127, 16, -5040) },
	{ sea = 2, name = "Cursed Ship", pos = Vector3.new(923, 125, 32886) },
	{ sea = 2, name = "Ice Castle", pos = Vector3.new(6148, 294, -6741) },
	{ sea = 2, name = "Forgotten Island", pos = Vector3.new(-3032, 318, -10075) },
	{ sea = 2, name = "Usopp Island", pos = Vector3.new(4817, 8, 2864) },
	-- Sea 3
	{ sea = 3, name = "Mansion", pos = Vector3.new(-12469, 375, -7555) },
	{ sea = 3, name = "Port Town", pos = Vector3.new(-291, 7, 5344) },
	{ sea = 3, name = "Great Tree", pos = Vector3.new(2681, 1683, -7191) },
	{ sea = 3, name = "Castle On The Sea", pos = Vector3.new(-5076, 315, -3150) },
	{ sea = 3, name = "Hydra Island", pos = Vector3.new(5662, 1013, -335) },
	{ sea = 3, name = "Floating Turtle", pos = Vector3.new(-13275, 532, -7579) },
	{ sea = 3, name = "Haunted Castle", pos = Vector3.new(-9515, 164, 5786) },
	{ sea = 3, name = "Ice Cream Island", pos = Vector3.new(-903, 80, -10989) },
	{ sea = 3, name = "Peanut Island", pos = Vector3.new(-2063, 50, -10233) },
	{ sea = 3, name = "Cake Island", pos = Vector3.new(-1885, 19, -11667) },
	{ sea = 3, name = "Cocoa Island", pos = Vector3.new(88, 74, -12319) },
	{ sea = 3, name = "Candy Island", pos = Vector3.new(-1014, 149, -14556) },
	{ sea = 3, name = "Tiki Outpost", pos = Vector3.new(-16542, 56, 1044) },
	{ sea = 3, name = "Dragon Dojo", pos = Vector3.new(5743, 1207, 936) },
}

local TELEPORT_COLUMNS = { {}, {} }
local function addIslandSection(sea, title, col)
	local controls = {}
	for i, island in ipairs(ISLANDS) do
		if island.sea == sea then
			controls[#controls + 1] = Button("tp.island." .. i, island.name, "tp_" .. i)
		end
	end
	table.insert(TELEPORT_COLUMNS[col], { title = title, controls = controls })
end
addIslandSection(1, "Sea 1 Islands", 1)
addIslandSection(2, "Sea 2 Islands", 1)
addIslandSection(3, "Sea 3 Islands", 2)
table.insert(TELEPORT_COLUMNS[2], { title = "Flight Controls", controls = {
	Button("tp.stop", "Stop Flying", "tp_stop"),
	Note("Click any island to fly there with smooth flight and Noclip."),
	Note("Sea 2 and Sea 3 islands work only when you are in that sea."),
	Note("Fly Speed is configured on the Farm tab."),
} })

local MENU = {
	{
		id = "farm",
		title = "Farm",
		group = "Farm",
		columns = {
			{
				{ title = "Farm Controls", controls = {
					Toggle("farm.ultima", "AUTO FARM ULTIMA", false),
					Toggle("farm.autoTp", "Auto TP (Quest Mobs)", false),
					Toggle("farm.autoQuest", "Auto Quest", false),
					Toggle("farm.autoChest", "Auto Chest", false),
					Toggle("farm.autoFruit", "Auto Fruit", false),
					Toggle("farm.killAura", "Kill Aura", false),
					Toggle("farm.noclip", "Noclip While Farming", true),
				} },
				{ title = "Ultima Settings", controls = {
					Slider("farm.ultimaHeight", "Hover Height", 5, 150, 20, 0),
					Slider("farm.ultimaRadius", "Pull / Attack Radius", 100, 5000, 600, 0),
					Slider("farm.ultimaAttackDelay", "Attack Delay (ms)", 30, 1000, 80, 0),
					Textbox("farm.blissId", "Bliss Sound ID", "135106210449794"),
					Slider("farm.blissVolume", "Bliss Volume", 0.1, 5, 2, 1),
					Note("ULTIMA: flies above mobs, pulls them into a ring, fast-attacks over a huge area, auto-quests and loops to the next mobs and quests. Plays the bliss sound for 3 seconds when enabled."),
				} },
				{ title = "Kill Aura", controls = {
					Toggle("farm.auraAutoAttack", "Auto Attack", true),
					Toggle("farm.auraPull", "Pull Enemies", true),
					Toggle("farm.auraPlayers", "Hit Players", false),
					Slider("farm.auraRadius", "Radius", 50, 5000, 600, 0),
					Slider("farm.auraDelay", "Attack Delay (ms)", 30, 1000, 100, 0),
					Note("Auto Attack OFF: aura only pulls enemies, you hit manually."),
				} },
			},
			{
				{ title = "Live Status", controls = {
					Status("farm.status", "Farm Status", "IDLE"),
					Status("farm.questInfo", "Runtime Info", "Waiting for character..."),
					Status("farm.fruitInfo", "Fruit Finder", "Auto Fruit is OFF"),
				} },
				{ title = "Quest", controls = {
					Dropdown("farm.questMode", "Quest Selection", { "Auto (Best for Level)", "Current Quest", "Manual" }, "Auto (Best for Level)"),
					Dropdown("farm.manualQuest", "Manual Quest", QUEST_LABELS, "Bandit [Lv. 5]"),
					Slider("farm.tpDelay", "Attack Interval (ms)", 50, 1000, 120, 0),
				} },
				{ title = "Movement & Timings", controls = {
					Slider("farm.fruitDelay", "Fruit Delay (ms)", 50, 2000, 150, 0),
					Slider("farm.chestDelay", "Chest Delay (ms)", 50, 2000, 250, 0),
					Note("Flight speed is automatic and adapts to anti-cheat."),
				} },
				{ title = "Notifications", controls = {
					Textbox("farm.sirenId", "Siren Sound ID", "1555732147"),
					Slider("farm.sirenVolume", "Siren Volume", 0.1, 5, 2, 1),
					Note("Auto Fruit shows red NO FRUITS and plays the siren for 1s when no ground fruits exist."),
				} },
				{ title = "Info", controls = {
					Note("Auto TP flies to the active quest mob and switches to the next one when it dies."),
					Note("Auto Quest picks the best quest for your level and current sea."),
					Note("Kill Aura uses multi-target fast attacks and pulls enemies into range."),
				} },
			},
		},
	},
	{
		id = "vision",
		title = "Super Vision",
		group = "Vision",
		columns = {
			{
				{ title = "Super Vision", controls = {
					Toggle("vision.players", "ESP Players", false),
					Toggle("vision.mobs", "ESP Mobs (Quest)", false),
					Toggle("vision.boxes", "Show Boxes", true),
					Toggle("vision.names", "Show Names", true),
					Toggle("vision.distance", "Show Distance", true),
					Toggle("vision.health", "Show Health", true),
					Toggle("vision.tracers", "Show Tracers", false),
				} },
			},
			{
				{ title = "Appearance", controls = {
					Slider("vision.maxDistance", "Max Distance", 100, 5000, 1500, 0),
					ColorPicker("vision.playerColor", "Player Color", 255, 90, 130),
					ColorPicker("vision.mobColor", "Mob Color", 190, 120, 255),
					Note("Super Vision is client-side ESP. Mobs means the NPCs needed for your current quest."),
				} },
			},
		},
	},
	{
		id = "teleport",
		title = "Teleport",
		group = "Travel",
		columns = TELEPORT_COLUMNS,
	},
	{
		id = "custom",
		title = "Custom Skins",
		group = "Custom",
		columns = {
			{
				{ title = "Morph Characters", controls = {
					Button("custom.tungMorph", "Tung Tung Tung Sahur Morph", "tung_morph"),
					Button("custom.tralaleroMorph", "Tralalero Tralala Morph", "tralalero_morph"),
					Button("custom.bombardiroMorph", "Bombardiro Crocodilo Morph", "bombardiro_morph"),
					Button("custom.removeMorph", "Remove Morph", "tung_unmorph"),
					Note("Each morph plays its own sound for a few seconds."),
				} },
			},
			{
				{ title = "Settings & Info", controls = {
					Textbox("custom.tungSoundId", "Tung Sound ID", "102954171955897"),
					Slider("custom.tungVolume", "Morph Volume", 0.1, 5, 2, 1),
					Note("Client-side visual morphs. Other players still see your normal avatar."),
					Note("Click any morph button to transform; click Remove Morph to restore your character."),
				} },
			},
		},
	},
	{
		id = "aimbot",
		title = "Aimbot",
		group = "Combat",
		columns = {
			{
				{ title = "Values", controls = {
					Toggle("aimbot.enabled", "Enabled", false),
					Toggle("aimbot.toggle", "Toggle", true),
					Toggle("aimbot.silent", "Silent Aim", false),
					Dropdown("aimbot.lockPart", "Lock Part", LOCK_PARTS, "Head"),
					Textbox("aimbot.hotkey", "Hotkey", "MouseButton2"),
					Slider("aimbot.sensitivity", "Sensitivity", 0, 1, 0, 2),
					Toggle("aimbot.prediction", "Prediction", false),
					Slider("aimbot.predictionSpeed", "Prediction Speed", 100, 5000, 800, 0),
					Slider("aimbot.predictionPing", "Prediction Ping", 0, 0.5, 0.05, 2),
				} },
				{ title = "Checks", controls = {
					Toggle("aimbot.teamCheck", "Team Check", false),
					Toggle("aimbot.wallCheck", "Wall Check", false),
					Toggle("aimbot.aliveCheck", "Alive Check", true),
				} },
				{ title = "Third Person", controls = {
					Toggle("aimbot.thirdPerson", "Enable Third Person", false),
					Slider("aimbot.thirdPersonSensitivity", "Sensitivity", 0.1, 5, 3, 1),
				} },
			},
			{
				{ title = "Field Of View", controls = {
					Toggle("aimbot.fovEnabled", "Enabled", true),
					Toggle("aimbot.fovVisible", "Visible", true),
					Slider("aimbot.fovAmount", "Amount", 10, 300, 90, 0),
				} },
				{ title = "FOV Circle Appearance", controls = {
					Toggle("aimbot.fovFilled", "Filled", false),
					Slider("aimbot.fovTransparency", "Transparency", 0, 1, 0.5, 1),
					Slider("aimbot.fovSides", "Sides", 3, 60, 60, 0),
					Slider("aimbot.fovThickness", "Thickness", 1, 50, 1, 0),
					ColorPicker("aimbot.fovColor", "Color", 255, 255, 255),
					ColorPicker("aimbot.fovLockedColor", "Locked Color", 255, 70, 70),
				} },
			},
		},
	},
	{
		id = "visuals",
		title = "Visuals",
		group = "Visuals",
		columns = {
			{
				{ title = "Checks", controls = {
					Toggle("wallhack.enabled", "Enabled", false),
					Toggle("wallhack.teamCheck", "Team Check", false),
					Toggle("wallhack.aliveCheck", "Alive Check", true),
				} },
				{ title = "ESP Settings", controls = {
					Toggle("esp.enabled", "Enabled", true),
					Toggle("esp.outline", "Outline", true),
					Toggle("esp.displayDistance", "Display Distance", true),
					Toggle("esp.displayHealth", "Display Health", true),
					Toggle("esp.displayName", "Display Name", true),
					Slider("esp.offset", "Offset", -30, 30, 20, 0),
					ColorPicker("esp.textColor", "Text Color", 255, 255, 255),
					ColorPicker("esp.outlineColor", "Outline Color", 0, 0, 0),
					Slider("esp.textTransparency", "Text Transparency", 0, 1, 0.7, 2),
					Slider("esp.textSize", "Text Size", 8, 24, 14, 0),
					Dropdown("esp.textFont", "Text Font", FONTS, "UI"),
				} },
				{ title = "Boxes Settings", controls = {
					Toggle("boxes.enabled", "Enabled", true),
					Slider("boxes.transparency", "Transparency", 0, 1, 0.7, 2),
					Slider("boxes.thickness", "Thickness", 1, 5, 1, 0),
					Slider("boxes.increase", "Scale Increase (For 3D)", 1, 5, 1, 0),
					ColorPicker("boxes.color", "Color", 255, 255, 255),
					Dropdown("boxes.type", "Type", { "3D", "2D" }, "3D"),
					Toggle("boxes.filled", "Filled (2D Square)", false),
				} },
				{ title = "Chams Settings", controls = {
					Toggle("chams.enabled", "Enabled", false),
					Toggle("chams.filled", "Filled", true),
					Toggle("chams.entireBody", "Entire Body (For R15 Rigs)", false),
					Slider("chams.transparency", "Transparency", 0, 1, 0.2, 2),
					Slider("chams.thickness", "Thickness", 0, 3, 0, 0),
					ColorPicker("chams.color", "Color", 255, 255, 255),
				} },
				{ title = "Target Highlight", controls = {
					Toggle("visuals.aimTargetEnabled", "Recolor Locked Target", true),
					ColorPicker("visuals.aimTargetColor", "Target Color", 255, 80, 80),
					Note("Preview setting only. No visuals are rendered by this UI build."),
				} },
			},
			{
				{ title = "Tracers Settings", controls = {
					Toggle("tracers.enabled", "Enabled", true),
					Slider("tracers.transparency", "Transparency", 0, 1, 0.7, 2),
					Slider("tracers.thickness", "Thickness", 1, 5, 1, 0),
					ColorPicker("tracers.color", "Color", 255, 255, 255),
					Dropdown("tracers.startFrom", "Start From", TRACER_TYPES, "Bottom"),
				} },
				{ title = "Head Dots Settings", controls = {
					Toggle("headdots.enabled", "Enabled", true),
					Toggle("headdots.filled", "Filled", false),
					Slider("headdots.transparency", "Transparency", 0, 1, 0.5, 2),
					Slider("headdots.thickness", "Thickness", 1, 5, 1, 0),
					Slider("headdots.sides", "Sides", 3, 60, 30, 0),
					ColorPicker("headdots.color", "Color", 255, 255, 255),
				} },
				{ title = "Health Bar Settings", controls = {
					Toggle("healthbar.enabled", "Enabled", false),
					Dropdown("healthbar.position", "Position", { "Top", "Bottom", "Left", "Right" }, "Left"),
					Slider("healthbar.transparency", "Transparency", 0, 1, 0.8, 2),
					Slider("healthbar.size", "Size", 2, 10, 2, 0),
					Slider("healthbar.blue", "Blue", 0, 255, 50, 0),
					Slider("healthbar.offset", "Offset", -30, 30, 10, 0),
					ColorPicker("healthbar.outlineColor", "Outline Color", 0, 0, 0),
				} },
				{ title = "Target Snaplines", controls = {
					Toggle("visuals.snaplines.enabled", "Enabled", true),
					Dropdown("visuals.snaplines.startFrom", "Start From", TRACER_TYPES, "Bottom"),
					Slider("visuals.snaplines.transparency", "Transparency", 0, 1, 0.7, 2),
					Slider("visuals.snaplines.thickness", "Thickness", 1, 5, 1, 0),
					ColorPicker("visuals.snaplines.color", "Color", 255, 80, 80),
					Note("Preview setting only. No snaplines are drawn by this UI build."),
				} },
				{ title = "Design", controls = {
					Toggle("visuals.watermark", "Watermark HUD", true),
					Toggle("visuals.rainbow", "Rainbow Visuals", false),
					Slider("visuals.rainbowSpeed", "Rainbow Speed (deg/s)", 10, 720, 90, 0),
				} },
			},
		},
	},
	{
		id = "crosshair",
		title = "Crosshair",
		group = "Visuals",
		columns = {
			{
				{ title = "Settings", controls = {
					Toggle("crosshair.mouseCursor", "Mouse Cursor", true),
					Toggle("crosshair.enabled", "Enabled", false),
					ColorPicker("crosshair.color", "Color", 0, 255, 0),
					Slider("crosshair.transparency", "Transparency", 0, 1, 1, 2),
					Slider("crosshair.size", "Size", 8, 24, 12, 0),
					Slider("crosshair.thickness", "Thickness", 1, 5, 1, 0),
					Slider("crosshair.gapSize", "Gap Size", 0, 20, 5, 0),
					Slider("crosshair.rotation", "Rotation (Degrees)", -180, 180, 0, 0),
					Dropdown("crosshair.position", "Position", { "Mouse", "Center" }, "Mouse"),
				} },
			},
			{
				{ title = "Center Dot Settings", controls = {
					Toggle("crosshair.centerDot", "Center Dot", false),
					ColorPicker("crosshair.centerDotColor", "Center Dot Color", 0, 255, 0),
					Slider("crosshair.centerDotSize", "Center Dot Size", 1, 6, 1, 0),
					Slider("crosshair.centerDotTransparency", "Center Dot Transparency", 0, 1, 1, 2),
					Toggle("crosshair.centerDotFilled", "Center Dot Filled", true),
					Slider("crosshair.centerDotThickness", "Center Dot Thickness", 1, 10, 1, 0),
				} },
			},
		},
	},
	{
		id = "rivals",
		title = "Rivals",
		group = "Rivals",
		columns = {
			{
				{ title = "Wallbang (Silent Teleport)", controls = {
					Toggle("rivals.wallbang", "Enabled", false),
					Toggle("rivals.autoFire", "Auto Fire", true),
					Slider("rivals.fireRate", "Fire Rate (ms)", 30, 1000, 100, 0),
					Slider("rivals.fov", "FOV", 20, 600, 250, 0),
					Slider("rivals.maxDistance", "Max Distance", 50, 2000, 1000, 0),
				} },
				{ title = "Checks", controls = {
					Toggle("rivals.teamCheck", "Team Check", false),
					Toggle("rivals.aliveCheck", "Alive Check", true),
				} },
			},
			{
				{ title = "Target", controls = {
					Dropdown("rivals.lockPart", "Lock Part", LOCK_PARTS, "Head"),
				} },
				{ title = "Weapon", controls = {
					Toggle("rivals.noSpread", "No Spread", false),
					Note("Preview setting only. No weapon modules are touched."),
				} },
				{ title = "Spinbot", controls = {
					Toggle("rivals.spinbot", "Enabled", false),
					Slider("rivals.spinSpeed", "Spin Speed (deg/s)", 90, 3600, 720, 0),
				} },
				{ title = "Info", controls = {
					Note("UI ONLY: no Wallbang, Silent Aim, Auto Fire or weapon hooks are installed."),
					Note("All Rivals controls are placeholders and only update the menu state."),
				} },
			},
		},
	},
	{
		id = "functions",
		title = "Functions",
		group = "Miscellaneous",
		columns = {
			{
				{ title = "Functions", controls = {
					Button("functions.reset", "Reset Settings", "reset"),
					Button("functions.restart", "Restart UI", "restart"),
					Button("functions.hide", "Hide Menu", "hide"),
					Button("functions.copy", "Copy Script Page", "copy"),
					Button("functions.exit", "Exit", "exit"),
					Note("PageUp toggles the menu. Drag the top bar to move it."),
					Note("Farm tab is active for Blox Fruits. Other tabs are UI previews only."),
					Note("Build: " .. VERSION),
				} },
			},
		},
	},
}

--// Content background (subtle industrial grid)

local contentBg = create("Frame", {
	Name = "ContentBackground",
	BackgroundColor3 = Theme.Window,
	BorderSizePixel = 0,
	Position = UDim2.new(0, SIDE_W, 0, TOP_H),
	Size = UDim2.new(1, -SIDE_W, 1, -TOP_H),
	ClipsDescendants = true,
	ZIndex = 1,
	Parent = root,
})
for gx = 0, CONTENT_W, 28 do
	create("Frame", {
		BackgroundColor3 = Theme.BorderSoft,
		BackgroundTransparency = 0.84,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(gx, 0),
		Size = UDim2.new(0, 1, 1, 0),
		ZIndex = 1,
		Parent = contentBg,
	})
end
for gy = 0, CONTENT_H, 28 do
	create("Frame", {
		BackgroundColor3 = Theme.BorderSoft,
		BackgroundTransparency = 0.84,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, gy),
		Size = UDim2.new(1, 0, 0, 1),
		ZIndex = 1,
		Parent = contentBg,
	})
end

--// Pages

local pages = {}
local tabButtons = {}
local activeTab = nil

local function addRivets(card)
	local positions = {
		{ 0, 2, 0, 2 },
		{ 1, -5, 0, 2 },
		{ 0, 2, 1, -5 },
		{ 1, -5, 1, -5 },
	}
	for _, p in ipairs(positions) do
		local dot = create("Frame", {
			BackgroundColor3 = Theme.Border,
			BorderSizePixel = 0,
			Position = UDim2.new(p[1], p[2], p[3], p[4]),
			Size = UDim2.fromOffset(3, 3),
			ZIndex = 7,
			Parent = card,
		})
		corner(dot, 2)
	end
end

local function buildCard(page, x, y, section)
	local contentH = 5
	local heights = {}
	for i, spec in ipairs(section.controls) do
		local h = controlHeight(spec)
		heights[i] = h
		contentH = contentH + h
	end
	contentH = contentH + 8
	local cardH = 30 + contentH

	local card = create("Frame", {
		Name = "Card",
		BackgroundColor3 = Theme.Panel,
		BackgroundTransparency = 0,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.new(0, COL_W, 0, cardH),
		ZIndex = 1,
		Parent = page,
	})
	corner(card, 8)
	stroke(card, Theme.BorderSoft, 1)
	create("UIGradient", {
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Theme.PanelAlt),
			ColorSequenceKeypoint.new(0.25, Theme.Panel),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(13, 12, 21)),
		}),
		Rotation = 90,
		Parent = card,
	})

	local header = create("Frame", {
		Name = "Header",
		BackgroundColor3 = Theme.PanelAlt,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 30),
		ZIndex = 2,
		Parent = card,
	})
	corner(header, 8)
	create("UIGradient", {
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(44, 31, 78)),
			ColorSequenceKeypoint.new(0.55, Color3.fromRGB(28, 22, 46)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(22, 18, 36)),
		}),
		Rotation = 0,
		Parent = header,
	})
	local marker = create("Frame", {
		BackgroundColor3 = Theme.AccentBright,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(11, 8),
		Size = UDim2.fromOffset(3, 14),
		ZIndex = 3,
		Parent = header,
	})
	corner(marker, 2)
	makeLabel(header, string.upper(section.title), UDim2.fromOffset(22, 0), UDim2.new(1, -34, 1, 0), {
		TextSize = 12,
		Font = Enum.Font.GothamSemibold,
		TextColor3 = Theme.TextSoft,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 3,
	})
	create("Frame", {
		BackgroundColor3 = Theme.BorderSoft,
		BorderSizePixel = 0,
		Position = UDim2.new(0, 0, 0, 30),
		Size = UDim2.new(1, 0, 0, 1),
		ZIndex = 3,
		Parent = card,
	})
	addRivets(card)

	local cy = 30 + 5
	for i, spec in ipairs(section.controls) do
		local builder = builders[spec.type]
		if builder then
			builder(card, spec, cy)
		end
		cy = cy + heights[i]
	end
	return cardH
end

local function buildPage(tab)
	local page = create("ScrollingFrame", {
		Name = "Page_" .. tab.id,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.new(0, SIDE_W, 0, TOP_H),
		Size = UDim2.new(1, -SIDE_W, 1, -TOP_H),
		CanvasSize = UDim2.new(0, 0, 0, 0),
		ScrollBarThickness = 3,
		ScrollBarImageColor3 = Theme.Accent,
		ScrollBarImageTransparency = 0.15,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ElasticBehavior = Enum.ElasticBehavior.Never,
		ClipsDescendants = true,
		Visible = false,
		ZIndex = 2,
		Parent = root,
	})
	local colY = { PAGE_PAD, PAGE_PAD }
	for colIndex, column in ipairs(tab.columns) do
		local x = PAGE_PAD + (colIndex - 1) * (COL_W + COL_GAP)
		for _, section in ipairs(column) do
			local h = buildCard(page, x, colY[colIndex], section)
			colY[colIndex] = colY[colIndex] + h + COL_GAP
		end
	end
	local maxY = math.max(colY[1], colY[2] or PAGE_PAD)
	page.CanvasSize = UDim2.new(0, 0, 0, maxY)
	pages[tab.id] = page
end

for _, tab in ipairs(MENU) do
	buildPage(tab)
end

--// Header

local header = create("Frame", {
	Name = "TopBar",
	BackgroundColor3 = Theme.Panel,
	BorderSizePixel = 0,
	Position = UDim2.fromOffset(0, 0),
	Size = UDim2.new(1, 0, 0, TOP_H),
	ZIndex = 4,
	Parent = root,
})
create("UIGradient", {
	Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Theme.HeaderA),
		ColorSequenceKeypoint.new(0.55, Theme.Panel),
		ColorSequenceKeypoint.new(1, Theme.HeaderB),
	}),
	Rotation = 0,
	Parent = header,
})
local headerLine = create("Frame", {
	BackgroundColor3 = Theme.AccentDim,
	BorderSizePixel = 0,
	Position = UDim2.new(0, 0, 1, -2),
	Size = UDim2.new(1, 0, 0, 2),
	ZIndex = 5,
	Parent = header,
})
create("UIGradient", {
	Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Theme.Accent),
		ColorSequenceKeypoint.new(0.5, Theme.AccentBright),
		ColorSequenceKeypoint.new(1, Theme.Accent),
	}),
	Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.65),
		NumberSequenceKeypoint.new(0.5, 0.05),
		NumberSequenceKeypoint.new(1, 0.65),
	}),
	Rotation = 0,
	Parent = headerLine,
})

-- Hazard stripe strip at the top edge
do
	local strip = create("Frame", {
		Name = "HazardStrip",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.new(1, 0, 0, 4),
		ZIndex = 6,
		Parent = header,
	})
	local inner = create("Frame", {
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 0),
		Size = UDim2.new(1, 520, 0, 32),
		Rotation = -45,
		ZIndex = 6,
		Parent = strip,
	})
	for i = 0, 100 do
		create("Frame", {
			BackgroundColor3 = (i % 2 == 0) and Theme.Accent or Theme.Black,
			BackgroundTransparency = (i % 2 == 0) and 0.2 or 0,
			BorderSizePixel = 0,
			Position = UDim2.fromOffset(i * 18, 0),
			Size = UDim2.fromOffset(9, 32),
			ZIndex = 6,
			Parent = inner,
		})
	end
end

local logo = create("Frame", {
	Name = "Logo",
	BackgroundColor3 = Theme.Accent,
	BorderSizePixel = 0,
	Position = UDim2.fromOffset(18, 17),
	Size = UDim2.fromOffset(38, 38),
	ZIndex = 4,
	Parent = header,
})
corner(logo, 9)
stroke(logo, Theme.AccentBright, 1, 0.1)
create("UIGradient", {
	Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Theme.AccentBright),
		ColorSequenceKeypoint.new(0.5, Theme.Accent),
		ColorSequenceKeypoint.new(1, Theme.AccentDim),
	}),
	Rotation = 45,
	Parent = logo,
})
makeLabel(logo, "S", UDim2.fromScale(0, 0), UDim2.fromScale(1, 1), {
	TextXAlignment = Enum.TextXAlignment.Center,
	Font = Enum.Font.GothamBlack,
	TextSize = 20,
	TextColor3 = Theme.Black,
	ZIndex = 5,
})
makeLabel(header, "SANNY HOOK", UDim2.fromOffset(68, 10), UDim2.fromOffset(330, 28), {
	Font = Enum.Font.GothamBlack,
	TextSize = 22,
	TextColor3 = Theme.White,
	ZIndex = 5,
})
makeLabel(header, "BLOX FRUITS FARM PANEL  //  OWNER: sahabartosh07-cpu  //  CO-OWNER: jonnypups", UDim2.fromOffset(69, 40), UDim2.fromOffset(560, 14), {
	TextSize = 10,
	TextColor3 = Theme.TextDim,
	TextTruncate = Enum.TextTruncate.AtEnd,
	ZIndex = 5,
})

local status = create("Frame", {
	Name = "Status",
	BackgroundColor3 = Theme.PanelAlt,
	BackgroundTransparency = 0.35,
	BorderSizePixel = 0,
	Position = UDim2.new(1, -228, 0, 17),
	Size = UDim2.fromOffset(164, 38),
	ZIndex = 4,
	Parent = header,
})
corner(status, 8)
stroke(status, Theme.BorderSoft, 1)
local led = create("Frame", {
	BackgroundColor3 = Theme.AccentBright,
	BorderSizePixel = 0,
	Position = UDim2.fromOffset(12, 15),
	Size = UDim2.fromOffset(8, 8),
	ZIndex = 5,
	Parent = status,
})
corner(led, 4)
headerStatusLabel = makeLabel(status, "SYSTEM ONLINE", UDim2.fromOffset(28, 6), UDim2.fromOffset(126, 14), {
	TextSize = 10,
	Font = Enum.Font.GothamSemibold,
	TextColor3 = Theme.TextSoft,
	ZIndex = 5,
})
makeLabel(status, "BUILD " .. VERSION, UDim2.fromOffset(28, 20), UDim2.fromOffset(126, 12), {
	TextSize = 9,
	TextColor3 = Theme.TextDim,
	TextTruncate = Enum.TextTruncate.AtEnd,
	ZIndex = 5,
})

local hideBtn = create("TextButton", {
	Name = "HideButton",
	Text = "–",
	AutoButtonColor = false,
	BackgroundColor3 = Theme.Element,
	BorderSizePixel = 0,
	Position = UDim2.new(1, -50, 0, 20),
	Size = UDim2.fromOffset(30, 30),
	Font = Enum.Font.RobotoMono,
	TextSize = 14,
	TextColor3 = Theme.TextSoft,
	ZIndex = 7,
	Parent = header,
})
corner(hideBtn, 8)
local hideStroke = stroke(hideBtn, Theme.Border, 1)
hideBtn.MouseEnter:Connect(function()
	hideBtn.BackgroundColor3 = Theme.AccentDark
	hideStroke.Color = Theme.Accent
	hideBtn.TextColor3 = Theme.AccentBright
end)
hideBtn.MouseLeave:Connect(function()
	hideBtn.BackgroundColor3 = Theme.Element
	hideStroke.Color = Theme.Border
	hideBtn.TextColor3 = Theme.TextSoft
end)
hideBtn.Activated:Connect(function()
	setVisible(false)
end)

-- Fruit spawn info bar (always visible while the menu is open)
do
	local fruitBar = create("Frame", {
		Name = "FruitBar",
		BackgroundColor3 = Theme.Black,
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, 70),
		Size = UDim2.new(1, 0, 0, 25),
		ZIndex = 5,
		Parent = header,
	})
	create("Frame", {
		BackgroundColor3 = Theme.BorderSoft,
		BorderSizePixel = 0,
		Position = UDim2.new(0, 0, 0, 0),
		Size = UDim2.new(1, 0, 0, 1),
		ZIndex = 6,
		Parent = fruitBar,
	})
	fruitBarLabel = makeLabel(fruitBar, "FRUITS ON MAP: 0  //  NEXT SPAWN: --:--", UDim2.fromOffset(69, 0), UDim2.new(1, -90, 1, 0), {
		TextSize = 11,
		Font = Enum.Font.GothamSemibold,
		TextColor3 = Theme.TextSoft,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 6,
	})
end

--// Sidebar

local sidebar = create("Frame", {
	Name = "Sidebar",
	BackgroundColor3 = Theme.Black,
	BorderSizePixel = 0,
	Position = UDim2.new(0, 0, 0, TOP_H),
	Size = UDim2.new(0, SIDE_W, 1, -TOP_H),
	ZIndex = 4,
	Parent = root,
})
create("UIGradient", {
	Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(14, 12, 24)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(6, 5, 10)),
	}),
	Rotation = 90,
	Parent = sidebar,
})
create("Frame", {
	BackgroundColor3 = Theme.BorderSoft,
	BorderSizePixel = 0,
	Position = UDim2.new(1, -1, 0, 0),
	Size = UDim2.new(0, 1, 1, 0),
	ZIndex = 5,
	Parent = sidebar,
})
makeLabel(sidebar, "// NAVIGATION", UDim2.fromOffset(18, 16), UDim2.fromOffset(160, 14), {
	TextSize = 9,
	TextColor3 = Theme.TextMuted,
	ZIndex = 5,
})

local tabY = 32
local lastGroup = nil
for index, tab in ipairs(MENU) do
	if tab.group ~= lastGroup then
		makeLabel(sidebar, string.upper(tab.group), UDim2.fromOffset(18, tabY + 4), UDim2.fromOffset(160, 12), {
			TextSize = 9,
			TextColor3 = Theme.TextMuted,
			ZIndex = 5,
		})
		tabY = tabY + 16
		lastGroup = tab.group
	end

	local btn = create("TextButton", {
		Name = "Tab_" .. tab.id,
		Text = "",
		AutoButtonColor = false,
		BackgroundColor3 = Theme.Panel,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(10, tabY),
		Size = UDim2.new(0, SIDE_W - 20, 0, 30),
		ZIndex = 5,
		Parent = sidebar,
	})
	corner(btn, 8)
	local btnStroke = stroke(btn, Theme.Accent, 1, 1)
	local ind = create("Frame", {
		BackgroundColor3 = Theme.AccentBright,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, 6),
		Size = UDim2.fromOffset(3, 18),
		Visible = false,
		ZIndex = 7,
		Parent = btn,
	})
	corner(ind, 2)
	local num = makeLabel(btn, string.format("%02d", index), UDim2.fromOffset(12, 0), UDim2.fromOffset(24, 30), {
		TextSize = 10,
		Font = Enum.Font.RobotoMono,
		TextColor3 = Theme.TextMuted,
		ZIndex = 6,
	})
	local lbl = makeLabel(btn, tab.title, UDim2.fromOffset(42, 0), UDim2.new(1, -50, 1, 0), {
		TextSize = 12,
		Font = Enum.Font.GothamSemibold,
		TextColor3 = Theme.TextSoft,
		ZIndex = 6,
	})
	tabButtons[tab.id] = { button = btn, indicator = ind, number = num, label = lbl, stroke = btnStroke }

	btn.MouseEnter:Connect(function()
		if activeTab ~= tab.id then
			btn.BackgroundColor3 = Theme.PanelAlt
			btn.BackgroundTransparency = 0.25
			btnStroke.Transparency = 0.35
		end
	end)
	btn.MouseLeave:Connect(function()
		if activeTab ~= tab.id then
			btn.BackgroundColor3 = Theme.Panel
			btn.BackgroundTransparency = 1
			btnStroke.Transparency = 1
		end
	end)
	btn.Activated:Connect(function()
		selectTab(tab.id)
	end)

	tabY = tabY + 32
end

-- Sidebar footer
create("Frame", {
	BackgroundColor3 = Theme.BorderSoft,
	BorderSizePixel = 0,
	Position = UDim2.new(0, 16, 1, -100),
	Size = UDim2.new(1, -32, 0, 1),
	ZIndex = 5,
	Parent = sidebar,
})
makeLabel(sidebar, "SANNY HOOK", UDim2.new(0, 18, 1, -90), UDim2.new(1, -36, 0, 14), {
	TextSize = 11,
	Font = Enum.Font.GothamBold,
	TextColor3 = Theme.Text,
	ZIndex = 5,
})
makeLabel(sidebar, "CO-OWNER: jonnypups", UDim2.new(0, 18, 1, -76), UDim2.new(1, -36, 0, 14), {
	TextSize = 9,
	TextColor3 = Theme.TextDim,
	ZIndex = 5,
})
makeLabel(sidebar, "BUILD " .. VERSION, UDim2.new(0, 18, 1, -62), UDim2.new(1, -36, 0, 14), {
	TextSize = 9,
	TextColor3 = Theme.TextMuted,
	TextTruncate = Enum.TextTruncate.AtEnd,
	ZIndex = 5,
})

local barcode = create("Frame", {
	Name = "Barcode",
	BackgroundTransparency = 1,
	Position = UDim2.new(0, 16, 1, -40),
	Size = UDim2.new(1, -32, 0, 20),
	ZIndex = 5,
	Parent = sidebar,
})
local barcodeX = 0
local barcodeW = SIDE_W - 32
for i = 1, 28 do
	local w = (i % 4 == 0) and 3 or ((i % 2 == 0) and 2 or 1)
	if barcodeX + w > barcodeW then
		break
	end
	local tall = (i % 5 ~= 0)
	create("Frame", {
		BackgroundColor3 = (i % 3 == 0) and Theme.AccentDim or Theme.TextMuted,
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(barcodeX, tall and 0 or 3),
		Size = UDim2.fromOffset(w, tall and 20 or 17),
		ZIndex = 6,
		Parent = barcode,
	})
	barcodeX = barcodeX + w + 2
end

--// Tab switching

selectTab = function(id)
	if activeTab == id then
		return
	end
	activeTab = id
	for tid, page in pairs(pages) do
		page.Visible = (tid == id)
	end
	for tid, tb in pairs(tabButtons) do
		local active = (tid == id)
		tb.button.BackgroundColor3 = active and Theme.AccentDark or Theme.Panel
		tb.button.BackgroundTransparency = active and 0.05 or 1
		tb.stroke.Transparency = active and 0.15 or 1
		tb.indicator.Visible = active
		tb.number.TextColor3 = active and Theme.AccentBright or Theme.TextMuted
		tb.label.TextColor3 = active and Theme.Text or Theme.TextSoft
	end
	closePopup()
end

--// Load saved UI settings (after all controls are built)

do
	local ok, result = pcall(loadConfig)
	if not (ok and result == true) then
		-- No saved config: controls already hold their defaults.
	end
end

selectTab(MENU[1].id)

--// Mouse cursor (visible/unlocked only while the menu is open)

local savedMouseIcon = nil
local savedMouseBehavior = nil

local function saveMouseState()
	if savedMouseIcon == nil then
		savedMouseIcon = UserInputService.MouseIconEnabled
		savedMouseBehavior = UserInputService.MouseBehavior
	end
end

local function forceCursorVisible()
	if not UserInputService.MouseIconEnabled then
		UserInputService.MouseIconEnabled = true
	end
	if UserInputService.MouseBehavior ~= Enum.MouseBehavior.Default then
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	end
end

local function restoreMouseState()
	if savedMouseIcon ~= nil then
		UserInputService.MouseIconEnabled = savedMouseIcon
		UserInputService.MouseBehavior = savedMouseBehavior
		savedMouseIcon = nil
		savedMouseBehavior = nil
	end
end

setVisible = function(v)
	visible = v and true or false
	root.Visible = visible
	if visible then
		saveMouseState()
		if forceCursor then
			forceCursorVisible()
		end
	else
		closePopup()
		activeSlider = nil
		restoreMouseState()
	end
end

--// Functions tab actions (UI only)

Actions.reset = function()
	closePopup()
	activeSlider = nil
	for id, def in pairs(Defaults) do
		local setter = Setters[id]
		if setter then
			setter(def)
		else
			State[id] = def
		end
	end
	scheduleSave()
end

Actions.restart = function()
	closePopup()
	activeSlider = nil
	for id, def in pairs(Defaults) do
		local setter = Setters[id]
		if setter then
			setter(def)
		else
			State[id] = def
		end
	end
	selectTab(MENU[1].id)
	scheduleSave()
end

Actions.hide = function()
	setVisible(false)
end

Actions.copy = function()
	if type(setclipboard) == "function" then
		pcall(setclipboard, "https://github.com/sahabartosh07-cpu/Sanny-Hook-Project-BLOXFRUITS")
	end
end

Actions.exit = function()
	if api and api.Destroy then
		api.Destroy()
	end
end

--// Input: slider dragging, window dragging, scaling

connect(UserInputService.InputChanged, function(input)
	if activeSlider and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
		activeSlider.update(input.Position.X)
		if activeSlider then
			scheduleSave()
		end
	end
	if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
		local dx = input.Position.X - dragStart.X
		local dy = input.Position.Y - dragStart.Y
		local absSize = root.AbsoluteSize
		local vp = gui.AbsoluteSize
		local halfW, halfH = absSize.X * 0.5, absSize.Y * 0.5
		local cx = dragStartCenter.X + dx
		local cy = dragStartCenter.Y + dy
		if absSize.X <= vp.X then
			cx = math.clamp(cx, halfW, vp.X - halfW)
		else
			cx = vp.X * 0.5
		end
		if absSize.Y <= vp.Y then
			cy = math.clamp(cy, halfH, vp.Y - halfH)
		else
			cy = vp.Y * 0.5
		end
		root.Position = UDim2.fromOffset(cx, cy)
	end
end)

connect(UserInputService.InputEnded, function(input)
	if activeSlider and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
		activeSlider = nil
	end
	if dragging and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
		dragging = false
	end
end)

header.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		local pos = Vector2.new(input.Position.X, input.Position.Y)
		local hbPos, hbSize = hideBtn.AbsolutePosition, hideBtn.AbsoluteSize
		if pos.X >= hbPos.X and pos.X <= hbPos.X + hbSize.X and pos.Y >= hbPos.Y and pos.Y <= hbPos.Y + hbSize.Y then
			return
		end
		closePopup()
		local absPos, absSize = root.AbsolutePosition, root.AbsoluteSize
		local center = Vector2.new(absPos.X + absSize.X * 0.5, absPos.Y + absSize.Y * 0.5)
		root.Position = UDim2.fromOffset(center.X, center.Y)
		dragStart = Vector2.new(input.Position.X, input.Position.Y)
		dragStartCenter = center
		dragging = true
	end
end)

local function updateScale()
	local vp = gui.AbsoluteSize
	if vp.X <= 0 or vp.Y <= 0 then
		return
	end
	local s = math.min(1, (vp.X - 24) / WIN_W, (vp.Y - 24) / WIN_H)
	scaleObj.Scale = math.max(s, 0.4)
end

updateScale()
connect(gui:GetPropertyChangedSignal("AbsoluteSize"), function()
	updateScale()
	closePopup()
end)

--// PageUp menu toggle

connect(UserInputService.InputBegan, function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.PageUp then
		if UserInputService:GetFocusedTextBox() then
			return
		end
		setVisible(not visible)
	end
end)

--// Cursor keeper (menu usability only)

RunService:BindToRenderStep("SannyHook_Cursor", Enum.RenderPriority.Last.Value, function()
	if visible and forceCursor then
		if not UserInputService.MouseIconEnabled then
			UserInputService.MouseIconEnabled = true
		end
		if UserInputService.MouseBehavior ~= Enum.MouseBehavior.Default then
			UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		end
	end
end)

--// Initial state

setVisible(true)

--// Blox Fruits Farm logic (flight, fast attack, auto quest, ultima)

local HIT_DATA = "4676ac1a"

local farmState = {
	questPhase = "idle",
	questKey = nil,
	questAt = 0,
	lastStart = 0,
	lastAbandon = 0,
	travelAt = 0,
	flyTween = nil,
	flyGoal = nil,
	flyEndAt = 0,
	flyStartPos = nil,
	flyStartDist = 0,
	flyBestDist = 0,
	flyStartedAt = 0,
	flightBlockedUntil = 0,
	autoFlySpeed = 120,
	chestCollected = {},
	chestTarget = nil,
	chestPatrolIndex = 0,
	chestPatrolGoal = nil,
	fruitTries = {},
	fruitSkip = {},
	fruitFirstSeen = {},
	fruitTarget = nil,
	fruitAttemptAt = 0,
	statusFruitText = "Auto Fruit is OFF",
	manualActive = false,
	manualGoal = nil,
	hitId = nil,
	combo = 0,
	attackVariant = 0,
	hitCaptureInstalled = false,
	noFruits = false,
	auraNext = 0,
	auraPullNext = 0,
	ultimaWasOn = false,
	ultimaTarget = nil,
	ultimaAnchor = nil,
	ultimaQuestKey = nil,
	ultimaPhase = "idle",
	ultimaKills = 0,
	ultimaReq = 8,
	ultimaAlive = {},
	ultimaMob = nil,
	ultimaDesired = nil,
	ultimaInvokeAt = 0,
	ultimaWaitUntil = 0,
	ultimaLastStart = 0,
	lastWarn = 0,
	lastStatus = 0,
	sirenToken = 0,
	blissToken = 0,
	noclipOn = false,
	noclipChar = nil,
	noclipSaved = {},
	combatResolveAt = 0,
	combatStartedAt = 0,
	statusQuest = "none",
	statusMobs = 0,
	statusTarget = "none",
	statusFruits = 0,
	statusChests = 0,
	statusAura = 0,
	statusPhase = "idle",
}

local combatFramework = nil
local combatController = nil
local netAttack = nil
local netHit = nil
local sendHitsFunc = nil
local sendHitsResolveAt = 0
local encRemote = nil
local encRemoteId = nil
local netSeed = nil
local encResolveAt = 0
local netApiReady = false

local function resolveEncryptedNet()
	if os.clock() < encResolveAt then
		return
	end
	encResolveAt = os.clock() + 1
	local modules = ReplicatedStorage:FindFirstChild("Modules")
	local net = modules and modules:FindFirstChild("Net")
	if net and not netApiReady then
		local okNet, netApi = pcall(require, net)
		if okNet and type(netApi) == "table" and type(netApi.RemoteEvent) == "function" then
			pcall(function()
				netApi.RemoteEvent(netApi, "RegisterHit", true)
			end)
			netApiReady = true
		end
	end
	if net then
		local seedRemote = net:FindFirstChild("seed")
		if seedRemote and seedRemote:IsA("RemoteFunction") then
			local ok, seed = pcall(function()
				return seedRemote:InvokeServer()
			end)
			if ok and seed ~= nil then
				netSeed = seed
			end
		end
	end
	if not encRemote or not encRemote.Parent then
		encRemote = nil
		encRemoteId = nil
		for _, folderName in ipairs({ "Util", "Common", "Remotes", "Assets", "FX" }) do
			local folder = ReplicatedStorage:FindFirstChild(folderName)
			if folder then
				for _, obj in ipairs(folder:GetChildren()) do
					if obj:IsA("RemoteEvent") then
						local id = obj:GetAttribute("Id")
						if id ~= nil then
							encRemote = obj
							encRemoteId = id
							break
						end
					end
				end
			end
			if encRemote then
				break
			end
		end
		if not encRemote then
			pcall(function()
				for _, obj in ipairs(ReplicatedStorage:GetDescendants()) do
					if obj:IsA("RemoteEvent") then
						local id = obj:GetAttribute("Id")
						if id ~= nil then
							encRemote = obj
							encRemoteId = id
							break
						end
					end
				end
			end)
		end
	end
end

local function encryptedRegisterHit(primaryPart, hits)
	if not primaryPart or not hits or #hits == 0 then
		return
	end
	resolveEncryptedNet()
	if not encRemote or netSeed == nil then
		return
	end
	pcall(function()
		local encodedName = string.gsub("RE/RegisterHit", ".", function(ch)
			return string.char(bit32.bxor(string.byte(ch), math.floor(workspace:GetServerTimeNow() / 10 % 10) + 1))
		end)
		local key = bit32.bxor(encRemoteId + 909090, netSeed * 2)
		encRemote:FireServer(encodedName, key, primaryPart, hits)
	end)
end

local function resolveSendHits()
	if sendHitsFunc or os.clock() < sendHitsResolveAt then
		return
	end
	sendHitsResolveAt = os.clock() + 3
	if type(getsenv) ~= "function" then
		return
	end
	local ps = LocalPlayer:FindFirstChild("PlayerScripts")
	if not ps then
		return
	end
	for _, obj in ipairs(ps:GetDescendants()) do
		if obj:IsA("LocalScript") or obj:IsA("ModuleScript") then
			local ok, env = pcall(getsenv, obj)
			if ok and type(env) == "table" then
				local g = env._G
				if type(g) == "table" and type(g.SendHitsToServer) == "function" then
					sendHitsFunc = g.SendHitsToServer
					return
				end
				if type(env.SendHitsToServer) == "function" then
					sendHitsFunc = env.SendHitsToServer
					return
				end
			end
		end
	end
end

local function farmWarn(err)
	local now = os.clock()
	if now - farmState.lastWarn > 5 then
		farmState.lastWarn = now
		warn("[SannyHook] " .. tostring(err))
	end
end

local function getCharacter()
	local char = LocalPlayer.Character
	if not char then
		return nil, nil, nil
	end
	local hrp = char:FindFirstChild("HumanoidRootPart")
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hrp or not hum or hum.Health <= 0 then
		return nil, nil, nil
	end
	return char, hrp, hum
end

local function cancelFly()
	if farmState.flyTween then
		pcall(function()
			farmState.flyTween:Cancel()
		end)
		farmState.flyTween = nil
	end
	farmState.flyGoal = nil
	farmState.flyEndAt = 0
	farmState.flyStartPos = nil
	farmState.flyStartDist = 0
	farmState.flyBestDist = 0
	farmState.flyStartedAt = 0
end

local function flyTo(pos, speed)
	local _, hrp = getCharacter()
	if not hrp then
		cancelFly()
		return false
	end
	if os.clock() < farmState.flightBlockedUntil then
		return false
	end
	local dist = (hrp.Position - pos).Magnitude
	if dist <= 3 then
		cancelFly()
		return true
	end
	if farmState.flyTween then
		if farmState.flyGoal and (farmState.flyGoal - pos).Magnitude <= 5 then
			return false
		end
		cancelFly()
	end
	speed = math.clamp(tonumber(speed) or 150, 50, 10000)
	local duration = math.clamp(dist / speed, 0.08, 60)
	local ok, tween = pcall(function()
		return TweenService:Create(hrp, TweenInfo.new(duration, Enum.EasingStyle.Linear), { CFrame = CFrame.new(pos) })
	end)
	if not ok or not tween then
		return false
	end
	farmState.flyTween = tween
	farmState.flyGoal = pos
	farmState.flyEndAt = os.clock() + duration
	farmState.flyStartPos = hrp.Position
	farmState.flyStartDist = dist
	farmState.flyBestDist = dist
	farmState.flyStartedAt = os.clock()
	tween.Completed:Connect(function()
		if farmState.flyTween == tween then
			farmState.flyTween = nil
			farmState.flyGoal = nil
			farmState.flyStartPos = nil
			farmState.flyBestDist = 0
		end
	end)
	tween:Play()
	return false
end

local function travelTo(pos, speed, arriveDist)
	local _, hrp = getCharacter()
	if not hrp then
		cancelFly()
		return false
	end
	local d = (hrp.Position - pos).Magnitude
	if d <= (arriveDist or 5) then
		cancelFly()
		return true
	end
	flyTo(pos, speed)
	return false
end

local function setNoclip(on)
	local char = LocalPlayer.Character
	if not char then
		farmState.noclipOn = false
		return
	end
	if farmState.noclipChar ~= char then
		farmState.noclipChar = char
		farmState.noclipSaved = {}
	end
	for _, part in ipairs(char:GetDescendants()) do
		if part:IsA("BasePart") then
			if on then
				if farmState.noclipSaved[part] == nil then
					farmState.noclipSaved[part] = part.CanCollide
				end
				if part.CanCollide then
					part.CanCollide = false
				end
			else
				local saved = farmState.noclipSaved[part]
				if saved ~= nil then
					part.CanCollide = saved
					farmState.noclipSaved[part] = nil
				end
			end
		end
	end
	farmState.noclipOn = on
end

local function updateNoclip()
	local anyActive = farmState.manualActive
		or State["farm.ultima"] == true
		or State["farm.autoTp"] == true
		or State["farm.autoQuest"] == true
		or State["farm.autoChest"] == true
		or State["farm.autoFruit"] == true
		or State["farm.killAura"] == true
	local want = State["farm.noclip"] == true and (anyActive or farmState.flyTween ~= nil)
	if want then
		setNoclip(true)
	elseif farmState.noclipOn then
		setNoclip(false)
	end
end

local function touchPart(part)
	local _, hrp = getCharacter()
	if not hrp or not part then
		return
	end
	if type(firetouchinterest) == "function" then
		pcall(function()
			firetouchinterest(hrp, part, 0)
			firetouchinterest(hrp, part, 1)
		end)
	end
end

local function setNoFruitsAlert(active)
	active = active == true
	if farmState.noFruits == active then
		return
	end
	farmState.noFruits = active
	if noFruitsBanner then
		noFruitsBanner.Visible = active
	end
	farmState.sirenToken = farmState.sirenToken + 1
	local token = farmState.sirenToken
	if active then
		if sirenSound then
			local raw = tostring(State["farm.sirenId"] or "")
			local id = string.match(raw, "%d+") or "1555732147"
			sirenSound.SoundId = "rbxassetid://" .. id
			sirenSound.Volume = tonumber(State["farm.sirenVolume"]) or 2
			sirenSound.TimePosition = 0
			local ok = pcall(function()
				sirenSound:Play()
			end)
			if ok then
				task.delay(1, function()
					if token == farmState.sirenToken and sirenSound then
						pcall(function()
							sirenSound:Stop()
						end)
					end
				end)
			end
		end
	else
		if sirenSound then
			pcall(function()
				sirenSound:Stop()
			end)
		end
	end
end

local function stopBliss()
	farmState.blissToken = farmState.blissToken + 1
	if blissSound then
		pcall(function()
			blissSound:Stop()
		end)
	end
end

local function playBliss()
	if not blissSound then
		return
	end
	farmState.blissToken = farmState.blissToken + 1
	local token = farmState.blissToken
	local raw = tostring(State["farm.blissId"] or "")
	local id = string.match(raw, "%d+") or "135106210449794"
	blissSound.SoundId = "rbxassetid://" .. id
	blissSound.Volume = tonumber(State["farm.blissVolume"]) or 2
	blissSound.TimePosition = 0
	pcall(function()
		blissSound:Play()
	end)
	task.delay(3, function()
		if token == farmState.blissToken and blissSound then
			pcall(function()
				blissSound:Stop()
			end)
		end
	end)
end

local function getCommF()
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	return remotes and remotes:FindFirstChild("CommF_")
end

local function getLevel()
	local ok, level = pcall(function()
		local data = LocalPlayer:FindFirstChild("Data")
		local lv = data and data:FindFirstChild("Level")
		if lv then
			return tonumber(lv.Value) or 1
		end
		local stats = LocalPlayer:FindFirstChild("leaderstats")
		local lv2 = stats and stats:FindFirstChild("Level")
		if lv2 then
			return tonumber(lv2.Value) or 1
		end
		return 1
	end)
	return (ok and level) or 1
end

local function getCurrentSea()
	local placeId = game.PlaceId
	if placeId == 2753915549 or placeId == 85211729168715 then
		return 1
	elseif placeId == 4442272183 or placeId == 79091703265657 then
		return 2
	elseif placeId == 7449423635 or placeId == 100117331123089 then
		return 3
	end
	local level = getLevel()
	if level >= 1500 then
		return 3
	elseif level >= 700 then
		return 2
	end
	return 1
end

local function getMainGui()
	local ok, main = pcall(function()
		return LocalPlayer.PlayerGui:FindFirstChild("Main")
	end)
	return ok and main or nil
end

local function findQuestFrame()
	local main = getMainGui()
	if not main then
		return nil
	end
	local direct = main:FindFirstChild("Quest")
	if direct and (direct:IsA("GuiObject") or direct:IsA("ScreenGui")) then
		return direct
	end
	for _, d in ipairs(main:GetDescendants()) do
		if d.Name == "Quest" and d:IsA("GuiObject") then
			return d
		end
	end
	return nil
end

local function isQuestVisible()
	local quest = findQuestFrame()
	if not quest then
		return false
	end
	local ok, vis = pcall(function()
		return quest.Visible == true
	end)
	return ok and vis == true
end

local function getQuestTexts()
	local texts = {}
	local quest = findQuestFrame()
	if not quest then
		return texts
	end
	pcall(function()
		for _, d in ipairs(quest:GetDescendants()) do
			if (d:IsA("TextLabel") or d:IsA("TextButton") or d:IsA("TextBox")) and type(d.Text) == "string" and d.Text ~= "" then
				texts[#texts + 1] = d.Text
			end
		end
	end)
	return texts
end

local function getQuestTitleText()
	local quest = findQuestFrame()
	if not quest then
		return nil
	end
	local container = quest:FindFirstChild("Container")
	local questTitle = container and container:FindFirstChild("QuestTitle")
	local title = questTitle and questTitle:FindFirstChild("Title")
	if title and type(title.Text) == "string" and title.Text ~= "" then
		return title.Text
	end
	for _, text in ipairs(getQuestTexts()) do
		local lower = string.lower(text)
		if string.find(lower, "defeat", 1, true) or string.find(lower, "slay", 1, true) or string.find(lower, "hunt", 1, true) or string.find(lower, "kill", 1, true) then
			return text
		end
	end
	return nil
end

local function matchQuestInText(text)
	if type(text) ~= "string" or text == "" then
		return nil
	end
	local lower = string.lower(text)
	local best, bestLen = nil, 0
	for _, q in ipairs(QUESTS) do
		local mobLower = string.lower(q.mob)
		if string.find(lower, mobLower, 1, true) and #q.mob > bestLen then
			best, bestLen = q, #q.mob
		end
	end
	return best
end

local function detectActiveQuest()
	if not isQuestVisible() then
		return nil
	end
	local title = getQuestTitleText()
	local matched = matchQuestInText(title)
	if matched then
		return matched
	end
	for _, text in ipairs(getQuestTexts()) do
		local q = matchQuestInText(text)
		if q then
			return q
		end
	end
	return nil
end

local function getDesiredQuest()
	local mode = State["farm.questMode"] or "Auto (Best for Level)"
	if mode == "Current Quest" then
		local active = detectActiveQuest()
		if active then
			return active
		end
	elseif mode == "Manual" then
		local label = State["farm.manualQuest"]
		for _, q in ipairs(QUESTS) do
			if q.label == label then
				return q
			end
		end
	end
	local sea = getCurrentSea()
	local level = getLevel()
	local best = nil
	for _, q in ipairs(QUESTS) do
		if q.sea == sea and q.level <= level then
			if not best or q.level >= best.level then
				best = q
			end
		end
	end
	if not best then
		for _, q in ipairs(QUESTS) do
			if q.sea == sea then
				best = q
				break
			end
		end
	end
	return best or QUESTS[1]
end

local function getAliveQuestMobs(mobName)
	local list = {}
	local enemies = workspace:FindFirstChild("Enemies")
	if not enemies or not mobName then
		return list
	end
	local lower = string.lower(mobName)
	for _, model in ipairs(enemies:GetChildren()) do
		if model:IsA("Model") and string.lower(model.Name) == lower then
			local hum = model:FindFirstChildOfClass("Humanoid")
			local part = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
			if hum and hum.Health > 0 and part and part:IsA("BasePart") then
				list[#list + 1] = model
			end
		end
	end
	return list
end

local function getMobSpawn(mobName)
	local origin = workspace:FindFirstChild("_WorldOrigin")
	local spawns = origin and origin:FindFirstChild("EnemySpawns")
	if not spawns or not mobName then
		return nil
	end
	local lower = string.lower(mobName)
	for _, sp in ipairs(spawns:GetChildren()) do
		if sp:IsA("BasePart") then
			local name = string.lower(sp.Name)
			if name == lower or string.find(name, lower, 1, true) then
				return sp
			end
		end
	end
	return nil
end

local function handleAutoQuest(now, hrp)
	local desired = getDesiredQuest()
	if not desired then
		return false
	end
	if isQuestVisible() then
		local active = detectActiveQuest()
		local title = getQuestTitleText()
		farmState.questPhase = "idle"
		farmState.questKey = nil
		farmState.statusQuest = active and active.label or tostring(title or "active quest")
		return false
	end

	local key = desired.id .. "#" .. tostring(desired.tier)
	if farmState.questKey ~= key then
		farmState.questKey = key
		farmState.questPhase = "fly"
		farmState.questAt = 0
	end
	if farmState.questPhase == "idle" then
		if now - farmState.lastStart < 2 then
			return false
		end
		farmState.questPhase = "fly"
	end
	local speed = farmState.autoFlySpeed or 120
	if farmState.questPhase == "fly" then
		local goal = Vector3.new(desired.x, desired.y + 3, desired.z)
		local arrived = travelTo(goal, speed, 8)
		farmState.statusPhase = "flying to quest NPC"
		farmState.statusTarget = desired.mob .. " NPC"
		if arrived then
			farmState.questPhase = "invoke"
			farmState.questAt = now + 0.2
		end
		return true
	elseif farmState.questPhase == "invoke" then
		if now < farmState.questAt then
			return true
		end
		if now - farmState.lastStart < 2 then
			return true
		end
		local commF = getCommF()
		if commF then
			farmState.lastStart = now
			farmState.statusPhase = "starting quest " .. desired.label
			pcall(function()
				commF:InvokeServer("StartQuest", desired.id, desired.tier)
			end)
		end
		farmState.questPhase = "idle"
		farmState.questAt = 0
		return true
	end
	return false
end

local function getFruitPart(inst)
	if not inst or not inst.Parent then
		return nil
	end
	local handle = inst:FindFirstChild("Handle")
	if handle and handle:IsA("BasePart") then
		return handle
	end
	if inst:IsA("Model") then
		local primary = inst.PrimaryPart
		if primary and primary:IsA("BasePart") then
			return primary
		end
		local part = inst:FindFirstChildWhichIsA("BasePart", true)
		if part then
			return part
		end
	end
	return nil
end

local function isFruitInst(inst)
	if not inst:IsA("Tool") then
		return false
	end
	if not (string.find(inst.Name, "Fruit", 1, true) or inst:FindFirstChild("Fruit")) then
		return false
	end
	local handle = inst:FindFirstChild("Handle")
	return handle ~= nil and handle:IsA("BasePart")
end

local function formatAge(seconds)
	seconds = math.max(0, math.floor((tonumber(seconds) or 0) + 0.5))
	if seconds < 60 then
		return tostring(seconds) .. "s ago"
	end
	return string.format("%dm %ds ago", math.floor(seconds / 60), seconds % 60)
end

local function getGroundFruits()
	local list = {}
	local function scan(parent)
		if not parent then
			return
		end
		for _, inst in ipairs(parent:GetChildren()) do
			if isFruitInst(inst) then
				local part = getFruitPart(inst)
				if part and part.Parent then
					list[#list + 1] = { inst = inst, part = part }
				end
			end
		end
	end
	scan(workspace)
	for _, folderName in ipairs({ "Fruits", "Fruit", "FruitSpawns", "AppleSpawner" }) do
		local folder = workspace:FindFirstChild(folderName)
		if folder and folder ~= workspace then
			scan(folder)
		end
	end
	return list
end

local function handleAutoFruit(now, hrp)
	local fruits = getGroundFruits()
	farmState.statusFruits = #fruits
	for inst in pairs(farmState.fruitTries) do
		if not inst.Parent then
			farmState.fruitTries[inst] = nil
			farmState.fruitSkip[inst] = nil
		end
	end
	for inst in pairs(farmState.fruitFirstSeen) do
		if not inst.Parent then
			farmState.fruitFirstSeen[inst] = nil
		end
	end
	local newestAge = nil
	for _, f in ipairs(fruits) do
		if not farmState.fruitFirstSeen[f.inst] then
			farmState.fruitFirstSeen[f.inst] = now
		end
		local age = now - farmState.fruitFirstSeen[f.inst]
		if not newestAge or age < newestAge then
			newestAge = age
		end
	end
	if #fruits == 0 then
		farmState.fruitTarget = nil
		farmState.statusFruitText = "Ground fruits: 0  //  NO FRUITS"
		setNoFruitsAlert(true)
		return false
	end
	setNoFruitsAlert(false)

	local target = farmState.fruitTarget
	local valid = false
	if target then
		for _, f in ipairs(fruits) do
			if f.inst == target.inst then
				target = f
				valid = true
				break
			end
		end
	end
	if not valid then
		target = nil
		local bestD = math.huge
		for _, f in ipairs(fruits) do
			local skipUntil = farmState.fruitSkip[f.inst]
			if not (skipUntil and now < skipUntil) then
				local d = (f.part.Position - hrp.Position).Magnitude
				if d < bestD then
					bestD = d
					target = f
				end
			end
		end
		farmState.fruitTarget = target
	end
	local targetText = "none"
	if target then
		local targetAge = now - (farmState.fruitFirstSeen[target.inst] or now)
		targetText = tostring(target.inst.Name) .. " (" .. formatAge(targetAge) .. ")"
	end
	farmState.statusFruitText = string.format("Ground fruits: %d  //  Newest: %s  //  Target: %s", #fruits, formatAge(newestAge or 0), targetText)
	if not target then
		return false
	end
	if now < farmState.fruitAttemptAt then
		return true
	end
	local delay = math.clamp(tonumber(State["farm.fruitDelay"]) or 150, 50, 2000) / 1000
	local speed = farmState.autoFlySpeed or 120
	local goal = target.part.Position + Vector3.new(0, 3, 0)
	local arrived = travelTo(goal, speed, 6)
	farmState.statusTarget = tostring(target.inst.Name) .. (arrived and " (arrived)" or " (flying)")
	if arrived then
		touchPart(target.part)
		local tries = (farmState.fruitTries[target.inst] or 0) + 1
		farmState.fruitTries[target.inst] = tries
		if tries >= 4 then
			pcall(function()
				target.part.CFrame = hrp.CFrame
			end)
		end
		if tries > 15 then
			farmState.fruitSkip[target.inst] = now + 15
			farmState.fruitTarget = nil
		end
		farmState.fruitAttemptAt = now + delay
	end
	return true
end

local function isChestName(name)
	if type(name) ~= "string" then
		return false
	end
	local lower = string.lower(name)
	if string.find(lower, "spawn", 1, true) then
		return false
	end
	return string.find(lower, "chest", 1, true) ~= nil
end

local function getInstPos(inst, part)
	if inst and inst:IsA("Model") then
		local ok, pivot = pcall(function()
			return inst:GetPivot()
		end)
		if ok and pivot then
			return pivot.Position
		end
	end
	return part and part.Position or Vector3.zero
end

local function getChestTargets()
	local list = {}
	local seen = {}
	local function addInst(inst)
		if not inst or seen[inst] then
			return
		end
		seen[inst] = true
		if inst:GetAttribute("IsDisabled") == true then
			return
		end
		local part = nil
		if inst:IsA("BasePart") then
			if inst.Transparency < 1 then
				part = inst
			end
		elseif inst:IsA("Model") then
			part = inst.PrimaryPart or inst:FindFirstChild("Handle") or inst:FindFirstChildWhichIsA("BasePart", true)
			if part and not part:IsA("BasePart") then
				part = nil
			end
		end
		if part and part.Parent then
			list[#list + 1] = { inst = inst, part = part, pos = getInstPos(inst, part) }
		end
	end
	local function scan(parent)
		if not parent then
			return
		end
		for _, inst in ipairs(parent:GetChildren()) do
			if (inst:IsA("BasePart") or inst:IsA("Model")) and isChestName(inst.Name) then
				addInst(inst)
			end
		end
	end
	scan(workspace)
	for _, folderName in ipairs({ "Chests", "ChestModels", "Chest", "ChestFolder" }) do
		local folder = workspace:FindFirstChild(folderName)
		if folder then
			scan(folder)
		end
	end
	pcall(function()
		for _, tag in ipairs({ "_ChestTagged", "Chest", "Chests" }) do
			for _, inst in ipairs(CollectionService:GetTagged(tag)) do
				if inst:IsA("BasePart") or inst:IsA("Model") then
					addInst(inst)
				end
			end
		end
	end)
	return list
end

local function handleAutoChest(now, hrp)
	local chests = getChestTargets()
	farmState.statusChests = #chests
	for inst, t in pairs(farmState.chestCollected) do
		if not inst.Parent or now - t > 20 then
			farmState.chestCollected[inst] = nil
		end
	end
	local target = farmState.chestTarget
	local valid = false
	if target then
		for _, c in ipairs(chests) do
			if c.inst == target.inst and not farmState.chestCollected[c.inst] then
				target = c
				valid = true
				break
			end
		end
	end
	if not valid then
		target = nil
		local bestD = math.huge
		for _, c in ipairs(chests) do
			if not farmState.chestCollected[c.inst] then
				local d = (c.pos - hrp.Position).Magnitude
				if d < bestD then
					bestD = d
					target = c
				end
			end
		end
		farmState.chestTarget = target
	end
	if not target then
		-- Endless patrol: keep flying between islands so chests keep loading and respawning.
		local sea = getCurrentSea()
		local seaIslands = {}
		for _, island in ipairs(ISLANDS) do
			if island.sea == sea then
				seaIslands[#seaIslands + 1] = island
			end
		end
		if #seaIslands == 0 then
			return false
		end
		local speed = farmState.autoFlySpeed or 120
		if not farmState.chestPatrolGoal then
			farmState.chestPatrolIndex = (farmState.chestPatrolIndex % #seaIslands) + 1
			local island = seaIslands[farmState.chestPatrolIndex]
			farmState.chestPatrolGoal = island.pos + Vector3.new(0, 25, 0)
			farmState.statusTarget = "Patrol: " .. island.name
		end
		local arrived = travelTo(farmState.chestPatrolGoal, speed, 12)
		farmState.statusPhase = "Auto Chest patrolling"
		if arrived then
			farmState.chestPatrolGoal = nil
		end
		return true
	end
	farmState.chestPatrolGoal = nil
	if now < farmState.travelAt then
		return true
	end
	local delay = math.clamp(tonumber(State["farm.chestDelay"]) or 250, 50, 2000) / 1000
	local speed = farmState.autoFlySpeed or 120
	local goal = target.pos + Vector3.new(0, 3, 0)
	local arrived = travelTo(goal, speed, 6)
	farmState.statusTarget = "Chest " .. (arrived and "(arrived)" or "(flying)")
	if arrived then
		touchPart(target.part)
		farmState.chestCollected[target.inst] = now
		farmState.chestTarget = nil
		farmState.travelAt = now + delay
	end
	return true
end

local function handleAutoTp(now, hrp)
	local active = detectActiveQuest() or getDesiredQuest()
	if not active then
		farmState.statusTarget = "none"
		return false
	end
	farmState.statusQuest = active.label
	local mobs = getAliveQuestMobs(active.mob)
	farmState.statusMobs = #mobs
	local speed = farmState.autoFlySpeed or 120
	if #mobs == 0 then
		local spawn = getMobSpawn(active.mob)
		if spawn then
			local goal = spawn.Position + Vector3.new(0, 8, 0)
			travelTo(goal, speed, 8)
			farmState.statusTarget = "Spawn: " .. active.mob
		else
			farmState.statusTarget = "Waiting for " .. active.mob
		end
		return true
	end
	local target = farmState.tpTarget
	local valid = false
	if target and target.Parent then
		local hum = target:FindFirstChildOfClass("Humanoid")
		local part = target:FindFirstChild("HumanoidRootPart")
		if hum and hum.Health > 0 and part then
			valid = true
		end
	end
	if not valid then
		local best, bestD = nil, math.huge
		for _, model in ipairs(mobs) do
			local part = model:FindFirstChild("HumanoidRootPart")
			if part then
				local d = (part.Position - hrp.Position).Magnitude
				if d < bestD then
					best, bestD = model, d
				end
			end
		end
		target = best
		farmState.tpTarget = target
	end
	if not target then
		return false
	end
	local part = target:FindFirstChild("HumanoidRootPart")
	if part then
		local goal = part.Position + Vector3.new(0, 5, 0)
		local arrived = travelTo(goal, speed, 8)
		farmState.statusTarget = target.Name .. (arrived and " (arrived)" or " (flying)")
		return true
	end
	return false
end

local function getEnemiesInRadius(center, radius, onlyName)
	local list = {}
	local enemies = workspace:FindFirstChild("Enemies")
	if not enemies then
		return list
	end
	local wanted = onlyName and string.lower(tostring(onlyName)) or nil
	for _, model in ipairs(enemies:GetChildren()) do
		if model:IsA("Model") then
			local match = true
			if wanted and wanted ~= "" then
				match = string.lower(model.Name) == wanted
			end
			local hum = model:FindFirstChildOfClass("Humanoid")
			local part = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
			if match and hum and hum.Health > 0 and part and part:IsA("BasePart") then
				if (part.Position - center).Magnitude <= radius then
					local head = model:FindFirstChild("Head") or part
					list[#list + 1] = { model = model, hum = hum, part = part, head = head, isPlayer = false }
				end
			end
		end
	end
	return list
end

local function getAuraTargets(hrp, radius)
	local targets = getEnemiesInRadius(hrp.Position, radius)
	if State["farm.auraPlayers"] == true then
		for _, player in ipairs(Players:GetPlayers()) do
			if player ~= LocalPlayer and player.Character then
				local model = player.Character
				local hum = model:FindFirstChildOfClass("Humanoid")
				local part = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
				if hum and hum.Health > 0 and part and part:IsA("BasePart") and (part.Position - hrp.Position).Magnitude <= radius then
					local head = model:FindFirstChild("Head") or part
					targets[#targets + 1] = { model = model, hum = hum, part = part, head = head, isPlayer = true }
				end
			end
		end
	end
	return targets
end

local function getHitPart(model)
	if not model then
		return nil
	end
	return model:FindFirstChild("ModelHitbox")
		or model:FindFirstChild("UpperTorso")
		or model:FindFirstChild("Head")
		or model:FindFirstChild("HumanoidRootPart")
		or model.PrimaryPart
		or model:FindFirstChildWhichIsA("BasePart", true)
end

local function pullMobsToAnchor(anchor, targets)
	pcall(function()
		sethiddenproperty(LocalPlayer, "SimulationRadius", 1e9)
	end)
	local count = 0
	for _, t in ipairs(targets) do
		if count >= 150 then
			break
		end
		if not t.isPlayer then
			count = count + 1
			local angle = count * 2.399963
			local ring = 1.5 + (count % 3) * 0.8
			local pos = anchor + Vector3.new(math.cos(angle) * ring, 0, math.sin(angle) * ring)
			pcall(function()
				local part = t.part
				part.CFrame = CFrame.new(pos, anchor)
				part.AssemblyLinearVelocity = Vector3.zero
				part.CanCollide = false
				if part.Size.X < 30 then
					part.Size = Vector3.new(30, 30, 30)
					part.Transparency = 0.85
				end
				if t.hum then
					t.hum.WalkSpeed = 0
					t.hum.JumpPower = 0
				end
			end)
		end
	end
end

local hitCaptureOld = nil

local function installHitCapture()
	if farmState.hitCaptureInstalled or not netHit then
		return
	end
	if not (hookmetamethod and getnamecallmethod and checkcaller and newcclosure) then
		return
	end
	farmState.hitCaptureInstalled = true
	local ok = pcall(function()
		hitCaptureOld = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
			if not checkcaller() and getnamecallmethod() == "FireServer" and self == netHit then
				local a = table.pack(...)
				if a[4] ~= nil then
					farmState.hitId = a[4]
				elseif a.n == 1 and type(a[1]) == "string" then
					farmState.hitId = a[1]
				end
			end
			return hitCaptureOld(self, ...)
		end))
	end)
	if not ok then
		farmState.hitCaptureInstalled = false
	end
end

local function resolveCombat()
	if not combatFramework then
		local ps = LocalPlayer:FindFirstChild("PlayerScripts")
		local cf = ps and ps:FindFirstChild("CombatFramework")
		if not cf then
			cf = ReplicatedStorage:FindFirstChild("CombatFramework")
		end
		if cf then
			local ok, mod = pcall(require, cf)
			if ok and type(mod) == "table" then
				combatFramework = mod
			end
		end
	end
	if combatFramework and not combatController then
		pcall(function()
			combatController = combatFramework.activeController
		end)
		if not combatController and type(debug) == "table" and type(debug.getupvalues) == "function" then
			pcall(function()
				for _, v in pairs(debug.getupvalues(combatFramework)) do
					if type(v) == "table" and rawget(v, "activeController") then
						combatController = v.activeController
						break
					end
				end
			end)
		end
	end
	if not netAttack or not netHit then
		local modules = ReplicatedStorage:FindFirstChild("Modules")
		local net = modules and modules:FindFirstChild("Net")
		if not net then
			net = ReplicatedStorage:FindFirstChild("Net")
		end
		if net then
			netAttack = net:FindFirstChild("RE/RegisterAttack") or netAttack
			netHit = net:FindFirstChild("RE/RegisterHit") or netHit
		end
	end
	if netHit and not farmState.hitCaptureInstalled then
		pcall(installHitCapture)
	end
	if netHit and farmState.combatStartedAt == 0 then
		farmState.combatStartedAt = os.clock()
	end
end

local function ensureCombat()
	pcall(resolveSendHits)
	pcall(resolveEncryptedNet)
	if (not combatFramework or not combatController or not netAttack or not netHit or not farmState.hitId) and os.clock() >= farmState.combatResolveAt then
		farmState.combatResolveAt = os.clock() + 1
		pcall(resolveCombat)
	end
	if netHit and not farmState.hitId and farmState.combatStartedAt > 0 and os.clock() - farmState.combatStartedAt > 2 then
		local ok, id = pcall(function()
			local thread = coroutine.running()
			return tostring(LocalPlayer.UserId):sub(2, 4) .. tostring(thread):sub(11, 15)
		end)
		if ok and type(id) == "string" and #id >= 6 then
			farmState.hitId = id
			pcall(function()
				netHit:FireServer(id)
			end)
		end
	end
end

local function getAuraWeapon(char)
	local current = char:FindFirstChildOfClass("Tool")
	if current then
		local tip = current.ToolTip
		if tip == "Melee" or tip == "Sword" then
			return current
		end
	end
	local backpack = LocalPlayer:FindFirstChild("Backpack")
	local best = nil
	local fallback = nil
	if backpack then
		for _, tool in ipairs(backpack:GetChildren()) do
			if tool:IsA("Tool") then
				local tip = tool.ToolTip
				if tip == "Melee" or tip == "Sword" then
					best = tool
					break
				elseif not fallback and tip ~= "Blox Fruit" and tip ~= "Gun" then
					fallback = tool
				end
			end
		end
	end
	local chosen = best or fallback
	if chosen then
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum then
			pcall(function()
				hum:EquipTool(chosen)
			end)
		end
		return chosen
	end
	return current
end

local function performFastAttack(char, targets, radius)
	if not char or not targets or #targets == 0 then
		return
	end
	local tool = getAuraWeapon(char)
	if combatController then
		pcall(function()
			combatController.attacking = false
			combatController.blocking = false
			combatController.timeToNextAttack = 0
			combatController.timeToNextBlock = 0
			combatController.increment = 3
			combatController.hitboxMagnitude = math.max(tonumber(radius) or 60, 60)
		end)
	end
	local primaryModel = nil
	local primaryPart = nil
	local primaryHead = nil
	local allParts = {}
	local compactOthers = {}
	local hrpTable = {}
	for _, t in ipairs(targets) do
		local model = t.model
		if model and model.Parent then
			local hitPart = getHitPart(model) or t.head or t.part
			if not primaryModel then
				primaryModel = model
				primaryPart = hitPart
				primaryHead = model:FindFirstChild("Head") or hitPart
			end
			local added = false
			for _, part in ipairs(model:GetChildren()) do
				if part:IsA("BasePart") then
					allParts[#allParts + 1] = { model, part }
					added = true
				end
			end
			if not added and hitPart and hitPart.Parent then
				allParts[#allParts + 1] = { model, hitPart }
			end
			if model ~= primaryModel and hitPart then
				compactOthers[#compactOthers + 1] = { model, hitPart }
			end
			local root = model:FindFirstChild("HumanoidRootPart")
			if root then
				hrpTable[#hrpTable + 1] = { model, root }
			end
		end
	end
	if primaryPart and #allParts > 0 then
		local hitId = farmState.hitId
		if not hitId then
			local ok, generated = pcall(function()
				return tostring(LocalPlayer.UserId):sub(2, 4) .. tostring(coroutine.running()):sub(11, 15)
			end)
			if ok then
				hitId = generated
			end
		end
		farmState.attackVariant = (farmState.attackVariant % 4) + 1
		local variant = farmState.attackVariant
		if sendHitsFunc then
			pcall(function()
				sendHitsFunc(primaryHead or primaryPart, allParts)
			end)
		end
		if variant == 1 and netAttack and netHit then
			-- BanHub style: primary hit part + compact list of other mobs
			pcall(function()
				netAttack:FireServer(0.4)
				netHit:FireServer(primaryPart, compactOthers)
			end)
		elseif variant == 2 and netAttack and netHit then
			-- Q-style: primary Head + HumanoidRootPart table for every target
			pcall(function()
				netAttack:FireServer(0)
				netHit:FireServer(primaryHead or primaryPart, hrpTable)
			end)
		elseif variant == 3 and netAttack and netHit then
			-- Kaitun style: all body parts + session id
			pcall(function()
				netAttack:FireServer()
				netHit:FireServer(primaryHead or primaryPart, allParts, {}, hitId)
			end)
			if hitId then
				for _, t in ipairs(targets) do
					local part = t.head or t.part
					if part and part.Parent then
						pcall(function()
							netHit:FireServer(part, {}, nil, hitId)
						end)
					end
				end
			end
		else
			-- Encrypted RegisterHit through the RemoteEvent with an Id attribute
			encryptedRegisterHit(primaryHead or primaryPart, allParts)
		end
	end
	local leftClick = tool and tool:FindFirstChild("LeftClickRemote")
	if leftClick then
		local hrp = char:FindFirstChild("HumanoidRootPart")
		if hrp then
			for _, t in ipairs(targets) do
				local part = t.head or t.part
				if part and part.Parent then
					local dir = part.Position - hrp.Position
					if dir.Magnitude > 0.01 then
						pcall(function()
							leftClick:FireServer(dir.Unit, 1)
						end)
					end
				end
			end
		end
	end
	if tool then
		pcall(function()
			tool:Activate()
		end)
	end
	if not visible then
		if VirtualUser then
			pcall(function()
				VirtualUser:CaptureController()
				VirtualUser:ClickButton1(Vector2.new(1280, 672))
			end)
		end
		if type(mouse1click) == "function" then
			pcall(mouse1click)
		end
	end
end

local function updateKillAura(now, char, hrp)
	if State["farm.killAura"] ~= true then
		farmState.auraNext = 0
		return
	end
	ensureCombat()
	local radius = math.clamp(tonumber(State["farm.auraRadius"]) or 600, 50, 5000)
	local targets = getAuraTargets(hrp, radius)
	farmState.statusAura = #targets
	if #targets == 0 then
		return
	end
	if State["farm.auraPull"] == true and now >= farmState.auraPullNext then
		farmState.auraPullNext = now + 0.1
		pullMobsToAnchor(hrp.Position, targets)
	end
	if State["farm.auraAutoAttack"] ~= true then
		return
	end
	local delay = math.clamp(tonumber(State["farm.auraDelay"]) or 100, 30, 1000) / 1000
	if now < farmState.auraNext then
		return
	end
	farmState.auraNext = now + delay
	performFastAttack(char, targets, radius)
end

local function getRequiredKills()
	local title = getQuestTitleText() or ""
	if type(title) == "string" and title ~= "" then
		local n = tonumber(string.match(title, "[Dd]efeat%s+(%d+)")) or tonumber(string.match(title, "(%d+)%s*[Mm]obs?"))
		if n and n > 0 and n < 100 then
			return n
		end
	end
	return 8
end

local function handleUltima(now, char, hrp)
	ensureCombat()
	local speed = farmState.autoFlySpeed or 120
	local height = math.clamp(tonumber(State["farm.ultimaHeight"]) or 20, 5, 150)
	local radius = math.clamp(tonumber(State["farm.ultimaRadius"]) or 600, 100, 5000)
	local attackDelay = math.clamp(tonumber(State["farm.ultimaAttackDelay"]) or 80, 30, 1000) / 1000
	local desired = getDesiredQuest()
	if not desired then
		return
	end

	-- Starting a quest: fly to NPC -> invoke StartQuest -> wait for it to register
	if farmState.ultimaPhase == "fly_npc" or farmState.ultimaPhase == "invoke" or farmState.ultimaPhase == "wait_quest" then
		local q = farmState.ultimaDesired or desired
		if farmState.ultimaPhase == "fly_npc" then
			local goal = Vector3.new(q.x, q.y + 3, q.z)
			local arrived = travelTo(goal, speed, 8)
			farmState.statusPhase = "ULTIMA flying to quest NPC"
			farmState.statusTarget = q.mob .. " NPC"
			if arrived then
				farmState.ultimaPhase = "invoke"
				farmState.ultimaInvokeAt = now + 0.2
			end
			return
		elseif farmState.ultimaPhase == "invoke" then
			if now < farmState.ultimaInvokeAt then
				return
			end
			local commF = getCommF()
			if commF then
				farmState.ultimaLastStart = now
				farmState.statusPhase = "ULTIMA starting quest " .. q.label
				pcall(function()
					commF:InvokeServer("StartQuest", q.id, q.tier)
				end)
			end
			farmState.ultimaPhase = "wait_quest"
			farmState.ultimaWaitUntil = now + 1.0
			return
		elseif farmState.ultimaPhase == "wait_quest" then
			if now < farmState.ultimaWaitUntil then
				return
			end
			-- Trust the StartQuest call: even if the quest UI is hard to read, farm the requested mob.
			farmState.ultimaPhase = "farm"
			farmState.ultimaQuestKey = q.label
			farmState.ultimaMob = q.mob
			farmState.ultimaKills = 0
			farmState.ultimaAlive = {}
			farmState.ultimaReq = getRequiredKills()
			farmState.ultimaTarget = nil
			farmState.ultimaAnchor = nil
			farmState.statusPhase = "ULTIMA farming " .. tostring(q.mob)
			return
		end
	end

	-- Quest finished: wait briefly for the UI, then take the next quest
	if farmState.ultimaPhase == "wait_complete" then
		if not isQuestVisible() or now >= farmState.ultimaWaitUntil then
			farmState.ultimaPhase = "fly_npc"
			farmState.ultimaDesired = getDesiredQuest()
			farmState.ultimaKills = 0
			farmState.ultimaAlive = {}
			farmState.ultimaTarget = nil
			farmState.ultimaAnchor = nil
			farmState.ultimaQuestKey = nil
			farmState.ultimaMob = nil
		end
		return
	end

	-- Idle: adopt the current quest if there is one, otherwise start the best quest for the level
	if farmState.ultimaPhase == "idle" or not farmState.ultimaMob then
		local active = detectActiveQuest()
		if active and isQuestVisible() then
			farmState.ultimaPhase = "farm"
			farmState.ultimaQuestKey = active.label
			farmState.ultimaMob = active.mob
			farmState.ultimaKills = 0
			farmState.ultimaAlive = {}
			farmState.ultimaReq = getRequiredKills()
			farmState.ultimaTarget = nil
			farmState.ultimaAnchor = nil
			farmState.statusPhase = "ULTIMA farming " .. tostring(active.mob)
		else
			farmState.ultimaPhase = "fly_npc"
			farmState.ultimaDesired = desired
			farmState.ultimaKills = 0
			farmState.ultimaAlive = {}
			farmState.ultimaTarget = nil
			farmState.ultimaAnchor = nil
			farmState.ultimaQuestKey = nil
			farmState.ultimaMob = nil
			return
		end
	end

	-- Farm phase
	local active = detectActiveQuest()
	if active and isQuestVisible() and active.label ~= farmState.ultimaQuestKey then
		-- Quest was changed manually while ULTIMA was running: adopt it
		farmState.ultimaQuestKey = active.label
		farmState.ultimaMob = active.mob
		farmState.ultimaKills = 0
		farmState.ultimaAlive = {}
		farmState.ultimaReq = getRequiredKills()
		farmState.ultimaTarget = nil
		farmState.ultimaAnchor = nil
	end

	local mobName = farmState.ultimaMob or desired.mob
	local questLabel = farmState.ultimaQuestKey or desired.label
	farmState.statusQuest = questLabel
	local mobs = getAliveQuestMobs(mobName)
	farmState.statusMobs = #mobs

	-- Count kills by watching quest mobs disappear from the alive set
	local currentSet = {}
	for _, model in ipairs(mobs) do
		currentSet[model] = true
	end
	for model in pairs(farmState.ultimaAlive) do
		if not currentSet[model] then
			farmState.ultimaKills = farmState.ultimaKills + 1
		end
	end
	farmState.ultimaAlive = currentSet

	local req = farmState.ultimaReq or 8
	if farmState.ultimaKills >= req then
		farmState.ultimaPhase = "wait_complete"
		farmState.ultimaWaitUntil = now + 1.5
		farmState.statusPhase = string.format("ULTIMA quest complete %d/%d", farmState.ultimaKills, req)
		return
	end

	if #mobs == 0 then
		farmState.ultimaTarget = nil
		farmState.ultimaAnchor = nil
		local spawn = getMobSpawn(mobName)
		local goal
		if spawn then
			goal = spawn.Position + Vector3.new(0, height, 0)
			farmState.statusTarget = "Spawn: " .. mobName
			farmState.statusPhase = "ULTIMA flying to spawn"
		else
			local qref = active or desired
			goal = Vector3.new(qref.x, qref.y + height, qref.z)
			farmState.statusTarget = "Quest area: " .. mobName
			farmState.statusPhase = "ULTIMA waiting for mobs"
		end
		travelTo(goal, speed, 8)
		return
	end

	local target = farmState.ultimaTarget
	local valid = false
	if target and target.Parent then
		local hum = target:FindFirstChildOfClass("Humanoid")
		local part = target:FindFirstChild("HumanoidRootPart")
		if hum and hum.Health > 0 and part then
			valid = true
		end
	end
	if not valid then
		local best, bestD = nil, math.huge
		for _, model in ipairs(mobs) do
			local part = model:FindFirstChild("HumanoidRootPart")
			if part then
				local d = (part.Position - hrp.Position).Magnitude
				if d < bestD then
					best, bestD = model, d
				end
			end
		end
		target = best
		farmState.ultimaTarget = target
		farmState.ultimaAnchor = nil
	end
	if not target then
		return
	end
	local targetPart = target:FindFirstChild("HumanoidRootPart")
	if not targetPart then
		return
	end
	if not farmState.ultimaAnchor then
		farmState.ultimaAnchor = targetPart.Position
	end
	local anchor = farmState.ultimaAnchor
	if (targetPart.Position - anchor).Magnitude > 60 then
		anchor = targetPart.Position
		farmState.ultimaAnchor = anchor
	end

	local hoverPos = anchor + Vector3.new(0, height, 0)
	local arrived = travelTo(hoverPos, speed, 6)
	farmState.statusTarget = target.Name .. (arrived and " (hover)" or " (flying)")
	farmState.statusPhase = string.format("ULTIMA farm %d/%d // %s", farmState.ultimaKills, req, arrived and "attacking" or "flying")

	if now >= farmState.auraPullNext then
		farmState.auraPullNext = now + 0.1
		local pullList = getEnemiesInRadius(anchor, radius, mobName)
		farmState.statusAura = #pullList
		pullMobsToAnchor(anchor, pullList)
	end

	if arrived and now >= farmState.auraNext then
		farmState.auraNext = now + attackDelay
		local attackTargets = getEnemiesInRadius(anchor, math.min(radius, 250), mobName)
		if #attackTargets == 0 then
			attackTargets = getEnemiesInRadius(anchor, radius, mobName)
		end
		if #attackTargets > 0 then
			performFastAttack(char, attackTargets, math.max(120, radius))
		end
	end
end

local function getFruitIntervalSeconds()
	local ok, t = pcall(function()
		return os.date("*t")
	end)
	if ok and t and (t.wday == 1 or t.wday == 7) then
		return 45 * 60
	end
	return 60 * 60
end

local function getNextFruitSpawnSeconds()
	local ok, elapsed = pcall(function()
		return tonumber(workspace.DistributedGameTime) or 0
	end)
	if not ok then
		elapsed = 0
	end
	local interval = getFruitIntervalSeconds()
	local remaining = interval - (elapsed % interval)
	if remaining <= 0 then
		remaining = interval
	end
	return remaining, interval
end

local function formatTimer(seconds)
	seconds = math.max(0, math.floor((tonumber(seconds) or 0) + 0.5))
	return string.format("%02d:%02d", math.floor(seconds / 60), seconds % 60)
end

local function updateFarmStatus(now)
	if now - farmState.lastStatus < 0.25 then
		return
	end
	farmState.lastStatus = now
	local active = detectActiveQuest()
	local questLabel = active and active.label or "none"
	local groundFruits = getGroundFruits()
	local fruitCount = #groundFruits
	local nextSpawn, interval = getNextFruitSpawnSeconds()
	if fruitBarLabel then
		fruitBarLabel.Text = string.format(
			"FRUITS ON MAP: %d  //  NEXT FRUIT SPAWN: %s  //  SPAWN EVERY %dm  //  AUTO FRUIT: %s",
			fruitCount,
			formatTimer(nextSpawn),
			math.floor(interval / 60),
			State["farm.autoFruit"] == true and "ON" or "OFF"
		)
	end
	farmState.statusFruits = fruitCount
	local anyFarm = farmState.manualActive
		or State["farm.ultima"] == true
		or State["farm.autoTp"] == true
		or State["farm.autoQuest"] == true
		or State["farm.autoChest"] == true
		or State["farm.autoFruit"] == true
		or State["farm.killAura"] == true
	if headerStatusLabel then
		headerStatusLabel.Text = anyFarm and (farmState.manualActive and "MANUAL FLIGHT" or "FARM ACTIVE") or "SYSTEM ONLINE"
		headerStatusLabel.TextColor3 = anyFarm and Theme.AccentBright or Theme.TextSoft
	end
	local statusLbl = StatusLabels["farm.status"]
	if statusLbl then
		statusLbl.Text = string.format("LV %d  //  SEA %d  //  %s  //  %s", getLevel(), getCurrentSea(), anyFarm and "FARM ACTIVE" or "IDLE", tostring(farmState.statusPhase or ""))
	end
	local infoLbl = StatusLabels["farm.questInfo"]
	if infoLbl then
		infoLbl.Text = string.format(
			"Quest: %s  //  Mobs: %d  //  Target: %s  //  Fruits: %d  //  Chests: %d  //  Aura: %d",
			questLabel,
			tonumber(farmState.statusMobs) or 0,
			tostring(farmState.statusTarget or "none"),
			tonumber(farmState.statusFruits) or 0,
			tonumber(farmState.statusChests) or 0,
			tonumber(farmState.statusAura) or 0
		)
	end
	local fruitLbl = StatusLabels["farm.fruitInfo"]
	if fruitLbl then
		fruitLbl.Text = tostring(farmState.statusFruitText or "Auto Fruit is OFF")
	end
end

local function farmTick()
	local now = os.clock()
	local ultimaOn = State["farm.ultima"] == true
	if ultimaOn ~= farmState.ultimaWasOn then
		farmState.ultimaWasOn = ultimaOn
		if ultimaOn then
			playBliss()
			farmState.ultimaPhase = "idle"
			farmState.ultimaKills = 0
			farmState.ultimaAlive = {}
			farmState.ultimaTarget = nil
			farmState.ultimaAnchor = nil
			farmState.ultimaQuestKey = nil
			farmState.statusPhase = "ULTIMA starting"
		else
			stopBliss()
			cancelFly()
			farmState.ultimaPhase = "idle"
			farmState.ultimaKills = 0
			farmState.ultimaAlive = {}
			farmState.ultimaTarget = nil
			farmState.ultimaAnchor = nil
			farmState.ultimaQuestKey = nil
			farmState.statusPhase = "idle"
		end
	end

	if ultimaOn or State["farm.autoFruit"] ~= true then
		setNoFruitsAlert(false)
	end
	if State["farm.autoFruit"] ~= true then
		farmState.statusFruitText = "Auto Fruit is OFF"
	end

	local anyTravel = ultimaOn
		or farmState.manualActive
		or State["farm.autoTp"] == true
		or State["farm.autoChest"] == true
		or State["farm.autoFruit"] == true
		or State["farm.autoQuest"] == true
	if not anyTravel and farmState.flyTween then
		cancelFly()
	end

	local char, hrp = getCharacter()
	if not char then
		cancelFly()
		farmState.tpTarget = nil
		farmState.ultimaTarget = nil
		updateNoclip()
		return
	end
	updateNoclip()
	if farmState.flyTween then
		pcall(function()
			hrp.AssemblyLinearVelocity = Vector3.zero
		end)
		if farmState.flyGoal and farmState.flyStartPos then
			local curDist = (hrp.Position - farmState.flyGoal).Magnitude
			if curDist < farmState.flyBestDist then
				farmState.flyBestDist = curDist
			end
			local movedBack = curDist > farmState.flyBestDist + 25
			local backToStart = (hrp.Position - farmState.flyStartPos).Magnitude < 15
				and now - farmState.flyStartedAt > 0.8
				and farmState.flyBestDist < farmState.flyStartDist - 20
			if (movedBack or backToStart) and now - farmState.flyStartedAt > 0.5 then
				cancelFly()
				farmState.autoFlySpeed = math.max(60, math.floor((farmState.autoFlySpeed or 120) * 0.75))
				farmState.flightBlockedUntil = now + 3
				if farmState.manualActive then
					farmState.manualActive = false
					farmState.manualGoal = nil
					farmState.statusPhase = "flight stopped (anti-cheat)"
					farmState.statusTarget = "Stopped at current position"
				else
					farmState.statusPhase = "flight stopped (anti-cheat, speed " .. tostring(farmState.autoFlySpeed) .. ")"
				end
				return
			end
		end
	end

	if farmState.manualActive then
		local goal = farmState.manualGoal
		if not goal then
			farmState.manualActive = false
		else
			local speed = farmState.autoFlySpeed or 120
			local arrived = travelTo(goal, speed, 8)
			farmState.statusPhase = "manual flight"
			farmState.statusTarget = arrived and "Island (arrived)" or "Island (flying)"
			if arrived then
				farmState.manualActive = false
				farmState.manualGoal = nil
			end
			return
		end
	end

	if ultimaOn then
		handleUltima(now, char, hrp)
		return
	end

	updateKillAura(now, char, hrp)

	if State["farm.autoQuest"] == true then
		if handleAutoQuest(now, hrp) then
			return
		end
	end

	if State["farm.autoFruit"] == true then
		if handleAutoFruit(now, hrp) then
			return
		end
	end

	if State["farm.autoChest"] == true then
		if handleAutoChest(now, hrp) then
			return
		end
	end

	if State["farm.autoTp"] == true then
		handleAutoTp(now, hrp)
	end
end

task.spawn(function()
	while not destroyed do
		local ok, err = pcall(farmTick)
		if not ok then
			farmWarn(err)
		end
		pcall(updateFarmStatus, os.clock())
		task.wait(0.05)
	end
	if farmState.ultimaWasOn then
		stopBliss()
	end
	pcall(cancelFly)
	pcall(setNoclip, false)
end)

--// Super Vision (ESP Players + Quest Mobs)

local espEntries = {}
local espLastUpdate = 0
local hasDrawing = false
pcall(function()
	if Drawing and type(Drawing.new) == "function" then
		hasDrawing = true
	end
end)

local function destroyEspEntry(entry)
	if entry.highlight then
		pcall(function()
			entry.highlight:Destroy()
		end)
	end
	if entry.textGui then
		pcall(function()
			entry.textGui:Destroy()
		end)
	end
	if entry.boxGui then
		pcall(function()
			entry.boxGui:Destroy()
		end)
	end
	if entry.tracer then
		pcall(function()
			entry.tracer:Remove()
		end)
	end
end

local function createEspEntry(model, part, color, isPlayer)
	local entry = { model = model, part = part, color = color, isPlayer = isPlayer }
	pcall(function()
		local h = Instance.new("Highlight")
		h.Name = "SannyESP"
		h.Adornee = model
		h.FillColor = color
		h.FillTransparency = 0.72
		h.OutlineColor = color
		h.OutlineSize = 2
		h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
		h.Parent = model
		entry.highlight = h
	end)

	local gui = Instance.new("BillboardGui")
	gui.Name = "SannyESPText"
	gui.AlwaysOnTop = true
	gui.Adornee = part
	gui.Size = UDim2.fromOffset(240, 46)
	gui.StudsOffset = Vector3.new(0, 3, 0)
	gui.MaxDistance = 100000
	gui.Parent = part
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.GothamBold
	label.TextSize = 13
	label.TextColor3 = color
	label.TextStrokeColor3 = Color3.new(0, 0, 0)
	label.TextStrokeTransparency = 0
	label.TextXAlignment = Enum.TextXAlignment.Center
	label.TextYAlignment = Enum.TextYAlignment.Center
	label.TextWrapped = true
	label.Parent = gui
	entry.textGui = gui
	entry.textLabel = label

	local boxGui = Instance.new("BillboardGui")
	boxGui.Name = "SannyESPBox"
	boxGui.AlwaysOnTop = true
	boxGui.Adornee = part
	boxGui.Size = UDim2.fromOffset(64, 86)
	boxGui.MaxDistance = 100000
	boxGui.Parent = part
	local box = Instance.new("Frame")
	box.BackgroundTransparency = 1
	box.Size = UDim2.fromScale(1, 1)
	box.Parent = boxGui
	local boxStroke = Instance.new("UIStroke")
	boxStroke.Color = color
	boxStroke.Thickness = 1.5
	boxStroke.Transparency = 0.1
	boxStroke.Parent = box
	entry.boxGui = boxGui
	entry.boxStroke = boxStroke

	if hasDrawing then
		local ok, line = pcall(function()
			return Drawing.new("Line")
		end)
		if ok and line then
			line.Color = color
			line.Thickness = 1.5
			line.Transparency = 0.25
			line.Visible = false
			entry.tracer = line
		end
	end
	return entry
end

local function updateSuperVision(now)
	if now - espLastUpdate < 0.1 then
		return
	end
	espLastUpdate = now
	local showPlayers = State["vision.players"] == true
	local showMobs = State["vision.mobs"] == true
	local maxDist = tonumber(State["vision.maxDistance"]) or 1500
	local char, hrp = getCharacter()
	local cam = workspace.CurrentCamera
	if not showPlayers and not showMobs then
		for model, entry in pairs(espEntries) do
			destroyEspEntry(entry)
			espEntries[model] = nil
		end
		return
	end
	if not char or not hrp or not cam then
		for model, entry in pairs(espEntries) do
			destroyEspEntry(entry)
			espEntries[model] = nil
		end
		return
	end

	local playerColor = State["vision.playerColor"]
	if typeof(playerColor) ~= "Color3" then
		playerColor = Color3.fromRGB(255, 90, 130)
	end
	local mobColor = State["vision.mobColor"]
	if typeof(mobColor) ~= "Color3" then
		mobColor = Color3.fromRGB(190, 120, 255)
	end

	local targets = {}
	if showPlayers then
		for _, plr in ipairs(Players:GetPlayers()) do
			if plr ~= LocalPlayer and plr.Character then
				local hum = plr.Character:FindFirstChildOfClass("Humanoid")
				local part = plr.Character:FindFirstChild("HumanoidRootPart") or plr.Character.PrimaryPart
				if hum and hum.Health > 0 and part then
					local dist = (part.Position - hrp.Position).Magnitude
					if dist <= maxDist then
						targets[plr.Character] = {
							model = plr.Character,
							part = part,
							hum = hum,
							color = playerColor,
							name = plr.DisplayName or plr.Name,
							dist = dist,
							isPlayer = true,
						}
					end
				end
			end
		end
	end
	if showMobs then
		local active = detectActiveQuest()
		local mobName = active and active.mob
		if not mobName and State["farm.autoQuest"] == true then
			local desired = getDesiredQuest()
			mobName = desired and desired.mob
		end
		if mobName then
			local enemies = workspace:FindFirstChild("Enemies")
			if enemies then
				for _, model in ipairs(enemies:GetChildren()) do
					if model:IsA("Model") and string.lower(model.Name) == string.lower(mobName) then
						local hum = model:FindFirstChildOfClass("Humanoid")
						local part = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
						if hum and hum.Health > 0 and part then
							local dist = (part.Position - hrp.Position).Magnitude
							if dist <= maxDist then
								targets[model] = {
									model = model,
									part = part,
									hum = hum,
									color = mobColor,
									name = model.Name,
									dist = dist,
									isPlayer = false,
								}
							end
						end
					end
				end
			end
		end
	end

	for model, entry in pairs(espEntries) do
		if not targets[model] then
			destroyEspEntry(entry)
			espEntries[model] = nil
		end
	end

	for model, t in pairs(targets) do
		local entry = espEntries[model]
		if not entry or entry.part ~= t.part or not entry.textGui or not entry.textGui.Parent then
			if entry then
				destroyEspEntry(entry)
			end
			entry = createEspEntry(t.model, t.part, t.color, t.isPlayer)
			espEntries[model] = entry
		end
		if entry.highlight then
			pcall(function()
				entry.highlight.FillColor = t.color
				entry.highlight.OutlineColor = t.color
			end)
		end
		if entry.textLabel then
			local lines = {}
			if State["vision.names"] ~= false then
				table.insert(lines, tostring(t.name))
			end
			if State["vision.distance"] ~= false then
				table.insert(lines, tostring(math.floor(t.dist + 0.5)) .. "m")
			end
			if State["vision.health"] ~= false and t.hum then
				table.insert(lines, string.format("HP %d/%d", math.floor(t.hum.Health), math.floor(t.hum.MaxHealth)))
			end
			entry.textLabel.Text = table.concat(lines, "  |  ")
			entry.textLabel.TextColor3 = t.color
		end
		if entry.boxGui then
			entry.boxGui.Enabled = State["vision.boxes"] ~= false
		end
		if entry.boxStroke then
			entry.boxStroke.Color = t.color
		end
		if entry.tracer then
			if State["vision.tracers"] == true then
				local screen, onScreen = cam:WorldToViewportPoint(t.part.Position)
				if onScreen and screen.Z > 0 then
					local vp = cam.ViewportSize
					entry.tracer.From = Vector2.new(vp.X * 0.5, vp.Y)
					entry.tracer.To = Vector2.new(screen.X, screen.Y)
					entry.tracer.Color = t.color
					entry.tracer.Visible = true
				else
					entry.tracer.Visible = false
				end
			else
				entry.tracer.Visible = false
			end
		end
	end
end

--// Manual island flight + Tung Tung Tung Sahur morph

task.spawn(function()
	while not destroyed do
		local ok, err = pcall(updateSuperVision, os.clock())
		if not ok then
			farmWarn(err)
		end
		task.wait(0.1)
	end
end)

local function startManualTrip(pos)
	cancelFly()
	farmState.manualActive = true
	farmState.manualGoal = pos
	farmState.statusPhase = "manual flight"
	farmState.statusTarget = "Island"
end

local function stopManualTrip()
	farmState.manualActive = false
	farmState.manualGoal = nil
	cancelFly()
end

for i, island in ipairs(ISLANDS) do
	Actions["tp_" .. i] = function()
		startManualTrip(island.pos + Vector3.new(0, 5, 0))
	end
end
Actions.tp_stop = stopManualTrip

local skinState = {
	activeName = nil,
	model = nil,
	saved = {},
	char = nil,
	soundToken = 0,
}

local function stopSkinSound()
	skinState.soundToken = skinState.soundToken + 1
	if tungSound then
		pcall(function()
			tungSound:Stop()
		end)
	end
end

local function playSkinSound(soundId)
	if not tungSound then
		return
	end
	skinState.soundToken = skinState.soundToken + 1
	local token = skinState.soundToken
	local raw = tostring(soundId or "")
	local id = string.match(raw, "%d+") or "102954171955897"
	tungSound.SoundId = "rbxassetid://" .. id
	tungSound.Volume = tonumber(State["custom.tungVolume"]) or 2
	tungSound.TimePosition = 0
	pcall(function()
		tungSound:Play()
	end)
	task.delay(5, function()
		if token == skinState.soundToken and tungSound then
			pcall(function()
				tungSound:Stop()
			end)
		end
	end)
end

local function clearSkinMorph()
	if skinState.model then
		pcall(function()
			skinState.model:Destroy()
		end)
		skinState.model = nil
	end
	for part, transparency in pairs(skinState.saved) do
		if part and part.Parent then
			pcall(function()
				part.Transparency = transparency
			end)
		end
	end
	skinState.saved = {}
	skinState.activeName = nil
	stopSkinSound()
end

local function addMorphPart(morphModel, hrp, name, size, offsetCF, color, material, shape)
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Color = color
	part.Material = material or Enum.Material.SmoothPlastic
	part.Anchored = false
	part.CanCollide = false
	part.Massless = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	if shape then
		part.Shape = shape
	end
	part.CFrame = hrp.CFrame * offsetCF
	part.Parent = morphModel
	local weld = Instance.new("WeldConstraint")
	weld.Name = "SannySkinWeld"
	weld.Part0 = hrp
	weld.Part1 = part
	weld.Parent = part
	return part
end

local function buildTung(morphModel, hrp)
	local wood = Color3.fromRGB(138, 92, 54)
	local woodLight = Color3.fromRGB(168, 118, 74)
	local woodDark = Color3.fromRGB(96, 62, 36)
	local white = Color3.fromRGB(250, 250, 245)
	local black = Color3.fromRGB(18, 16, 16)

	addMorphPart(morphModel, hrp, "TungBody", Vector3.new(4.2, 4.2, 2.6), CFrame.new(0, 0.2, 0), wood, Enum.Material.Wood)
	addMorphPart(morphModel, hrp, "TungHead", Vector3.new(3.0, 2.8, 2.8), CFrame.new(0, 3.6, 0), woodLight, Enum.Material.Wood)
	addMorphPart(morphModel, hrp, "TungLeftArm", Vector3.new(1.3, 4.0, 1.3), CFrame.new(-2.9, 0.5, 0), wood, Enum.Material.Wood)
	addMorphPart(morphModel, hrp, "TungRightArm", Vector3.new(1.3, 4.0, 1.3), CFrame.new(2.9, 0.5, 0), wood, Enum.Material.Wood)
	addMorphPart(morphModel, hrp, "TungLeftLeg", Vector3.new(1.4, 3.0, 1.4), CFrame.new(-1.1, -3.2, 0), woodDark, Enum.Material.Wood)
	addMorphPart(morphModel, hrp, "TungRightLeg", Vector3.new(1.4, 3.0, 1.4), CFrame.new(1.1, -3.2, 0), woodDark, Enum.Material.Wood)
	addMorphPart(morphModel, hrp, "TungEyeL", Vector3.new(0.8, 0.8, 0.35), CFrame.new(-0.65, 3.85, -1.42), white, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	addMorphPart(morphModel, hrp, "TungEyeR", Vector3.new(0.8, 0.8, 0.35), CFrame.new(0.65, 3.85, -1.42), white, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	addMorphPart(morphModel, hrp, "TungPupilL", Vector3.new(0.36, 0.36, 0.2), CFrame.new(-0.65, 3.85, -1.65), black, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	addMorphPart(morphModel, hrp, "TungPupilR", Vector3.new(0.36, 0.36, 0.2), CFrame.new(0.65, 3.85, -1.65), black, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	addMorphPart(morphModel, hrp, "TungMouth", Vector3.new(1.5, 0.4, 0.2), CFrame.new(0, 2.95, -1.42), black, Enum.Material.SmoothPlastic)
	for i = -2, 2 do
		addMorphPart(morphModel, hrp, "TungTooth" .. tostring(i + 3), Vector3.new(0.22, 0.32, 0.12), CFrame.new(i * 0.32, 2.95, -1.56), white, Enum.Material.SmoothPlastic)
	end
	addMorphPart(morphModel, hrp, "TungBrowL", Vector3.new(0.9, 0.18, 0.18), CFrame.new(-0.65, 4.3, -1.42), black, Enum.Material.SmoothPlastic)
	addMorphPart(morphModel, hrp, "TungBrowR", Vector3.new(0.9, 0.18, 0.18), CFrame.new(0.65, 4.3, -1.42), black, Enum.Material.SmoothPlastic)
	addMorphPart(morphModel, hrp, "TungBat", Vector3.new(5.2, 0.55, 0.55), CFrame.new(3.7, 1.8, -0.2) * CFrame.Angles(0, 0, math.rad(-28)), woodDark, Enum.Material.Wood, Enum.PartType.Cylinder)
end

local function buildTralalero(morphModel, hrp)
	local blue = Color3.fromRGB(30, 120, 220)
	local blueDark = Color3.fromRGB(20, 80, 170)
	local white = Color3.fromRGB(245, 248, 255)
	local black = Color3.fromRGB(16, 16, 20)
	local red = Color3.fromRGB(220, 50, 60)

	addMorphPart(morphModel, hrp, "TralBody", Vector3.new(5.2, 2.8, 2.6), CFrame.new(0, 0.2, 0), blue, Enum.Material.SmoothPlastic)
	addMorphPart(morphModel, hrp, "TralBelly", Vector3.new(4.6, 1.0, 2.2), CFrame.new(0, -0.7, -0.2), white, Enum.Material.SmoothPlastic)
	addMorphPart(morphModel, hrp, "TralSnout", Vector3.new(2.4, 1.6, 2.0), CFrame.new(0, 0.1, -2.2), blue, Enum.Material.SmoothPlastic)
	addMorphPart(morphModel, hrp, "TralMouth", Vector3.new(2.2, 0.2, 1.8), CFrame.new(0, -0.5, -2.25), black, Enum.Material.SmoothPlastic)
	for i = -2, 2 do
		addMorphPart(morphModel, hrp, "TralTooth" .. tostring(i + 3), Vector3.new(0.25, 0.35, 0.15), CFrame.new(i * 0.4, -0.2, -3.15), white, Enum.Material.SmoothPlastic)
	end
	addMorphPart(morphModel, hrp, "TralEyeL", Vector3.new(0.7, 0.7, 0.4), CFrame.new(-1.0, 0.9, -1.45), white, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	addMorphPart(morphModel, hrp, "TralEyeR", Vector3.new(0.7, 0.7, 0.4), CFrame.new(1.0, 0.9, -1.45), white, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	addMorphPart(morphModel, hrp, "TralPupilL", Vector3.new(0.32, 0.32, 0.2), CFrame.new(-1.0, 0.9, -1.65), black, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	addMorphPart(morphModel, hrp, "TralPupilR", Vector3.new(0.32, 0.32, 0.2), CFrame.new(1.0, 0.9, -1.65), black, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	addMorphPart(morphModel, hrp, "TralFin", Vector3.new(0.4, 2.2, 2.0), CFrame.new(0, 2.2, 0.2) * CFrame.Angles(math.rad(25), 0, 0), blueDark, Enum.Material.SmoothPlastic)
	addMorphPart(morphModel, hrp, "TralTail", Vector3.new(0.4, 2.0, 2.2), CFrame.new(0, 0.4, 2.6) * CFrame.Angles(math.rad(-20), 0, 0), blueDark, Enum.Material.SmoothPlastic)
	for i, x in ipairs({ -1.7, 0, 1.7 }) do
		addMorphPart(morphModel, hrp, "TralLeg" .. i, Vector3.new(0.9, 2.2, 0.9), CFrame.new(x, -1.6, 0), blue, Enum.Material.SmoothPlastic)
		addMorphPart(morphModel, hrp, "TralShoe" .. i, Vector3.new(1.1, 0.6, 1.8), CFrame.new(x, -2.9, -0.4), white, Enum.Material.SmoothPlastic)
		addMorphPart(morphModel, hrp, "TralSole" .. i, Vector3.new(1.15, 0.2, 1.85), CFrame.new(x, -3.2, -0.4), red, Enum.Material.SmoothPlastic)
	end
	addMorphPart(morphModel, hrp, "TralArmL", Vector3.new(0.7, 2.4, 1.4), CFrame.new(-2.8, 0.1, 0) * CFrame.Angles(0, 0, math.rad(-25)), blueDark, Enum.Material.SmoothPlastic)
	addMorphPart(morphModel, hrp, "TralArmR", Vector3.new(0.7, 2.4, 1.4), CFrame.new(2.8, 0.1, 0) * CFrame.Angles(0, 0, math.rad(25)), blueDark, Enum.Material.SmoothPlastic)
end

local function buildBombardiro(morphModel, hrp)
	local green = Color3.fromRGB(70, 150, 70)
	local darkGreen = Color3.fromRGB(45, 105, 50)
	local lightGreen = Color3.fromRGB(150, 190, 100)
	local white = Color3.fromRGB(245, 248, 240)
	local black = Color3.fromRGB(16, 18, 16)
	local gray = Color3.fromRGB(120, 124, 130)
	local metal = Color3.fromRGB(170, 175, 185)

	addMorphPart(morphModel, hrp, "BombBody", Vector3.new(5.4, 2.8, 2.8), CFrame.new(0, 0.2, 0), green, Enum.Material.SmoothPlastic)
	addMorphPart(morphModel, hrp, "BombBelly", Vector3.new(4.8, 1.0, 2.2), CFrame.new(0, -0.8, 0), lightGreen, Enum.Material.SmoothPlastic)
	addMorphPart(morphModel, hrp, "BombSnout", Vector3.new(2.4, 1.3, 3.0), CFrame.new(0, 0.0, -2.8), green, Enum.Material.SmoothPlastic)
	addMorphPart(morphModel, hrp, "BombMouth", Vector3.new(2.3, 0.2, 2.8), CFrame.new(0, -0.55, -2.8), black, Enum.Material.SmoothPlastic)
	for i = -2, 2 do
		addMorphPart(morphModel, hrp, "BombTooth" .. tostring(i + 3), Vector3.new(0.25, 0.4, 0.16), CFrame.new(i * 0.42, -0.25, -4.2), white, Enum.Material.SmoothPlastic)
	end
	addMorphPart(morphModel, hrp, "BombEyeL", Vector3.new(0.8, 0.8, 0.5), CFrame.new(-0.9, 1.3, -1.0), white, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	addMorphPart(morphModel, hrp, "BombEyeR", Vector3.new(0.8, 0.8, 0.5), CFrame.new(0.9, 1.3, -1.0), white, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	addMorphPart(morphModel, hrp, "BombPupilL", Vector3.new(0.35, 0.35, 0.25), CFrame.new(-0.9, 1.3, -1.3), black, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	addMorphPart(morphModel, hrp, "BombPupilR", Vector3.new(0.35, 0.35, 0.25), CFrame.new(0.9, 1.3, -1.3), black, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	addMorphPart(morphModel, hrp, "BombWingL", Vector3.new(4.2, 0.35, 3.4), CFrame.new(-4.2, 0.6, 0.4) * CFrame.Angles(0, 0, math.rad(8)), darkGreen, Enum.Material.SmoothPlastic)
	addMorphPart(morphModel, hrp, "BombWingR", Vector3.new(4.2, 0.35, 3.4), CFrame.new(4.2, 0.6, 0.4) * CFrame.Angles(0, 0, math.rad(-8)), darkGreen, Enum.Material.SmoothPlastic)
	for i, x in ipairs({ -4.8, 4.8 }) do
		addMorphPart(morphModel, hrp, "BombEngine" .. i, Vector3.new(1.0, 1.0, 2.0), CFrame.new(x, 0.2, -0.8), gray, Enum.Material.Metal)
		addMorphPart(morphModel, hrp, "BombProp" .. i, Vector3.new(0.15, 2.4, 0.25), CFrame.new(x, 0.2, -1.9), metal, Enum.Material.SmoothPlastic)
		addMorphPart(morphModel, hrp, "BombProp2" .. i, Vector3.new(2.4, 0.15, 0.25), CFrame.new(x, 0.2, -1.9), metal, Enum.Material.SmoothPlastic)
	end
	addMorphPart(morphModel, hrp, "BombTail", Vector3.new(0.5, 2.2, 2.6), CFrame.new(0, 0.5, 2.9) * CFrame.Angles(math.rad(-25), 0, 0), darkGreen, Enum.Material.SmoothPlastic)
	for i, x in ipairs({ -1.6, 1.6 }) do
		addMorphPart(morphModel, hrp, "BombLeg" .. i, Vector3.new(1.1, 2.4, 1.1), CFrame.new(x, -1.7, 0.4), darkGreen, Enum.Material.SmoothPlastic)
		addMorphPart(morphModel, hrp, "BombFoot" .. i, Vector3.new(1.3, 0.6, 1.8), CFrame.new(x, -3.0, 0.0), green, Enum.Material.SmoothPlastic)
	end
end

local function beginSkinMorph(name, builder, soundId)
	local char, hrp = getCharacter()
	if not char or not hrp then
		return
	end
	if skinState.activeName == name and skinState.model and skinState.model.Parent then
		playSkinSound(soundId)
		return
	end
	if skinState.model then
		clearSkinMorph()
	end
	skinState.saved = {}
	skinState.char = char
	local morphModel = Instance.new("Model")
	morphModel.Name = "SannyMorph_" .. tostring(name):gsub("%s+", "_")
	morphModel.Parent = char
	skinState.model = morphModel
	for _, obj in ipairs(char:GetChildren()) do
		if obj:IsA("BasePart") and obj ~= hrp then
			skinState.saved[obj] = obj.Transparency
			obj.Transparency = 1
		elseif obj:IsA("Accessory") then
			local handle = obj:FindFirstChild("Handle")
			if handle and handle:IsA("BasePart") then
				skinState.saved[handle] = handle.Transparency
				handle.Transparency = 1
			end
		end
	end
	builder(morphModel, hrp)
	skinState.activeName = name
	playSkinSound(soundId)
end

Actions.tung_morph = function()
	beginSkinMorph("Tung Tung Tung Sahur", buildTung, State["custom.tungSoundId"] or "102954171955897")
end
Actions.tralalero_morph = function()
	beginSkinMorph("Tralalero Tralala", buildTralalero, "75228825333585")
end
Actions.bombardiro_morph = function()
	beginSkinMorph("Bombardiro Crocodilo", buildBombardiro, "70526701470628")
end
Actions.tung_unmorph = clearSkinMorph

connect(LocalPlayer.CharacterAdded, function()
	skinState.activeName = nil
	skinState.model = nil
	skinState.saved = {}
	skinState.char = nil
	stopSkinSound()
end)


--// Unload / API

local function destroy()
	if destroyed then
		return
	end
	destroyed = true
	pcall(saveConfig)
	for model, entry in pairs(espEntries) do
		destroyEspEntry(entry)
		espEntries[model] = nil
	end
	pcall(stopBliss)
	pcall(stopSkinSound)
	pcall(clearSkinMorph)
	pcall(cancelFly)
	pcall(setNoclip, false)
	if noFruitsBanner then
		noFruitsBanner.Visible = false
	end
	closePopup()
	restoreMouseState()
	pcall(function()
		RunService:UnbindFromRenderStep("SannyHook_Cursor")
	end)
	for i = #connections, 1, -1 do
		local conn = connections[i]
		connections[i] = nil
		pcall(function()
			conn:Disconnect()
		end)
	end
	if gui then
		gui:Destroy()
	end
	if env.SannyHook == api then
		env.SannyHook = nil
	end
	if env.SannyProject == api then
		env.SannyProject = nil
	end
	if env.AirHubUI == api then
		env.AirHubUI = nil
	end
end

api = {
	State = State,
	Menu = MENU,
	Version = VERSION,
	SetVisible = setVisible,
	Toggle = function()
		setVisible(not visible)
	end,
	Reset = Actions.reset,
	Destroy = destroy,
}

env.SannyHook = api
env.SannyProject = api
env.AirHubUI = api
