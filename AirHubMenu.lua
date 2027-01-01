--!nonstrict
--[[
	AirHub UI - Roblox recreation of the AirHub menu (github.com/Exunys/AirHub)
	Visual style inspired by ImGui-LianFlow (dark, rounded, lavender accent).

	NOTE: ImGui-LianFlow is a C++ desktop library and cannot run inside Roblox,
	so this is a native Roblox ScreenGui recreation.

	Functions are wired up to the State table: Aimbot (incl. Silent Aim),
	ESP/Boxes/Chams/Tracers/Head Dots/Health Bar, Target Snaplines, Locked
	Target Highlight, Rainbow Visuals, Watermark HUD, Crosshair, the Rivals tab
	(Wallbang via silent teleport, No Spread, Spinbot) and the Functions tab
	buttons all work.
	Visuals are rendered with a ScreenGui layer, so the script works both in
	Roblox Studio and in executors.

	Toggle menu: Right Shift
	Unload:      getgenv().AirHubUI.Destroy()
]]

local AIRHUB_VERSION = "2027.01.01-rivals-v5"

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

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

if type(env.AirHubUI) == "table" and type(env.AirHubUI.Destroy) == "function" then
	pcall(env.AirHubUI.Destroy)
end

print("[AirHubMenu] build " .. AIRHUB_VERSION .. " loaded")

--// Theme (LianFlow palette)

local Theme = {
	WindowBg = Color3.fromRGB(22, 22, 22),
	WindowTransparency = 0.05,

	ChildBg = Color3.fromRGB(60, 60, 60),
	ChildTransparency = 0.76,

	TopBarBg = Color3.fromRGB(60, 60, 60),
	TopBarTransparency = 0.72,

	ElementBg = Color3.fromRGB(16, 17, 18),
	ElementHover = Color3.fromRGB(28, 29, 32),
	PopupBg = Color3.fromRGB(26, 27, 30),
	TrackOff = Color3.fromRGB(16, 17, 18),

	Accent = Color3.fromRGB(173, 143, 233),
	AccentDark = Color3.fromRGB(100, 92, 122),

	TextActive = Color3.fromRGB(255, 255, 255),
	TextSoft = Color3.fromRGB(200, 200, 200),
	TextDefault = Color3.fromRGB(150, 150, 150),
	TextDim = Color3.fromRGB(108, 108, 112),
	DarkText = Color3.fromRGB(22, 22, 22),
}

--// Layout

local WIN_W, WIN_H = 880, 600
local TOP_H = 70
local SIDE_W = 176
local PAGE_PAD = 14
local COL_GAP = 12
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

local function create(className, props)
	local inst = Instance.new(className)
	for k, v in pairs(props) do
		inst[k] = v
	end
	return inst
end

local function corner(parent, radius)
	return create("UICorner", { CornerRadius = UDim.new(0, radius), Parent = parent })
end

local function formatNumber(value, decimals)
	if decimals and decimals > 0 then
		return string.format("%." .. decimals .. "f", value)
	end
	return tostring(math.floor(value + 0.5))
end

-- Team check that treats modes without teams (both Team values empty) as FFA.
local function isTeammate(p)
	if not p or p == LocalPlayer then
		return false
	end
	local ok, result = pcall(function()
		local function teamName(team)
			if type(team) == "string" then
				return team
			end
			if team ~= nil then
				return tostring(team.Name or team)
			end
			return ""
		end
		local pt = teamName(p.Team)
		local lt = teamName(LocalPlayer.Team)
		if pt ~= "" and lt ~= "" then
			return pt == lt
		end
		if pt == "" and lt == "" then
			-- Both players have no Team object: treat as FFA (many arena modes
			-- give everyone the same TeamColor and use attributes instead).
			return false
		end
		return p.TeamColor == LocalPlayer.TeamColor
	end)
	return ok and result == true
end

--// State / registries

local State = {}
local Setters = {} -- id -> function(value): updates a control's visuals without firing onChange
local Defaults = {} -- id -> default value (filled while pages are built)
local Actions = {} -- function name -> handler (Functions tab buttons)
local api

local activeSlider = nil
local visible = true
local setVisible

-- Runtime flags shared with onChange
local aimRunning = false
local cancelLock
local onMouseCursorToggle
local scheduleSave
local resetWallbang

local function onChange(id, value)
	if id == "aimbot.enabled" and not value then
		if cancelLock then
			cancelLock()
		end
	end
	if id == "aimbot.toggle" or id == "aimbot.silent" then
		aimRunning = false
		if cancelLock then
			cancelLock()
		end
	end
	if id == "crosshair.mouseCursor" and onMouseCursorToggle then
		onMouseCursorToggle(value)
	end
	if id == "rivals.wallbang" and not value and resetWallbang then
		resetWallbang()
	end
	if scheduleSave then
		scheduleSave()
	end
end

--// Config persistence (auto-save / auto-load; works in executors with file API)

local CONFIG_FILE = "AirHubMenu_config.txt"
local hasFileApi = (type(writefile) == "function" and type(readfile) == "function")

local function isColorValue(v)
	return typeof(v) == "Color3" or (type(v) == "table" and v.R ~= nil and v.G ~= nil and v.B ~= nil)
end

local function serializeValue(v)
	local t = type(v)
	if t == "boolean" then
		return v and "b:1" or "b:0"
	elseif t == "number" then
		return "n:" .. string.format("%.17g", v)
	elseif t == "string" then
		return "s:" .. v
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
		return rest
	elseif tag == "c:" then
		local r, g, b = string.match(rest, "(%d+),(%d+),(%d+)")
		if r and g and b then
			return Color3.fromRGB(tonumber(r), tonumber(g), tonumber(b))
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
function scheduleSave()
	if not hasFileApi or saveScheduled then
		return
	end
	saveScheduled = true
	task.delay(0.5, function()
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

--// Mouse cursor (kept visible and unlocked while the menu is open)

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

function onMouseCursorToggle(value)
	savedMouseIcon = value
	if not visible then
		UserInputService.MouseIconEnabled = value
	end
end

--// ScreenGui

local gui = create("ScreenGui", {
	Name = "AirHubUI",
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
	BackgroundColor3 = Theme.WindowBg,
	BackgroundTransparency = Theme.WindowTransparency,
	BorderSizePixel = 0,
	ZIndex = 1,
	Parent = gui,
})
corner(root, 15)

local scaleObj = create("UIScale", { Scale = 1, Parent = root })

local blur = Instance.new("BlurEffect")
blur.Name = "AirHubUI_Blur"
blur.Size = 14
blur.Enabled = true
blur.Parent = Lighting

--// Popups (dropdowns / color pickers are rendered above the window)

local popupFrame = nil
local clickCatcher = nil

local function closePopup()
	if popupFrame then
		popupFrame:Destroy()
		popupFrame = nil
	end
	if clickCatcher then
		clickCatcher:Destroy()
		clickCatcher = nil
	end
end

local function beginPopup()
	closePopup()
	clickCatcher = create("TextButton", {
		Name = "ClickCatcher",
		Text = "",
		AutoButtonColor = false,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.fromScale(1, 1),
		ZIndex = 201,
		Active = true,
		Parent = overlay,
	})
	clickCatcher.Activated:Connect(closePopup)
end

--// Control builders

local function buildToggle(parent, spec, order)
	local row = create("TextButton", {
		Name = spec.id,
		Text = "",
		AutoButtonColor = false,
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 32),
		LayoutOrder = order,
		Parent = parent,
	})
	corner(row, 6)

	create("TextLabel", {
		Name = "Label",
		Text = spec.label,
		Font = Enum.Font.GothamMedium,
		TextSize = 14,
		TextColor3 = Theme.TextSoft,
		TextXAlignment = Enum.TextXAlignment.Left,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -48, 1, 0),
		Parent = row,
	})

	local track = create("Frame", {
		Name = "Track",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.fromOffset(38, 20),
		BackgroundColor3 = Theme.TrackOff,
		BorderSizePixel = 0,
		Parent = row,
	})
	create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = track })
	create("UIStroke", { Color = Color3.fromRGB(255, 255, 255), Transparency = 0.9, Parent = track })

	local knob = create("Frame", {
		Name = "Knob",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, 11, 0.5, 0),
		Size = UDim2.fromOffset(14, 14),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BorderSizePixel = 0,
		Parent = track,
	})
	create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = knob })

	local function apply(value, instant)
		State[spec.id] = value
		local knobPos = value and UDim2.new(1, -11, 0.5, 0) or UDim2.new(0, 11, 0.5, 0)
		local trackColor = value and Theme.Accent or Theme.TrackOff
		if instant then
			knob.Position = knobPos
			track.BackgroundColor3 = trackColor
		else
			local info = TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
			TweenService:Create(knob, info, { Position = knobPos }):Play()
			TweenService:Create(track, info, { BackgroundColor3 = trackColor }):Play()
		end
	end
	apply(spec.default, true)
	Setters[spec.id] = function(value)
		apply(value, true)
	end

	row.Activated:Connect(function()
		local newValue = not State[spec.id]
		apply(newValue, false)
		onChange(spec.id, newValue)
	end)
	row.MouseEnter:Connect(function()
		row.BackgroundTransparency = 0.94
	end)
	row.MouseLeave:Connect(function()
		row.BackgroundTransparency = 1
	end)
end

local function buildSlider(parent, spec, order)
	local row = create("Frame", {
		Name = spec.id,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 52),
		LayoutOrder = order,
		Parent = parent,
	})

	create("TextLabel", {
		Name = "Label",
		Text = spec.label,
		Font = Enum.Font.GothamMedium,
		TextSize = 14,
		TextColor3 = Theme.TextSoft,
		TextXAlignment = Enum.TextXAlignment.Left,
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.new(1, -62, 0, 22),
		Parent = row,
	})

	local valueBox = create("Frame", {
		Name = "ValueBox",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.fromOffset(56, 22),
		BackgroundColor3 = Theme.ElementBg,
		BorderSizePixel = 0,
		Parent = row,
	})
	corner(valueBox, 5)

	local valueLabel = create("TextLabel", {
		Name = "Value",
		Text = "",
		Font = Enum.Font.GothamMedium,
		TextSize = 12,
		TextColor3 = Theme.Accent,
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Parent = valueBox,
	})

	local track = create("Frame", {
		Name = "Track",
		Position = UDim2.fromOffset(0, 34),
		Size = UDim2.new(1, 0, 0, 6),
		BackgroundColor3 = Theme.ElementBg,
		BorderSizePixel = 0,
		Parent = row,
	})
	corner(track, 3)

	local fill = create("Frame", {
		Name = "Fill",
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = Theme.Accent,
		BorderSizePixel = 0,
		Parent = track,
	})
	corner(fill, 3)

	local knob = create("Frame", {
		Name = "Knob",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.fromOffset(14, 14),
		BackgroundColor3 = Theme.Accent,
		BorderSizePixel = 0,
		Parent = track,
	})
	create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = knob })

	local hit = create("TextButton", {
		Name = "Hit",
		Text = "",
		AutoButtonColor = false,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.new(0, -6, 0, 26),
		Size = UDim2.new(1, 12, 0, 24),
		Parent = row,
	})

	local decimals = spec.decimals or 0
	local minValue, maxValue = spec.min, spec.max

	local function apply(value)
		local alpha = (maxValue > minValue) and math.clamp((value - minValue) / (maxValue - minValue), 0, 1) or 0
		State[spec.id] = value
		fill.Size = UDim2.fromScale(alpha, 1)
		knob.Position = UDim2.new(alpha, 0, 0.5, 0)
		valueLabel.Text = formatNumber(value, decimals)
	end

	local function updateFromX(x)
		local absPos, absSize = track.AbsolutePosition, track.AbsoluteSize
		local alpha = math.clamp((x - absPos.X) / math.max(absSize.X, 1), 0, 1)
		local raw = minValue + (maxValue - minValue) * alpha
		local mult = 10 ^ decimals
		local value = math.floor(raw * mult + 0.5) / mult
		apply(value)
		onChange(spec.id, value)
	end

	apply(spec.default)
	Setters[spec.id] = function(value)
		apply(value)
	end

	hit.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			activeSlider = { update = updateFromX }
			updateFromX(input.Position.X)
		end
	end)
end

local function buildDropdown(parent, spec, order)
	local row = create("Frame", {
		Name = spec.id,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 34),
		LayoutOrder = order,
		Parent = parent,
	})

	create("TextLabel", {
		Name = "Label",
		Text = spec.label,
		Font = Enum.Font.GothamMedium,
		TextSize = 13,
		TextColor3 = Theme.TextSoft,
		TextXAlignment = Enum.TextXAlignment.Left,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -134, 1, 0),
		Parent = row,
	})

	local box = create("TextButton", {
		Name = "Box",
		Text = "",
		AutoButtonColor = false,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.fromOffset(126, 28),
		BackgroundColor3 = Theme.ElementBg,
		BorderSizePixel = 0,
		Parent = row,
	})
	corner(box, 6)
	local boxStroke = create("UIStroke", { Color = Color3.fromRGB(255, 255, 255), Transparency = 0.93, Parent = box })
	create("UIPadding", { PaddingLeft = UDim.new(0, 9), PaddingRight = UDim.new(0, 22), Parent = box })

	local valueLabel = create("TextLabel", {
		Name = "Value",
		Text = tostring(spec.default),
		Font = Enum.Font.GothamMedium,
		TextSize = 12,
		TextColor3 = Theme.TextActive,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Parent = box,
	})

	create("TextLabel", {
		Name = "Arrow",
		Text = "▼",
		Font = Enum.Font.GothamBold,
		TextSize = 8,
		TextColor3 = Theme.TextDefault,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -9, 0.5, 0),
		Size = UDim2.fromOffset(10, 10),
		Parent = box,
	})

	State[spec.id] = spec.default
	Setters[spec.id] = function(value)
		State[spec.id] = value
		valueLabel.Text = tostring(value)
	end

	box.MouseEnter:Connect(function()
		box.BackgroundColor3 = Theme.ElementHover
		boxStroke.Transparency = 0.85
	end)
	box.MouseLeave:Connect(function()
		box.BackgroundColor3 = Theme.ElementBg
		boxStroke.Transparency = 0.93
	end)

	box.Activated:Connect(function()
		beginPopup()

		local count = #spec.options
		local itemH, itemGap, pad = 26, 2, 6
		local width = 150
		local contentH = count * itemH + math.max(count - 1, 0) * itemGap
		local fullH = contentH + pad * 2
		local height = math.min(fullH, 320)

		local popup = create("Frame", {
			Name = "DropdownPopup",
			Active = true,
			BackgroundColor3 = Theme.PopupBg,
			BorderSizePixel = 0,
			Size = UDim2.fromOffset(width, height),
			ZIndex = 202,
			Parent = overlay,
		})
		popupFrame = popup
		corner(popup, 8)
		create("UIStroke", { Color = Color3.fromRGB(255, 255, 255), Transparency = 0.9, Parent = popup })

		local scroll = create("ScrollingFrame", {
			Name = "List",
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Position = UDim2.fromOffset(pad, pad),
			Size = UDim2.new(1, -pad * 2, 1, -pad * 2),
			CanvasSize = UDim2.fromOffset(0, contentH),
			ScrollingDirection = Enum.ScrollingDirection.Y,
			ScrollingEnabled = true,
			ScrollBarThickness = 3,
			ScrollBarImageColor3 = Theme.Accent,
			ScrollBarImageTransparency = 0.4,
			ClipsDescendants = true,
			Parent = popup,
		})
		create("UIListLayout", {
			FillDirection = Enum.FillDirection.Vertical,
			SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0, itemGap),
			Parent = scroll,
		})

		for i, option in ipairs(spec.options) do
			local selected = (State[spec.id] == option)
			local item = create("TextButton", {
				Name = "Item_" .. tostring(i),
				Text = option,
				AutoButtonColor = false,
				Font = selected and Enum.Font.GothamBold or Enum.Font.GothamMedium,
				TextSize = 12,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextColor3 = selected and Theme.DarkText or Theme.TextSoft,
				BackgroundColor3 = selected and Theme.Accent or Color3.fromRGB(255, 255, 255),
				BackgroundTransparency = selected and 0 or 1,
				BorderSizePixel = 0,
				Size = UDim2.new(1, -6, 0, itemH),
				LayoutOrder = i,
				Parent = scroll,
			})
			corner(item, 5)
			create("UIPadding", { PaddingLeft = UDim.new(0, 8), Parent = item })

			item.MouseEnter:Connect(function()
				if not selected then
					item.BackgroundTransparency = 0.92
				end
			end)
			item.MouseLeave:Connect(function()
				if not selected then
					item.BackgroundTransparency = 1
				end
			end)
			item.Activated:Connect(function()
				State[spec.id] = option
				valueLabel.Text = option
				onChange(spec.id, option)
				closePopup()
			end)
		end

		local vp = gui.AbsoluteSize
		local px = box.AbsolutePosition.X + box.AbsoluteSize.X - width
		local py = box.AbsolutePosition.Y + box.AbsoluteSize.Y + 4
		if py + height > vp.Y - 8 then
			py = box.AbsolutePosition.Y - height - 4
		end
		px = math.clamp(px, 8, math.max(8, vp.X - width - 8))
		py = math.clamp(py, 8, math.max(8, vp.Y - height - 8))
		popup.Position = UDim2.fromOffset(px, py)
	end)
end

local PALETTE = {
	Color3.fromRGB(255, 255, 255), Color3.fromRGB(180, 180, 180), Color3.fromRGB(120, 120, 120), Color3.fromRGB(40, 40, 40),
	Color3.fromRGB(255, 70, 70), Color3.fromRGB(255, 150, 60), Color3.fromRGB(255, 230, 80), Color3.fromRGB(80, 220, 100),
	Color3.fromRGB(70, 230, 180), Color3.fromRGB(80, 200, 255), Color3.fromRGB(90, 120, 255), Color3.fromRGB(120, 80, 255),
	Color3.fromRGB(173, 143, 233), Color3.fromRGB(255, 110, 200), Color3.fromRGB(160, 100, 70), Color3.fromRGB(0, 0, 0),
}

local function buildMiniSlider(parent, y, labelText, initial, onInput)
	create("TextLabel", {
		Text = labelText,
		Font = Enum.Font.GothamBold,
		TextSize = 11,
		TextColor3 = Theme.TextDefault,
		TextXAlignment = Enum.TextXAlignment.Left,
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(10, y),
		Size = UDim2.fromOffset(14, 18),
		Parent = parent,
	})

	local track = create("Frame", {
		Position = UDim2.fromOffset(28, y + 6),
		Size = UDim2.fromOffset(150, 6),
		BackgroundColor3 = Theme.ElementBg,
		BorderSizePixel = 0,
		Parent = parent,
	})
	corner(track, 3)

	local fill = create("Frame", {
		Size = UDim2.fromScale(initial / 255, 1),
		BackgroundColor3 = Theme.Accent,
		BorderSizePixel = 0,
		Parent = track,
	})
	corner(fill, 3)

	local knob = create("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(initial / 255, 0, 0.5, 0),
		Size = UDim2.fromOffset(12, 12),
		BackgroundColor3 = Theme.Accent,
		BorderSizePixel = 0,
		Parent = track,
	})
	create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = knob })

	local valueLabel = create("TextLabel", {
		Text = tostring(initial),
		Font = Enum.Font.GothamMedium,
		TextSize = 11,
		TextColor3 = Theme.TextSoft,
		TextXAlignment = Enum.TextXAlignment.Right,
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(182, y),
		Size = UDim2.fromOffset(32, 18),
		Parent = parent,
	})

	local hit = create("TextButton", {
		Text = "",
		AutoButtonColor = false,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(22, y - 4),
		Size = UDim2.fromOffset(162, 26),
		Parent = parent,
	})

	local function setVisual(v)
		v = math.clamp(math.floor(v + 0.5), 0, 255)
		fill.Size = UDim2.fromScale(v / 255, 1)
		knob.Position = UDim2.new(v / 255, 0, 0.5, 0)
		valueLabel.Text = tostring(v)
	end

	local function updateFromX(x)
		local absPos, absSize = track.AbsolutePosition, track.AbsoluteSize
		local alpha = math.clamp((x - absPos.X) / math.max(absSize.X, 1), 0, 1)
		local v = math.floor(alpha * 255 + 0.5)
		setVisual(v)
		onInput(v)
	end

	hit.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			activeSlider = { update = updateFromX }
			updateFromX(input.Position.X)
		end
	end)

	return setVisual
end

local function buildColorPicker(parent, spec, order)
	local row = create("Frame", {
		Name = spec.id,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 34),
		LayoutOrder = order,
		Parent = parent,
	})

	create("TextLabel", {
		Name = "Label",
		Text = spec.label,
		Font = Enum.Font.GothamMedium,
		TextSize = 13,
		TextColor3 = Theme.TextSoft,
		TextXAlignment = Enum.TextXAlignment.Left,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -86, 1, 0),
		Parent = row,
	})

	local swatch = create("TextButton", {
		Name = "Swatch",
		Text = "",
		AutoButtonColor = false,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.fromOffset(76, 26),
		BackgroundColor3 = spec.default,
		BorderSizePixel = 0,
		Parent = row,
	})
	corner(swatch, 6)
	local swatchStroke = create("UIStroke", { Color = Color3.fromRGB(255, 255, 255), Transparency = 0.85, Parent = swatch })

	State[spec.id] = spec.default
	Setters[spec.id] = function(value)
		State[spec.id] = value
		swatch.BackgroundColor3 = value
	end

	swatch.MouseEnter:Connect(function()
		swatchStroke.Transparency = 0.55
	end)
	swatch.MouseLeave:Connect(function()
		swatchStroke.Transparency = 0.85
	end)

	swatch.Activated:Connect(function()
		beginPopup()

		local W, H = 224, 196
		local panel = create("Frame", {
			Name = "ColorPicker",
			Active = true,
			BackgroundColor3 = Theme.PopupBg,
			BorderSizePixel = 0,
			Size = UDim2.fromOffset(W, H),
			ZIndex = 202,
			Parent = overlay,
		})
		popupFrame = panel
		corner(panel, 10)
		create("UIStroke", { Color = Color3.fromRGB(255, 255, 255), Transparency = 0.9, Parent = panel })

		local preview = create("Frame", {
			Name = "Preview",
			Position = UDim2.fromOffset(10, 10),
			Size = UDim2.fromOffset(204, 30),
			BackgroundColor3 = State[spec.id],
			BorderSizePixel = 0,
			Parent = panel,
		})
		corner(preview, 6)

		local hex = create("TextLabel", {
			Name = "Hex",
			Text = "",
			Font = Enum.Font.GothamBold,
			TextSize = 13,
			TextColor3 = Theme.TextActive,
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 1),
			Parent = preview,
		})

		local function getRGB()
			local c = State[spec.id]
			return math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5)
		end

		local setR, setG, setB

		local function applyColor(col, silent)
			State[spec.id] = col
			swatch.BackgroundColor3 = col
			preview.BackgroundColor3 = col

			local r, g, b = math.floor(col.R * 255 + 0.5), math.floor(col.G * 255 + 0.5), math.floor(col.B * 255 + 0.5)
			hex.Text = string.format("#%02X%02X%02X", r, g, b)
			local lum = 0.299 * r + 0.587 * g + 0.114 * b
			hex.TextColor3 = lum > 150 and Theme.DarkText or Theme.TextActive

			if setR then setR(r) end
			if setG then setG(g) end
			if setB then setB(b) end

			if not silent then
				onChange(spec.id, col)
			end
		end

		local function setChannel(channel, v)
			local r, g, b = getRGB()
			if channel == "R" then
				r = v
			elseif channel == "G" then
				g = v
			else
				b = v
			end
			applyColor(Color3.fromRGB(r, g, b))
		end

		local r0, g0, b0 = getRGB()
		setR = buildMiniSlider(panel, 50, "R", r0, function(v) setChannel("R", v) end)
		setG = buildMiniSlider(panel, 78, "G", g0, function(v) setChannel("G", v) end)
		setB = buildMiniSlider(panel, 106, "B", b0, function(v) setChannel("B", v) end)

		for i, col in ipairs(PALETTE) do
			local colIndex = (i - 1) % 8
			local rowIndex = math.floor((i - 1) / 8)
			local sw = create("TextButton", {
				Name = "Palette_" .. tostring(i),
				Text = "",
				AutoButtonColor = false,
				BackgroundColor3 = col,
				BorderSizePixel = 0,
				Position = UDim2.fromOffset(10 + colIndex * 26, 138 + rowIndex * 26),
				Size = UDim2.fromOffset(22, 22),
				Parent = panel,
			})
			corner(sw, 5)
			create("UIStroke", { Color = Color3.fromRGB(255, 255, 255), Transparency = 0.85, Parent = sw })
			sw.Activated:Connect(function()
				applyColor(col)
			end)
		end

		applyColor(State[spec.id], true)

		local vp = gui.AbsoluteSize
		local px = swatch.AbsolutePosition.X + swatch.AbsoluteSize.X - W
		local py = swatch.AbsolutePosition.Y + swatch.AbsoluteSize.Y + 6
		if py + H > vp.Y - 8 then
			py = swatch.AbsolutePosition.Y - H - 6
		end
		px = math.clamp(px, 8, math.max(8, vp.X - W - 8))
		py = math.clamp(py, 8, math.max(8, vp.Y - H - 8))
		panel.Position = UDim2.fromOffset(px, py)
	end)
end

local function buildTextbox(parent, spec, order)
	local row = create("Frame", {
		Name = spec.id,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 34),
		LayoutOrder = order,
		Parent = parent,
	})

	create("TextLabel", {
		Name = "Label",
		Text = spec.label,
		Font = Enum.Font.GothamMedium,
		TextSize = 14,
		TextColor3 = Theme.TextSoft,
		TextXAlignment = Enum.TextXAlignment.Left,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -150, 1, 0),
		Parent = row,
	})

	State[spec.id] = spec.default

	local box = create("TextBox", {
		Name = "Box",
		Text = tostring(spec.default),
		PlaceholderText = spec.placeholder or "...",
		ClearTextOnFocus = false,
		Font = Enum.Font.GothamMedium,
		TextSize = 12,
		TextColor3 = Theme.TextActive,
		PlaceholderColor3 = Theme.TextDim,
		TextXAlignment = Enum.TextXAlignment.Left,
		BackgroundColor3 = Theme.ElementBg,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.fromOffset(142, 28),
		Parent = row,
	})
	corner(box, 6)
	create("UIPadding", { PaddingLeft = UDim.new(0, 9), PaddingRight = UDim.new(0, 9), Parent = box })
	local stroke = create("UIStroke", { Color = Theme.Accent, Transparency = 1, Parent = box })

	Setters[spec.id] = function(value)
		State[spec.id] = value
		box.Text = tostring(value)
	end

	box.Focused:Connect(function()
		stroke.Transparency = 0.15
	end)
	box.FocusLost:Connect(function()
		stroke.Transparency = 1
		State[spec.id] = box.Text
		onChange(spec.id, box.Text)
	end)
end

local function buildButton(parent, spec, order)
	local btn = create("TextButton", {
		Name = spec.id,
		Text = spec.label,
		Font = Enum.Font.GothamMedium,
		TextSize = 14,
		TextColor3 = Theme.TextActive,
		AutoButtonColor = false,
		BackgroundColor3 = Theme.ElementBg,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 36),
		LayoutOrder = order,
		Parent = parent,
	})
	corner(btn, 6)

	btn.MouseEnter:Connect(function()
		btn.BackgroundColor3 = Theme.Accent
		btn.TextColor3 = Theme.DarkText
	end)
	btn.MouseLeave:Connect(function()
		btn.BackgroundColor3 = Theme.ElementBg
		btn.TextColor3 = Theme.TextActive
	end)
	btn.Activated:Connect(function()
		local action = Actions[spec.action]
		if action then
			pcall(action)
		end
		onChange(spec.id, true)
	end)
end

local function buildNote(parent, spec, order)
	create("TextLabel", {
		Name = "Note",
		Text = spec.label,
		Font = Enum.Font.GothamMedium,
		TextSize = 12,
		TextColor3 = Theme.TextDim,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 34),
		LayoutOrder = order,
		Parent = parent,
	})
end

local BUILDERS = {
	toggle = buildToggle,
	slider = buildSlider,
	dropdown = buildDropdown,
	colorpicker = buildColorPicker,
	textbox = buildTextbox,
	button = buildButton,
	note = buildNote,
}

--// Menu definition (AirHub tabs + a separate Rivals tab with Wallbang)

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

local MENU = {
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
					Note("Colors ESP, boxes, tracers, head dots and chams of the current aim/silent target."),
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
					Note("Line to the player locked by Aimbot / Silent Aim / Wallbang."),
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
					Note("Removes weapon spread and aim spread."),
				} },
				{ title = "Spinbot", controls = {
					Toggle("rivals.spinbot", "Enabled", false),
					Slider("rivals.spinSpeed", "Spin Speed (deg/s)", 90, 3600, 720, 0),
				} },
				{ title = "Info", controls = {
					Note("Wallbang: silently teleports, shoots and returns in one frame."),
					Note("Silent Aim is in Aimbot. Auto Fire works with it too."),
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
					Button("functions.restart", "Restart", "restart"),
					Button("functions.exit", "Exit", "exit"),
					Button("functions.copy", "Copy Script Page", "copy"),
					Note("Changes are applied instantly. Right Shift toggles the menu."),
					Note("Build: " .. AIRHUB_VERSION),
				} },
			},
		},
	},
}

--// Window: top bar

local topbar = create("Frame", {
	Name = "TopBar",
	BackgroundColor3 = Theme.TopBarBg,
	BackgroundTransparency = Theme.TopBarTransparency,
	BorderSizePixel = 0,
	Size = UDim2.fromOffset(WIN_W, TOP_H),
	Parent = root,
})
corner(topbar, 15)

local topFill = create("Frame", {
	Name = "TopFill",
	BackgroundColor3 = Theme.TopBarBg,
	BackgroundTransparency = Theme.TopBarTransparency,
	BorderSizePixel = 0,
	Position = UDim2.fromOffset(0, TOP_H - 16),
	Size = UDim2.fromOffset(WIN_W, 16),
	Parent = root,
})

local logo = create("Frame", {
	Name = "Logo",
	Position = UDim2.fromOffset(18, 15),
	Size = UDim2.fromOffset(40, 40),
	BackgroundColor3 = Theme.Accent,
	BorderSizePixel = 0,
	Parent = root,
})
corner(logo, 10)
create("TextLabel", {
	Name = "LogoText",
	Text = "A",
	Font = Enum.Font.GothamBold,
	TextSize = 20,
	TextColor3 = Theme.DarkText,
	BackgroundTransparency = 1,
	Size = UDim2.fromScale(1, 1),
	Parent = logo,
})

create("TextLabel", {
	Name = "Title",
	Text = "AirHub",
	Font = Enum.Font.GothamBold,
	TextSize = 20,
	TextColor3 = Theme.TextActive,
	TextXAlignment = Enum.TextXAlignment.Left,
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(68, 0),
	Size = UDim2.fromOffset(240, TOP_H),
	Parent = root,
})

local closeX = WIN_W - 16 - 30
local closeBtn = create("TextButton", {
	Name = "Close",
	Text = "✕",
	Font = Enum.Font.GothamBold,
	TextSize = 13,
	TextColor3 = Theme.TextDefault,
	AutoButtonColor = false,
	BackgroundColor3 = Theme.ElementBg,
	BorderSizePixel = 0,
	Position = UDim2.fromOffset(closeX, 20),
	Size = UDim2.fromOffset(30, 30),
	Parent = root,
})
corner(closeBtn, 8)
closeBtn.MouseEnter:Connect(function()
	closeBtn.BackgroundColor3 = Theme.Accent
	closeBtn.TextColor3 = Theme.DarkText
end)
closeBtn.MouseLeave:Connect(function()
	closeBtn.BackgroundColor3 = Theme.ElementBg
	closeBtn.TextColor3 = Theme.TextDefault
end)
closeBtn.Activated:Connect(function()
	setVisible(false)
end)

local avatarSize = 40
local avatarX = closeX - 12 - avatarSize
local avatar = create("Frame", {
	Name = "Avatar",
	Position = UDim2.fromOffset(avatarX, 15),
	Size = UDim2.fromOffset(avatarSize, avatarSize),
	BackgroundColor3 = Theme.Accent,
	BorderSizePixel = 0,
	Parent = root,
})
create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = avatar })

local displayName = LocalPlayer.DisplayName
create("TextLabel", {
	Name = "Initial",
	Text = string.upper(string.sub(displayName, 1, 1)),
	Font = Enum.Font.GothamBold,
	TextSize = 18,
	TextColor3 = Theme.DarkText,
	BackgroundTransparency = 1,
	Size = UDim2.fromScale(1, 1),
	Parent = avatar,
})

local avatarImage = create("ImageLabel", {
	Name = "Headshot",
	Image = "rbxthumb://type=AvatarHeadShot&id=" .. tostring(LocalPlayer.UserId) .. "&w=150&h=150",
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Size = UDim2.fromScale(1, 1),
	ScaleType = Enum.ScaleType.Crop,
	Parent = avatar,
})
create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = avatarImage })

create("TextLabel", {
	Name = "DisplayName",
	Text = displayName,
	Font = Enum.Font.GothamBold,
	TextSize = 14,
	TextColor3 = Theme.TextActive,
	TextXAlignment = Enum.TextXAlignment.Right,
	BackgroundTransparency = 1,
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.fromOffset(avatarX - 12, 17),
	Size = UDim2.fromOffset(220, 18),
	Parent = root,
})
create("TextLabel", {
	Name = "UserName",
	Text = "@" .. LocalPlayer.Name,
	Font = Enum.Font.GothamMedium,
	TextSize = 12,
	TextColor3 = Theme.TextDefault,
	TextXAlignment = Enum.TextXAlignment.Right,
	BackgroundTransparency = 1,
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.fromOffset(avatarX - 12, 35),
	Size = UDim2.fromOffset(220, 18),
	Parent = root,
})

--// Window: sidebar

local pages = {}
local tabButtons = {}
local currentTab = nil

local function selectTab(id)
	if currentTab == id then
		return
	end
	closePopup()
	currentTab = id
	for pageId, page in pairs(pages) do
		page.Visible = (pageId == id)
	end
	for _, entry in ipairs(tabButtons) do
		local active = (entry.id == id)
		local btn = entry.button
		btn.BackgroundTransparency = active and 0 or 1
		btn.TextColor3 = active and Theme.DarkText or Theme.TextDefault
		btn.Font = active and Enum.Font.GothamBold or Enum.Font.GothamMedium
	end
end

local sidebar = create("Frame", {
	Name = "Sidebar",
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Position = UDim2.fromOffset(0, TOP_H),
	Size = UDim2.fromOffset(SIDE_W, CONTENT_H),
	Parent = root,
})

local cursorY = 14
local lastGroup = nil

for _, tabSpec in ipairs(MENU) do
	if tabSpec.group ~= lastGroup then
		if lastGroup ~= nil then
			cursorY += 8
		end
		create("TextLabel", {
			Name = "Group_" .. tabSpec.group,
			Text = tabSpec.group,
			Font = Enum.Font.GothamBold,
			TextSize = 14,
			TextColor3 = Theme.TextActive,
			TextXAlignment = Enum.TextXAlignment.Left,
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(22, cursorY),
			Size = UDim2.fromOffset(SIDE_W - 34, 22),
			Parent = sidebar,
		})
		cursorY += 28
		lastGroup = tabSpec.group
	end

	local btn = create("TextButton", {
		Name = "Tab_" .. tabSpec.id,
		Text = tabSpec.title,
		Font = Enum.Font.GothamMedium,
		TextSize = 14,
		TextColor3 = Theme.TextDefault,
		TextXAlignment = Enum.TextXAlignment.Left,
		AutoButtonColor = false,
		BackgroundColor3 = Theme.Accent,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(12, cursorY),
		Size = UDim2.fromOffset(SIDE_W - 24, 34),
		Parent = sidebar,
	})
	corner(btn, 8)
	create("UIPadding", { PaddingLeft = UDim.new(0, 12), Parent = btn })

	cursorY += 40
	table.insert(tabButtons, { id = tabSpec.id, button = btn })

	btn.Activated:Connect(function()
		selectTab(tabSpec.id)
	end)
	btn.MouseEnter:Connect(function()
		if currentTab ~= tabSpec.id then
			btn.BackgroundTransparency = 0.93
			btn.TextColor3 = Theme.TextActive
		end
	end)
	btn.MouseLeave:Connect(function()
		if currentTab ~= tabSpec.id then
			btn.BackgroundTransparency = 1
			btn.TextColor3 = Theme.TextDefault
		end
	end)
end

create("TextLabel", {
	Name = "Hint",
	Text = "Right Shift - toggle menu",
	Font = Enum.Font.GothamMedium,
	TextSize = 11,
	TextColor3 = Theme.TextDim,
	TextXAlignment = Enum.TextXAlignment.Left,
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(22, CONTENT_H - 32),
	Size = UDim2.fromOffset(SIDE_W - 30, 18),
	Parent = sidebar,
})

--// Window: pages

for _, tabSpec in ipairs(MENU) do
	local page = create("Frame", {
		Name = "Page_" .. tabSpec.id,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(SIDE_W, TOP_H),
		Size = UDim2.fromOffset(CONTENT_W, CONTENT_H),
		Visible = false,
		Parent = root,
	})

	for colIndex, column in ipairs(tabSpec.columns) do
		local scroll = create("ScrollingFrame", {
			Name = "Column" .. tostring(colIndex),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Position = UDim2.fromOffset(PAGE_PAD + (colIndex - 1) * (COL_W + COL_GAP), PAGE_PAD),
			Size = UDim2.fromOffset(COL_W, CONTENT_H - PAGE_PAD * 2),
			CanvasSize = UDim2.new(0, 0, 0, 0),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ScrollingDirection = Enum.ScrollingDirection.Y,
			ScrollingEnabled = true,
			ClipsDescendants = true,
			Active = true,
			ScrollBarThickness = 3,
			ScrollBarImageColor3 = Theme.Accent,
			ScrollBarImageTransparency = 0.4,
			Parent = page,
		})
		create("UIListLayout", {
			FillDirection = Enum.FillDirection.Vertical,
			SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0, 12),
			HorizontalAlignment = Enum.HorizontalAlignment.Left,
			Parent = scroll,
		})

		for sectionIndex, section in ipairs(column) do
			local card = create("Frame", {
				Name = "Section_" .. section.title,
				BackgroundColor3 = Theme.ChildBg,
				BackgroundTransparency = Theme.ChildTransparency,
				BorderSizePixel = 0,
				Size = UDim2.new(1, -10, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				LayoutOrder = sectionIndex,
				Parent = scroll,
			})
			corner(card, 10)
			create("UIPadding", {
				PaddingTop = UDim.new(0, 12),
				PaddingBottom = UDim.new(0, 12),
				PaddingLeft = UDim.new(0, 14),
				PaddingRight = UDim.new(0, 14),
				Parent = card,
			})
			create("UIListLayout", {
				FillDirection = Enum.FillDirection.Vertical,
				SortOrder = Enum.SortOrder.LayoutOrder,
				Padding = UDim.new(0, 8),
				Parent = card,
			})
			create("TextLabel", {
				Name = "Title",
				Text = string.upper(section.title),
				Font = Enum.Font.GothamBold,
				TextSize = 11,
				TextColor3 = Theme.TextDefault,
				TextXAlignment = Enum.TextXAlignment.Left,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, 0, 0, 14),
				LayoutOrder = 1,
				Parent = card,
			})

			local order = 2
			for _, ctrl in ipairs(section.controls) do
				if ctrl.id ~= nil and ctrl.default ~= nil then
					Defaults[ctrl.id] = ctrl.default
				end
				local builder = BUILDERS[ctrl.type]
				if builder then
					builder(card, ctrl, order)
				end
				order += 1
			end
		end
	end

	pages[tabSpec.id] = page
end

selectTab(MENU[1].id)

-- Auto-load previously saved settings (if the config file exists)
local configLoaded = loadConfig()

--// Visual layer (ScreenGui based - works in Studio and in executors)

local visualGui = create("ScreenGui", {
	Name = "AirHubVisuals",
	IgnoreGuiInset = true,
	ResetOnSpawn = false,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	DisplayOrder = 99,
	Parent = PlayerGui,
})

local layer = create("Frame", {
	Name = "Layer",
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Size = UDim2.fromScale(1, 1),
	Position = UDim2.fromOffset(0, 0),
	Parent = visualGui,
})

local WHITE = Color3.fromRGB(255, 255, 255)
local BLACK = Color3.fromRGB(0, 0, 0)

local function newLine(parent, name)
	return create("Frame", {
		Name = name or "Line",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = WHITE,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 2,
		Parent = parent,
	})
end

local function setLine(f, from, to, color, transparency, thickness)
	local dx, dy = to.X - from.X, to.Y - from.Y
	local length = math.sqrt(dx * dx + dy * dy)
	if length < 0.5 then
		f.Visible = false
		return
	end
	f.Position = UDim2.fromOffset((from.X + to.X) * 0.5, (from.Y + to.Y) * 0.5)
	f.Size = UDim2.fromOffset(length, thickness)
	f.Rotation = math.deg(math.atan2(dy, dx))
	f.BackgroundColor3 = color
	f.BackgroundTransparency = transparency
	f.Visible = true
end

local function newBox(parent, name)
	local f = create("Frame", {
		Name = name or "Box",
		BackgroundColor3 = WHITE,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 2,
		Parent = parent,
	})
	local stroke = create("UIStroke", { Color = WHITE, Thickness = 1, Transparency = 0, Parent = f })
	return f, stroke
end

local function setBox(f, stroke, pos, size, color, transparency, thickness, filled)
	f.Position = UDim2.fromOffset(pos.X, pos.Y)
	f.Size = UDim2.fromOffset(size.X, size.Y)
	f.BackgroundColor3 = color
	if filled then
		f.BackgroundTransparency = transparency
		stroke.Transparency = 1
	else
		f.BackgroundTransparency = 1
		stroke.Color = color
		stroke.Thickness = thickness
		stroke.Transparency = transparency
	end
	f.Visible = true
end

local function newCircle(parent, name)
	local f = create("Frame", {
		Name = name or "Circle",
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = WHITE,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 2,
		Parent = parent,
	})
	create("UICorner", { CornerRadius = UDim.new(1, 0), Parent = f })
	local stroke = create("UIStroke", { Color = WHITE, Thickness = 1, Transparency = 0, Parent = f })
	return f, stroke
end

local function setCircle(f, stroke, center, radius, color, transparency, thickness, filled)
	if radius <= 0 then
		f.Visible = false
		return
	end
	f.Position = UDim2.fromOffset(center.X, center.Y)
	f.Size = UDim2.fromOffset(radius * 2, radius * 2)
	f.BackgroundColor3 = color
	f.BackgroundTransparency = filled and transparency or 1
	stroke.Color = color
	stroke.Thickness = thickness
	stroke.Transparency = filled and 1 or transparency
	f.Visible = true
end

local function newText(parent, name)
	return create("TextLabel", {
		Name = name or "Text",
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		TextSize = 14,
		TextColor3 = WHITE,
		TextStrokeColor3 = BLACK,
		TextStrokeTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Bottom,
		AnchorPoint = Vector2.new(0.5, 1),
		Size = UDim2.fromOffset(420, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Visible = false,
		ZIndex = 3,
		Parent = parent,
	})
end

local function setTextLabel(lbl, pos, text, color, transparency, size, outline, outlineColor, font)
	lbl.Text = text
	lbl.TextColor3 = color
	lbl.TextTransparency = transparency
	lbl.TextSize = size
	lbl.Font = font
	lbl.Position = UDim2.fromOffset(pos.X, pos.Y)
	lbl.TextStrokeColor3 = outlineColor
	lbl.TextStrokeTransparency = outline and 0.25 or 1
	lbl.Visible = true
end

--// Visual colors (target highlight + rainbow mode, Fallen-ext style)

local function hsvColor(h, s, v)
	h = h % 1
	local i = math.floor(h * 6)
	local f = h * 6 - i
	local p, q, t = v * (1 - s), v * (1 - f * s), v * (1 - (1 - f) * s)
	local r, g, b
	local m = i % 6
	if m == 0 then
		r, g, b = v, t, p
	elseif m == 1 then
		r, g, b = q, v, p
	elseif m == 2 then
		r, g, b = p, v, t
	elseif m == 3 then
		r, g, b = p, q, v
	elseif m == 4 then
		r, g, b = t, p, v
	else
		r, g, b = v, p, q
	end
	return Color3.fromRGB(math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end

local function rainbowColor()
	local speed = tonumber(State["visuals.rainbowSpeed"]) or 90
	return hsvColor((os.clock() * speed / 360) % 1, 0.72, 1)
end

local function resolveVisualColor(baseColor, isTarget)
	local color = baseColor
	if isTarget and State["visuals.aimTargetEnabled"] then
		color = State["visuals.aimTargetColor"] or color
	end
	if State["visuals.rainbow"] then
		color = rainbowColor()
	end
	return color
end

local fovCircle, fovStroke = newCircle(layer, "FOVCircle")
fovCircle.ZIndex = 4

local snapLine = newLine(layer, "TargetSnapline")
snapLine.ZIndex = 3

-- Watermark HUD (small pill in the top-left corner)
local watermark = create("Frame", {
	Name = "Watermark",
	Position = UDim2.fromOffset(14, 14),
	Size = UDim2.fromOffset(390, 28),
	BackgroundColor3 = Theme.WindowBg,
	BackgroundTransparency = 0.18,
	BorderSizePixel = 0,
	Visible = false,
	ZIndex = 20,
	Parent = layer,
})
corner(watermark, 8)
local watermarkAccent = create("Frame", {
	Name = "Accent",
	Position = UDim2.fromOffset(6, 6),
	Size = UDim2.fromOffset(4, 16),
	BackgroundColor3 = Theme.Accent,
	BorderSizePixel = 0,
	Parent = watermark,
})
corner(watermarkAccent, 2)
local watermarkLabel = create("TextLabel", {
	Name = "Label",
	Text = "",
	Font = Enum.Font.GothamBold,
	TextSize = 12,
	TextColor3 = Theme.TextActive,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextYAlignment = Enum.TextYAlignment.Center,
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(16, 0),
	Size = UDim2.new(1, -22, 1, 0),
	Parent = watermark,
})

local crossLines = {
	newLine(layer, "CrossLeft"),
	newLine(layer, "CrossRight"),
	newLine(layer, "CrossTop"),
	newLine(layer, "CrossBottom"),
}
for _, line in ipairs(crossLines) do
	line.ZIndex = 4
end

local crossDot, crossDotStroke = newCircle(layer, "CrossDot")
crossDot.ZIndex = 4

--// Per-player visuals

local MAIN_CHAM_PARTS = {
	Head = true, Torso = true, ["Left Arm"] = true, ["Right Arm"] = true, ["Left Leg"] = true, ["Right Leg"] = true,
	UpperTorso = true, LowerTorso = true,
	LeftUpperArm = true, LeftLowerArm = true, LeftHand = true,
	RightUpperArm = true, RightLowerArm = true, RightHand = true,
	LeftUpperLeg = true, LeftLowerLeg = true, LeftFoot = true,
	RightUpperLeg = true, RightLowerLeg = true, RightFoot = true,
}

local playerVisuals = {}

local function newChamFrame()
	local f = create("Frame", {
		Name = "Cham",
		BackgroundColor3 = WHITE,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 1,
		Parent = layer,
	})
	local s = create("UIStroke", { Color = WHITE, Thickness = 1, Transparency = 0, Parent = f })
	return { f = f, s = s }
end

local function getVisuals(player)
	local v = playerVisuals[player]
	if not v then
		local box, boxStroke = newBox(layer, "Box")
		local headDot, headDotStroke = newCircle(layer, "HeadDot")
		local hbOutline, hbStroke = newBox(layer, "HealthBarOutline")
		local hbFill = create("Frame", {
			Name = "HealthBarFill",
			BackgroundColor3 = WHITE,
			BorderSizePixel = 0,
			Visible = false,
			ZIndex = 2,
			Parent = layer,
		})
		v = {
			esp = newText(layer, "ESP"),
			box = box,
			boxStroke = boxStroke,
			boxLines = {
				newLine(layer, "BoxLine1"),
				newLine(layer, "BoxLine2"),
				newLine(layer, "BoxLine3"),
				newLine(layer, "BoxLine4"),
			},
			tracer = newLine(layer, "Tracer"),
			headDot = headDot,
			headDotStroke = headDotStroke,
			hbOutline = hbOutline,
			hbStroke = hbStroke,
			hbFill = hbFill,
			chams = {},
		}
		playerVisuals[player] = v
	end
	return v
end

local function hidePlayerVisuals(v)
	v.esp.Visible = false
	v.box.Visible = false
	for _, l in ipairs(v.boxLines) do
		l.Visible = false
	end
	v.tracer.Visible = false
	v.headDot.Visible = false
	v.hbOutline.Visible = false
	v.hbFill.Visible = false
	for _, c in ipairs(v.chams) do
		c.f.Visible = false
	end
end

local function destroyVisualsFor(player)
	local v = playerVisuals[player]
	if not v then
		return
	end
	playerVisuals[player] = nil
	v.esp:Destroy()
	v.box:Destroy()
	for _, l in ipairs(v.boxLines) do
		l:Destroy()
	end
	v.tracer:Destroy()
	v.headDot:Destroy()
	v.hbOutline:Destroy()
	v.hbFill:Destroy()
	for _, c in ipairs(v.chams) do
		c.f:Destroy()
	end
end

local function resetVisuals()
	local list = {}
	for player in pairs(playerVisuals) do
		list[#list + 1] = player
	end
	for _, player in ipairs(list) do
		destroyVisualsFor(player)
	end
	fovCircle.Visible = false
	snapLine.Visible = false
	watermark.Visible = false
	for _, l in ipairs(crossLines) do
		l.Visible = false
	end
	crossDot.Visible = false
end

connect(Players.PlayerRemoving, function(player)
	destroyVisualsFor(player)
end)

--// Aimbot

local aimLocked = nil
local aimLockDistance = 0
local aimOriginalSensitivity = UserInputService.MouseDeltaSensitivity
local aimTween = nil
local aimSmoothedDir = nil
local aimLastTime = 0

function cancelLock()
	aimLocked = nil
	aimSmoothedDir = nil
	if aimTween then
		pcall(function()
			aimTween:Cancel()
		end)
		aimTween = nil
	end
	if aimOriginalSensitivity ~= nil then
		UserInputService.MouseDeltaSensitivity = aimOriginalSensitivity
	end
end

local function aimbotActive()
	return State["aimbot.enabled"] == true and (State["aimbot.toggle"] == true or aimRunning)
end

local function getHotkeyTarget()
	local key = State["aimbot.hotkey"]
	if type(key) ~= "string" or key == "" then
		return nil, nil
	end
	if #key == 1 then
		local ok, item = pcall(function()
			return Enum.KeyCode[string.upper(key)]
		end)
		if ok and item then
			return "KeyCode", item
		end
		return nil, nil
	end
	local ok1, uit = pcall(function()
		return Enum.UserInputType[key]
	end)
	if ok1 and uit then
		return "UserInputType", uit
	end
	local ok2, kc = pcall(function()
		return Enum.KeyCode[key]
	end)
	if ok2 and kc then
		return "KeyCode", kc
	end
	return nil, nil
end

local function hotkeyMatches(input)
	local kind, item = getHotkeyTarget()
	if not kind then
		return false
	end
	if kind == "KeyCode" then
		return input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode == item
	end
	return input.UserInputType == item
end

local function aimWallBlocked(cam, part, char)
	local callOk, obscuring = pcall(function()
		return cam:GetPartsObscuringTarget({ part.Position }, char:GetDescendants())
	end)
	return callOk and obscuring ~= nil and #obscuring > 0
end

local function checkAimTarget(p, cam, lockPart, wallCheckOn)
	if not p or p == LocalPlayer or not p.Character then
		return false, nil, nil
	end
	local char = p.Character
	local part = char:FindFirstChild(lockPart)
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not part or not hum then
		return false, nil, nil
	end
	if State["aimbot.teamCheck"] and isTeammate(p) then
		return false, nil, nil
	end
	if State["aimbot.aliveCheck"] and hum.Health <= 0 then
		return false, nil, nil
	end
	if wallCheckOn and aimWallBlocked(cam, part, char) then
		return false, nil, nil
	end
	return true, char, part
end

local function updateAim(cam, mouse, vp)
	-- Toggle ON  -> auto aim (always active while Enabled)
	-- Toggle OFF -> aim only while the Hotkey is held
	if not aimbotActive() then
		if aimLocked then
			cancelLock()
		end
		return
	end

	local lockPart = State["aimbot.lockPart"] or "Head"
	local required = State["aimbot.fovEnabled"] and State["aimbot.fovAmount"] or 2000
	local ignoreWalls = State["rivals.wallbang"] == true
	local wallCheckOn = State["aimbot.wallCheck"] == true and not ignoreWalls

	if not aimLocked then
		aimLockDistance = required
		for _, p in ipairs(Players:GetPlayers()) do
			local ok, char, part = checkAimTarget(p, cam, lockPart, wallCheckOn)
			if ok then
				local screen, onScreen = cam:WorldToViewportPoint(part.Position)
				if onScreen and screen.Z > 0 then
					local dist = (mouse - Vector2.new(screen.X, screen.Y)).Magnitude
					if dist <= aimLockDistance then
						aimLockDistance = dist
						aimLocked = p
						aimSmoothedDir = nil
					end
				end
			end
		end
	else
		local ok, char, part = checkAimTarget(aimLocked, cam, lockPart, wallCheckOn)
		if ok then
			local screen = cam:WorldToViewportPoint(part.Position)
			-- Keep the lock while the target is in front of the camera and not
			-- far off-screen. Do not drop it just because the target touches
			-- the viewport edge while the camera is still turning toward it.
			if screen.Z <= 0 or screen.X < -160 or screen.X > vp.X + 160 or screen.Y < -160 or screen.Y > vp.Y + 160 then
				cancelLock()
			end
		else
			cancelLock()
		end
	end

	if not (aimLocked and aimLocked.Character) then
		return
	end
	local char = aimLocked.Character
	local part = char:FindFirstChild(lockPart)
	if not part then
		cancelLock()
		return
	end

	-- Silent aim: never move the camera. The Rivals hooks redirect the shot
	-- to the locked target instead (see the Rivals section below).
	if State["aimbot.silent"] == true then
		return
	end

	-- Prediction (lead): aim at where the target will be after the
	-- projectile travel time + ping compensation.
	local aimPos = part.Position
	if State["aimbot.prediction"] then
		local root = char:FindFirstChild("HumanoidRootPart")
		local velocity = root and root.AssemblyLinearVelocity or Vector3.zero
		if velocity.Magnitude > 0.5 then
			local dist = (part.Position - cam.CFrame.Position).Magnitude
			local speed = math.max(State["aimbot.predictionSpeed"] or 800, 1)
			local ping = State["aimbot.predictionPing"] or 0
			local lead = dist / speed + ping
			aimPos = part.Position + velocity * lead
		end
	end

	local camPos = cam.CFrame.Position
	local goalDir = aimPos - camPos
	if goalDir.Magnitude < 0.01 then
		return
	end
	goalDir = goalDir.Unit

	local now = os.clock()
	local dt = math.clamp(now - (aimLastTime > 0 and aimLastTime or now), 0, 0.1)
	aimLastTime = now

	if State["aimbot.thirdPerson"] and mousemoverel then
		local screen = cam:WorldToViewportPoint(aimPos)
		local center = Vector2.new(vp.X * 0.5, vp.Y * 0.5)
		local k = math.clamp(tonumber(State["aimbot.thirdPersonSensitivity"]) or 1, 0.1, 5)
		mousemoverel((screen.X - center.X) * k, (screen.Y - center.Y) * k)
		return
	end

	local sens = tonumber(State["aimbot.sensitivity"]) or 0
	local dir
	if sens <= 0 then
		dir = goalDir
	else
		local startDir = aimSmoothedDir
		if not startDir then
			local look = cam.CFrame.LookVector
			-- Always start from the player's current view direction so the
			-- camera takes the short way to the target and never flips around.
			if look:Dot(goalDir) < 0.999 then
				startDir = look
			else
				startDir = goalDir
			end
		end
		local alpha = 1 - math.exp(-dt / sens)
		dir = startDir:Lerp(goalDir, math.clamp(alpha, 0, 1))
		if dir.Magnitude < 0.001 then
			dir = goalDir
		else
			dir = dir.Unit
		end
	end
	aimSmoothedDir = dir
	-- Set the camera directly every frame (no tween). Tweening a CFrame that
	-- the default camera module rewrites each frame caused the camera to
	-- jitter and sometimes swing the wrong way.
	cam.CFrame = CFrame.lookAt(camPos, camPos + dir)
	UserInputService.MouseDeltaSensitivity = 0
end

local function updateFovCircle(mouse)
	if State["aimbot.enabled"] and State["aimbot.fovEnabled"] and State["aimbot.fovVisible"] then
		local color = aimLocked and State["aimbot.fovLockedColor"] or State["aimbot.fovColor"]
		setCircle(fovCircle, fovStroke, mouse, State["aimbot.fovAmount"], color, State["aimbot.fovTransparency"], State["aimbot.fovThickness"], State["aimbot.fovFilled"])
	else
		fovCircle.Visible = false
	end
end

--// Rivals: Wallbang (silent teleport) + Silent Aim + No Spread + Spinbot
--
-- Nothing here installs global metamethod hooks (__namecall) or uses
-- hookfunction. The only game function that gets wrapped is the Gun module's
-- StartShooting (a plain table field assignment, restored on destroy/unload).
-- Wallbang teleports the local character next to the target only for the
-- duration of one shot and restores it immediately in the same call.

local wallbangTarget = nil -- { player, character, part }
local wallbangLastFire = -math.huge
local wallbangMouseDown = false

-- Rivals modules (resolved lazily while a Rivals feature is enabled)
local rivals = {
	util = nil,
	cons = nil,
	elib = nil,
	fctrl = nil,
	useRem = nil,
	gun = nil,
	nextResolve = 0,
	gunWrapper = nil,
	gunOriginal = nil,
}

local function silentAimActive()
	return State["aimbot.enabled"] == true
		and State["aimbot.silent"] == true
		and aimbotActive()
		and aimLocked ~= nil
		and aimLocked.Character ~= nil
end

local function getSilentTarget()
	if not silentAimActive() then
		return nil
	end
	local char = aimLocked.Character
	local part = char and char:FindFirstChild(State["aimbot.lockPart"] or "Head")
	if part then
		return { player = aimLocked, character = char, part = part }
	end
	return nil
end

local function getCharacterFromPart(inst)
	local node = inst
	for _ = 1, 6 do
		if not node or node == workspace then
			break
		end
		local ok, hum = pcall(function()
			return node:FindFirstChildOfClass("Humanoid")
		end)
		if ok and hum then
			return node
		end
		local okP, parent = pcall(function()
			return node.Parent
		end)
		node = okP and parent or nil
	end
	return nil
end

local function getCharRoot(char)
	if not char then
		return nil
	end
	local root = char:FindFirstChild("HumanoidRootPart")
	if root then
		return root
	end
	local ok, primary = pcall(function()
		return char.PrimaryPart
	end)
	if ok then
		return primary
	end
	return nil
end

local function getEyePos(char, root)
	local head = char and char:FindFirstChild("Head")
	if head then
		return head.Position
	end
	if root then
		return root.Position + Vector3.new(0, 1.5, 0)
	end
	return nil
end

local function tryRequire(inst)
	if not inst then
		return nil
	end
	local ok, mod = pcall(require, inst)
	if ok and type(mod) == "table" then
		return mod
	end
	return nil
end

local function resolveRivalsModules()
	local mods = ReplicatedStorage:FindFirstChild("Modules")
	if mods then
		if not rivals.util then
			rivals.util = tryRequire(mods:FindFirstChild("Utility"))
		end
		if not rivals.cons then
			rivals.cons = tryRequire(mods:FindFirstChild("CONSTANTS"))
		end
		if not rivals.elib then
			rivals.elib = tryRequire(mods:FindFirstChild("EnumLibrary"))
		end
	end
	local psc = LocalPlayer:FindFirstChild("PlayerScripts")
	if not rivals.gun and psc then
		local pmods = psc:FindFirstChild("Modules")
		local itemTypes = pmods and pmods:FindFirstChild("ItemTypes")
		if itemTypes then
			rivals.gun = tryRequire(itemTypes:FindFirstChild("Gun"))
		end
	end
	local ctrls = psc and psc:FindFirstChild("Controllers")
	local fcInst = ctrls and ctrls:FindFirstChild("FighterController")
	if fcInst and not rivals.fctrl then
		rivals.fctrl = tryRequire(fcInst)
	end
	local rems = ReplicatedStorage:FindFirstChild("Remotes")
	local repl = rems and rems:FindFirstChild("Replication")
	local fighter = repl and repl:FindFirstChild("Fighter")
	local useItem = fighter and fighter:FindFirstChild("UseItem")
	if useItem then
		rivals.useRem = useItem
	end
end

local function ensureRivalsModules()
	if rivals.util and rivals.fctrl and rivals.gun then
		return true
	end
	local now = os.clock()
	if now < rivals.nextResolve then
		return false
	end
	rivals.nextResolve = now + 1
	pcall(resolveRivalsModules)
	return rivals.util ~= nil
end

local function getLocalFighter()
	local fctrl = rivals.fctrl
	if not fctrl then
		return nil
	end
	local ok, lf = pcall(function()
		local f = fctrl.LocalFighter
		if not f and type(fctrl.GetFighter) == "function" then
			f = fctrl:GetFighter(LocalPlayer)
		end
		return f
	end)
	if ok then
		return lf
	end
	return nil
end

-- Builds the same encoded camera/shot data Rivals weapons send to the server:
--   [0] = origin CFrame, [1] = look CFrame, [2] = hit instance, [3] = hit CFrame
-- The raycast uses an Include filter containing only the target's character,
-- so walls between the shooter and the target are ignored.
local function buildAimCameraData(lf, tgt, offCf, rawCf)
	local util = rivals.util
	if not util or type(util.Raycast) ~= "function" then
		return nil
	end
	local char = tgt.character
	local part = tgt.part
	if not char or not part or not part.Parent then
		return nil
	end
	local hd = char:FindFirstChild("Head") or part
	local rt = char:FindFirstChild("HumanoidRootPart") or part
	local aPos = (hd and hd.Position) or (rt and rt.Position)
	if not aPos then
		return nil
	end
	local lc = LocalPlayer.Character
	local lh = lc and (lc:FindFirstChild("Head") or lc:FindFirstChild("HumanoidRootPart"))
	local cam = workspace.CurrentCamera
	local oPos = (lh and lh.Position) or (cam and cam.CFrame.Position) or aPos

	local lCf = CFrame.lookAt(oPos, aPos)
	if offCf then
		lCf = lCf * offCf
	end
	local oCf = CFrame.new(oPos) * lCf.Rotation

	local wl = {}
	if lf and type(lf.GetRaycastWhitelist) == "function" then
		local ok, w = pcall(lf.GetRaycastWhitelist, lf, true)
		if ok and type(w) == "table" then
			for i, v in ipairs(w) do
				wl[i] = v
			end
		end
	end
	if hd and not table.find(wl, hd) then
		table.insert(wl, hd)
	end
	if rt and not table.find(wl, rt) then
		table.insert(wl, rt)
	end

	local maxD = (rivals.cons and tonumber(rivals.cons.MAX_RAYCAST_DISTANCE)) or 1000
	local okRay, ray = pcall(function()
		return util:Raycast(oPos, oPos + lCf.LookVector * maxD, maxD, wl, Enum.RaycastFilterType.Include)
	end)
	if not okRay then
		return nil
	end
	local hInst = (ray and ray.Instance) or hd or rt
	local hPos = (ray and ray.Instance and ray.Position) or aPos
	local okRel, rCf = pcall(function()
		return hInst.CFrame:ToObjectSpace(CFrame.new(hPos))
	end)
	if not okRel then
		return nil
	end

	local dat = {
		[utf8.char(0)] = oCf,
		[utf8.char(1)] = lCf,
		[utf8.char(2)] = hInst,
		[utf8.char(3)] = rCf,
	}
	if not rawCf then
		if type(util.EncodeCFrame) ~= "function" then
			return nil
		end
		for _, k in ipairs({ utf8.char(0), utf8.char(1), utf8.char(3) }) do
			if dat[k] then
				local okEnc, enc = pcall(util.EncodeCFrame, util, dat[k])
				if not okEnc then
					return nil
				end
				dat[k] = enc
			end
		end
	end
	return dat, ray, oPos, hPos
end

-- Rewrites a shot packet to aim at the target while keeping the exact format
-- (encoded tables or raw CFrames) and any extra return values.
local function rewriteCameraData(lf, tgt, data)
	if type(data) ~= "table" or not tgt or not tgt.part or not tgt.part.Parent then
		return nil
	end
	local k0, k1, k2, k3 = utf8.char(0), utf8.char(1), utf8.char(2), utf8.char(3)
	local v0, v1 = data[k0], data[k1]
	local encoded = type(v0) == "table" or type(v1) == "table"
	local util = rivals.util
	local decode = util and util.DecodeCFrame
	local encode = util and util.EncodeCFrame
	local cf0, cf1
	if typeof(v0) == "CFrame" then
		cf0 = v0
	elseif type(v0) == "table" and type(decode) == "function" then
		local ok, cf = pcall(decode, util, v0)
		if ok and typeof(cf) == "CFrame" then
			cf0 = cf
		end
	end
	if typeof(v1) == "CFrame" then
		cf1 = v1
	elseif type(v1) == "table" and type(decode) == "function" then
		local ok, cf = pcall(decode, util, v1)
		if ok and typeof(cf) == "CFrame" then
			cf1 = cf
		end
	end

	local okPos, aimPos = pcall(function()
		return tgt.part.Position
	end)
	if not okPos or aimPos == nil then
		return nil
	end
	if cf0 and cf1 then
		local out = table.clone(data)
		local aim0 = CFrame.lookAt(cf0.Position, aimPos)
		local aim1 = CFrame.lookAt(cf1.Position, aimPos)
		if encoded then
			if type(encode) ~= "function" then
				return nil
			end
			local okE0, enc0 = pcall(encode, util, aim0)
			local okE1, enc1 = pcall(encode, util, aim1)
			if not (okE0 and okE1 and enc0 ~= nil and enc1 ~= nil) then
				return nil
			end
			out[k0] = enc0
			out[k1] = enc1
		else
			out[k0] = aim0
			out[k1] = aim1
		end
		out[k2] = tgt.part
		local offCf = tgt.part.CFrame:ToObjectSpace(CFrame.new(aimPos))
		if encoded then
			local okE3, enc3 = pcall(encode, util, offCf)
			if okE3 then
				out[k3] = enc3
			else
				out[k3] = nil
			end
		else
			out[k3] = offCf
		end
		return out
	end

	-- Fallback when the original packet cannot be decoded: build a complete
	-- packet in the same encoding the game used.
	local ok, dat = pcall(buildAimCameraData, lf, tgt, nil, not encoded)
	if ok and type(dat) == "table" then
		return dat
	end
	return nil
end

--// Wallbang: silent teleport

-- True when the target can be hit from `origin` without anything in between.
local function isShotClear(origin, tgt)
	local part = tgt and tgt.part
	local char = tgt and tgt.character
	if not origin or not part or not part.Parent then
		return false
	end
	local okDir, dir = pcall(function()
		return part.Position - origin
	end)
	if not okDir or typeof(dir) ~= "Vector3" then
		return false
	end
	local dist = dir.Magnitude
	if dist < 0.5 then
		return true
	end
	-- Real geometry check (the target's character is NOT whitelisted, so any
	-- wall between shooter and target shows up as the hit instance).
	local okCast, hit = pcall(function()
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { LocalPlayer.Character }
		params.IgnoreWater = true
		return workspace:Raycast(origin, dir, params)
	end)
	if okCast then
		if hit == nil then
			return true
		end
		return getCharacterFromPart(hit.Instance) == char
	end
	-- Fallback for executors without Workspace:Raycast access.
	if rivals.util and type(rivals.util.Raycast) == "function" then
		local okU, ray = pcall(function()
			local wl = {}
			if LocalPlayer.Character then
				wl = { LocalPlayer.Character }
			end
			return rivals.util:Raycast(origin, origin + dir, dist, wl, Enum.RaycastFilterType.Exclude)
		end)
		if okU and ray and ray.Instance then
			return getCharacterFromPart(ray.Instance) == char
		end
	end
	return false
end

-- True when the teleport eye position is not embedded in a wall/obstacle.
local function isSpotClear(eyePos, tgt)
	local part = tgt and tgt.part
	local char = tgt and tgt.character
	if not part or not part.Parent then
		return false
	end
	local ok, blocked = pcall(function()
		local delta = eyePos - part.Position
		local dist = delta.Magnitude
		if dist < 1 then
			return false
		end
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		local wl = {}
		if LocalPlayer.Character then
			table.insert(wl, LocalPlayer.Character)
		end
		if char then
			table.insert(wl, char)
		end
		params.FilterDescendantsInstances = wl
		params.IgnoreWater = true
		local hit = workspace:Raycast(part.Position, delta, params)
		if hit and hit.Distance and hit.Distance < dist - 0.5 then
			return true
		end
		return false
	end)
	if not ok then
		return true
	end
	return not blocked
end

-- Finds a spot next to the target that has a clear line of sight to it.
local function findTeleportCFrame(tgt)
	local localChar = LocalPlayer.Character
	local root = getCharRoot(localChar)
	if not localChar or not root or not root.Parent or not tgt or not tgt.part or not tgt.part.Parent then
		return nil
	end
	local okPos, targetPos = pcall(function()
		return tgt.part.Position
	end)
	if not okPos or typeof(targetPos) ~= "Vector3" then
		return nil
	end
	local tRoot = tgt.character and getCharRoot(tgt.character)
	local tRootPos = tRoot and tRoot.Position
	local baseY = (tRootPos and tRootPos.Y) or (targetPos.Y - 1.5)
	local eyeOffset = 1.5
	local lHead = localChar:FindFirstChild("Head")
	if lHead then
		pcall(function()
			eyeOffset = math.clamp(lHead.Position.Y - root.Position.Y, 0.5, 4)
		end)
	end
	local curPos = root.Position
	local dx, dz = curPos.X - targetPos.X, curPos.Z - targetPos.Z
	local flat = math.sqrt(dx * dx + dz * dz)
	if flat < 0.01 then
		local cam = workspace.CurrentCamera
		local lv = (cam and cam.CFrame.LookVector) or Vector3.new(0, 0, -1)
		dx, dz = -lv.X, -lv.Z
		flat = math.sqrt(dx * dx + dz * dz)
	end
	if flat < 0.01 then
		dx, dz, flat = 0, 1, 1
	end
	dx, dz = dx / flat, dz / flat

	local dists = { 4.5, 3.5, 6, 8 }
	local angles = { 0, 45, -45, 90, -90, 135, -135, 180 }
	for _, d in ipairs(dists) do
		for _, ang in ipairs(angles) do
			local rad = math.rad(ang)
			local cs, sn = math.cos(rad), math.sin(rad)
			local ox = dx * cs - dz * sn
			local oz = dx * sn + dz * cs
			local candPos = Vector3.new(targetPos.X + ox * d, baseY, targetPos.Z + oz * d)
			local eyePos = candPos + Vector3.new(0, eyeOffset, 0)
			if isShotClear(eyePos, tgt) and isSpotClear(eyePos, tgt) then
				return CFrame.new(candPos, Vector3.new(targetPos.X, eyePos.Y, targetPos.Z)), candPos
			end
		end
	end
	return nil
end

-- Moves the local character to the teleport spot (all parts immediately) and
-- remembers everything needed to put it back.
local function beginSilentTeleport(tgt)
	local localChar = LocalPlayer.Character
	local root = getCharRoot(localChar)
	if not localChar or not root or not root.Parent then
		return nil
	end
	local tpCF, tpPos = findTeleportCFrame(tgt)
	if not tpCF then
		return nil
	end
	local saved = {
		char = localChar,
		root = root,
		cf = root.CFrame,
		pivot = nil,
		lv = nil,
		av = nil,
		active = false,
	}
	pcall(function()
		saved.lv = root.AssemblyLinearVelocity
	end)
	pcall(function()
		saved.av = root.AssemblyAngularVelocity
	end)
	local moved = false
	local okPivot = pcall(function()
		if type(localChar.GetPivot) == "function" and type(localChar.PivotTo) == "function" then
			saved.pivot = localChar:GetPivot()
		end
	end)
	if okPivot and saved.pivot then
		local delta = tpPos - root.Position
		local okMove, res = pcall(function()
			return localChar:PivotTo(saved.pivot + delta)
		end)
		moved = okMove and res ~= false
	end
	if not moved then
		moved = pcall(function()
			root.CFrame = tpCF
		end)
	end
	if not moved then
		return nil
	end
	saved.active = true
	return saved
end

local function endSilentTeleport(saved)
	if not saved or not saved.active then
		return
	end
	saved.active = false
	local char, root = saved.char, saved.root
	if not char or not root or not root.Parent then
		return
	end
	local restored = false
	if saved.pivot then
		local okR = pcall(function()
			char:PivotTo(saved.pivot)
		end)
		restored = okR
	end
	if not restored and saved.cf then
		pcall(function()
			root.CFrame = saved.cf
		end)
	end
	if saved.lv then
		pcall(function()
			root.AssemblyLinearVelocity = saved.lv
		end)
	end
	if saved.av then
		pcall(function()
			root.AssemblyAngularVelocity = saved.av
		end)
	end
end

local function wallbangTeleportNeeded(tgt)
	if State["rivals.wallbang"] ~= true or not tgt or not tgt.part or not tgt.part.Parent then
		return false
	end
	local localChar = LocalPlayer.Character
	local root = getCharRoot(localChar)
	local cam = workspace.CurrentCamera
	local eye = getEyePos(localChar, root) or (cam and cam.CFrame.Position)
	if not eye then
		return false
	end
	local clear = isShotClear(eye, tgt)
	return not clear
end

local function wallbangActive()
	local tgt = wallbangTarget
	return State["rivals.wallbang"] == true and tgt ~= nil and tgt.character ~= nil and tgt.part ~= nil and tgt.part.Parent ~= nil
end

local function getShotTarget()
	local silent = getSilentTarget()
	if silent then
		return silent
	end
	if wallbangActive() then
		return wallbangTarget
	end
	return nil
end

--// Fire rate / equipped weapon helpers

local function setFastCooldown(eq)
	if not eq then
		return
	end
	local cd = 0.00002
	local now = tick()
	eq._shoot_cooldown = now + cd
	eq._shoot_cooldown_no_ammo = 0
	eq._reload_cooldown = 0
	eq._reload_cancel_cooldown = 0
	eq._is_revolver_quick_shooting = nil
	eq._is_input_queueing = false
	local inf = eq.Info
	if type(inf) == "table" then
		inf.ShootCooldown = cd
		inf.BurstCooldown = cd
		inf.QuickShotCooldown = cd
	end
end

local function getEquippedGun(lf)
	if not lf then
		return nil
	end
	local eq = lf.EquippedItem
	if not eq or eq._destroyed then
		return nil
	end
	if eq.IsEquipped == false then
		return nil
	end
	local inf = eq.Info
	local ic = inf and inf.Class
	local it = inf and inf.Type
	local melee = ic == "Melee" or it == "Melee" or (type(eq.StartShooting) ~= "function" and type(eq.Swing) == "function")
	if melee then
		return nil
	end
	if type(eq.StartShooting) == "function" or type(eq.Input) == "function" or (ic ~= nil and ic ~= "Utility" and ic ~= "Consumable") then
		return eq
	end
	return nil
end

--// Gun.StartShooting wrapper (plain table assignment; no hookfunction)

-- Builds the replacement shot payload for the results returned by
-- Gun.StartShooting. Must be called while the character is still at the
-- firing position (for wallbang: while it is teleported next to the target),
-- so the packet origin matches where the shot is actually fired from.
-- Returns (resultIndex, newPayload).
local function computeGunRewrite(rets, tgt, lf, useLocalOrigin)
	if not rets or not tgt or not tgt.part or not tgt.part.Parent then
		return nil, nil
	end
	local idx = nil
	if rets[1] == true and rets[2] == "StartShooting" then
		idx = 3
	else
		for i = 3, rets.n or #rets do
			local v = rets[i]
			if type(v) == "table" and (v[utf8.char(0)] ~= nil or v[utf8.char(1)] ~= nil) then
				idx = i
				break
			end
		end
	end
	if not idx then
		return nil, nil
	end
	local newData = nil
	if not useLocalOrigin and type(rets[idx]) == "table" then
		local okR, d = pcall(rewriteCameraData, lf, tgt, rets[idx])
		if okR and d then
			newData = d
		end
	end
	if not newData then
		-- Teleported shots (and packets that could not be rewritten) are built
		-- from scratch using the character's current (teleported) head position
		-- as the origin, in the same encoding the original packet used.
		local encoded = true
		if type(rets[idx]) == "table" then
			local v0, v1 = rets[idx][utf8.char(0)], rets[idx][utf8.char(1)]
			if typeof(v0) == "CFrame" or typeof(v1) == "CFrame" then
				encoded = false
			end
		end
		local okB, d = pcall(buildAimCameraData, lf, tgt, nil, not encoded)
		if okB and type(d) == "table" then
			newData = d
		end
	end
	if newData then
		return idx, newData
	end
	return nil, nil
end

local function installRivalsGunHook()
	if rivals.gunWrapper then
		return true
	end
	if not rivals.gun then
		ensureRivalsModules()
	end
	local gun = rivals.gun
	if not gun or type(gun.StartShooting) ~= "function" then
		return false
	end
	local original = gun.StartShooting
	local wrapper
	wrapper = function(self, ...)
		local isLocal = true
		local okSelf, cf = pcall(function()
			return self and self.ClientFighter
		end)
		if okSelf and cf and cf.IsLocalPlayer ~= nil then
			isLocal = cf.IsLocalPlayer == true
		end
		if not isLocal then
			return original(self, ...)
		end
		local okTgt, tgt = pcall(getShotTarget)
		if not okTgt or not tgt then
			return original(self, ...)
		end
		local args = table.pack(...)
		local tp = nil
		pcall(function()
			if wallbangTeleportNeeded(tgt) then
				tp = beginSilentTeleport(tgt)
			end
		end)
		local rets
		local newIdx, newData = nil, nil
		local okCall, err = pcall(function()
			rets = table.pack(original(self, table.unpack(args, 1, args.n)))
			local lf = getLocalFighter()
			local okW, i, d = pcall(computeGunRewrite, rets, tgt, lf, tp ~= nil)
			if okW and i and d then
				newIdx, newData = i, d
			end
		end)
		if tp then
			pcall(endSilentTeleport, tp)
		end
		if not okCall then
			error(err, 0)
		end
		if newIdx and newData then
			rets[newIdx] = newData
			if (rets.n or #rets) < newIdx then
				rets.n = newIdx
			end
		end
		return table.unpack(rets, 1, rets.n)
	end
	gun.StartShooting = wrapper
	rivals.gunWrapper = wrapper
	rivals.gunOriginal = original
	return true
end

local function fireRivalsWeapon(tgt)
	local lf = getLocalFighter()
	if not lf or not tgt then
		return false
	end
	local eq = getEquippedGun(lf)
	if not eq then
		return false
	end
	pcall(setFastCooldown, eq)

	local called = false
	if type(eq.Input) == "function" then
		local okI, did = pcall(eq.Input, eq, "StartShooting", false, false)
		if okI and did then
			called = true
		end
	end
	if not called and type(eq.StartShooting) == "function" then
		local okS = pcall(eq.StartShooting, eq, false, false)
		if okS then
			called = true
		end
	end
	if called then
		return true
	end

	-- Server-side fallback: send the shot through the same remote the weapon uses.
	local oid = nil
	if type(eq.Get) == "function" then
		local okG, id = pcall(eq.Get, eq, "ObjectID")
		if okG then
			oid = id
		end
	elseif eq.ObjectID ~= nil then
		oid = eq.ObjectID
	end
	local act = nil
	if type(eq.ToEnum) == "function" then
		local okT, v = pcall(eq.ToEnum, eq, "StartShooting")
		if okT then
			act = v
		end
	end
	if act == nil and rivals.elib and type(rivals.elib.ToEnum) == "function" then
		local okT, v = pcall(rivals.elib.ToEnum, rivals.elib, "StartShooting")
		if okT then
			act = v
		end
	end
	if not (oid and act and rivals.useRem and type(rivals.useRem.FireServer) == "function") then
		return false
	end
	local tp = nil
	pcall(function()
		if wallbangTeleportNeeded(tgt) then
			tp = beginSilentTeleport(tgt)
		end
	end)
	local okB, enc = pcall(buildAimCameraData, lf, tgt, nil, false)
	local sent = false
	if okB and type(enc) == "table" then
		local okR = pcall(function()
			rivals.useRem:FireServer(oid, act, { [utf8.char(1)] = enc }, nil)
		end)
		sent = okR
	end
	if tp then
		pcall(endSilentTeleport, tp)
	end
	return sent
end

local function fireGeneric()
	if type(mouse1click) == "function" then
		local ok = pcall(mouse1click)
		if ok then
			return true
		end
	end
	if type(mouse1press) == "function" and not wallbangMouseDown then
		wallbangMouseDown = true
		pcall(mouse1press)
		task.delay(0.04, function()
			if type(mouse1release) == "function" then
				pcall(mouse1release)
			end
			wallbangMouseDown = false
		end)
		return true
	end
	local char = LocalPlayer.Character
	local tool = char and char:FindFirstChildOfClass("Tool")
	if tool then
		local ok = pcall(function()
			tool:Activate()
		end)
		if ok then
			return true
		end
	end
	return false
end

local function fireWeapon(tgt)
	if fireRivalsWeapon(tgt) then
		return true
	end
	return fireGeneric()
end

function resetWallbang()
	wallbangTarget = nil
	wallbangLastFire = -math.huge
	if wallbangMouseDown and type(mouse1release) == "function" then
		pcall(mouse1release)
	end
	wallbangMouseDown = false
end

local function findWallbangTarget(cam, vp)
	local localChar = LocalPlayer.Character
	local localHum = localChar and localChar:FindFirstChildOfClass("Humanoid")
	if not localChar or (localHum and localHum.Health <= 0) then
		return nil
	end
	local lockPart = State["rivals.lockPart"] or "Head"
	local fov = tonumber(State["rivals.fov"]) or 250
	local maxDist = tonumber(State["rivals.maxDistance"]) or 1000
	local center = Vector2.new(vp.X * 0.5, vp.Y * 0.5)
	local camPos = cam.CFrame.Position
	local best = nil
	local bestScore = math.huge
	for _, p in ipairs(Players:GetPlayers()) do
		if p ~= LocalPlayer and p.Character then
			local char = p.Character
			local part = char:FindFirstChild(lockPart)
			local hum = char:FindFirstChildOfClass("Humanoid")
			if part and hum then
				local ok = true
				if State["rivals.teamCheck"] and isTeammate(p) then
					ok = false
				end
				if ok and State["rivals.aliveCheck"] and hum.Health <= 0 then
					ok = false
				end
				if ok then
					local worldDist = (part.Position - camPos).Magnitude
					if worldDist <= maxDist then
						local screen, onScreen = cam:WorldToViewportPoint(part.Position)
						if onScreen and screen.Z > 0 then
							local screenDist = (center - Vector2.new(screen.X, screen.Y)).Magnitude
							if screenDist <= fov then
								local score = screenDist + worldDist * 0.01
								if score < bestScore then
									bestScore = score
									best = { player = p, character = char, part = part }
								end
							end
						end
					end
				end
			end
		end
	end
	return best
end

--// No Spread

local SPREAD_FIELDS = { "ShootAccuracy", "ShootSpread", "QuickShotSpread", "ShootSpreadConsistent", "AimSpreadMultiplier" }
local spreadSaved = setmetatable({}, { __mode = "k" })

local function restoreSpreadItem(item)
	local saved = spreadSaved[item]
	if not saved then
		return
	end
	spreadSaved[item] = nil
	local info = item.Info
	if type(info) ~= "table" then
		return
	end
	for _, f in ipairs(SPREAD_FIELDS) do
		pcall(function()
			info[f] = saved[f]
		end)
	end
end

local function restoreAllSpread()
	for item in pairs(spreadSaved) do
		restoreSpreadItem(item)
	end
end

local function updateNoSpread()
	local want = State["rivals.noSpread"] == true
	local current = nil
	if want then
		local lf = getLocalFighter()
		local eq = getEquippedGun(lf)
		local info = eq and eq.Info
		if type(info) == "table" then
			current = eq
			local saved = spreadSaved[eq]
			if not saved then
				saved = {}
				for _, f in ipairs(SPREAD_FIELDS) do
					local ok, v = pcall(function()
						return info[f]
					end)
					saved[f] = ok and v or nil
				end
				spreadSaved[eq] = saved
			end
			for _, f in ipairs(SPREAD_FIELDS) do
				local val = (f == "ShootSpreadConsistent") and true or 0
				pcall(function()
					info[f] = val
				end)
			end
		end
	end
	for item in pairs(spreadSaved) do
		if item ~= current then
			restoreSpreadItem(item)
		end
	end
end

--// Spinbot

local spinState = {
	displaced = false,
	realCF = nil,
	char = nil,
	root = nil,
	yaw = 0,
}

local function restoreSpin()
	local st = spinState
	if not st.displaced then
		return
	end
	st.displaced = false
	local root = st.root
	local real = st.realCF
	st.realCF = nil
	if root and root.Parent and real then
		pcall(function()
			root.CFrame = real
		end)
	end
end

local function updateSpinbot(dt)
	if State["rivals.spinbot"] ~= true then
		if spinState.displaced then
			restoreSpin()
		end
		return
	end
	local char = LocalPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not char or not root or not root.Parent or (hum and hum.Health <= 0) then
		if spinState.displaced then
			restoreSpin()
		end
		return
	end
	if spinState.displaced and spinState.root ~= root then
		restoreSpin()
	end
	local current = root.CFrame
	local speed = tonumber(State["rivals.spinSpeed"]) or 720
	spinState.yaw = (spinState.yaw + math.rad(speed) * math.max(tonumber(dt) or 0, 0)) % (math.pi * 2)
	local ok = pcall(function()
		root.CFrame = CFrame.new(current.Position) * CFrame.Angles(0, spinState.yaw, 0)
	end)
	if ok then
		spinState.displaced = true
		spinState.realCF = current
		spinState.char = char
		spinState.root = root
	end
end

connect(RunService.Heartbeat, function(dt)
	local okS, errS = pcall(updateSpinbot, dt)
	if not okS then
		warn("[AirHubMenu] Spinbot error: " .. tostring(errS))
	end
	local okN, errN = pcall(updateNoSpread)
	if not okN then
		warn("[AirHubMenu] NoSpread error: " .. tostring(errN))
	end
end)

RunService:BindToRenderStep("AirHubUI_SpinRestore", Enum.RenderPriority.First.Value - 1, function()
	if spinState.displaced then
		pcall(restoreSpin)
	end
end)

--// Per-frame Rivals update

local function updateRivals(cam, vp)
	-- No Spread is independent of Wallbang / Silent Aim.
	local okNS, errNS = pcall(updateNoSpread)
	if not okNS then
		warn("[AirHubMenu] NoSpread error: " .. tostring(errNS))
	end
	local wallbangOn = State["rivals.wallbang"] == true
	local silentMode = State["aimbot.enabled"] == true and State["aimbot.silent"] == true and aimbotActive()
	if wallbangOn or silentMode then
		ensureRivalsModules()
		pcall(installRivalsGunHook)
	elseif State["rivals.noSpread"] == true then
		ensureRivalsModules()
	end

	if not wallbangOn and not silentMode then
		if wallbangTarget then
			resetWallbang()
		end
		return
	end

	local silentTgt = getSilentTarget()
	local wbTarget = nil
	if wallbangOn then
		wbTarget = findWallbangTarget(cam, vp)
		if aimbotActive() and aimLocked and aimLocked.Character then
			local part = aimLocked.Character:FindFirstChild(State["rivals.lockPart"] or "Head")
			if part then
				wbTarget = { player = aimLocked, character = aimLocked.Character, part = part }
			end
		end
	end
	wallbangTarget = wbTarget

	local shotTarget = silentTgt or wbTarget
	if not shotTarget then
		wallbangLastFire = 0
		return
	end

	if State["rivals.autoFire"] then
		local interval = math.max(tonumber(State["rivals.fireRate"]) or 100, 30) / 1000
		local now = os.clock()
		if now - wallbangLastFire >= interval then
			wallbangLastFire = now
			fireWeapon(shotTarget)
		end
	end
end

-- Restores every Rivals-side mutation before unload.
local function shutdownRivals()
	resetWallbang()
	pcall(restoreSpin)
	pcall(restoreAllSpread)
	pcall(function()
		RunService:UnbindFromRenderStep("AirHubUI_SpinRestore")
	end)
	if rivals.gunWrapper then
		local gun = rivals.gun
		if gun and gun.StartShooting == rivals.gunWrapper and rivals.gunOriginal then
			pcall(function()
				gun.StartShooting = rivals.gunOriginal
			end)
		end
		rivals.gunWrapper = nil
		rivals.gunOriginal = nil
	end
end

--// Crosshair

local function updateCrosshair(vp, mouse)
	if State["crosshair.enabled"] then
		local axisX, axisY
		if State["crosshair.position"] == "Center" then
			axisX, axisY = vp.X * 0.5, vp.Y * 0.5
		else
			axisX, axisY = mouse.X, mouse.Y
		end
		local rot = math.rad(State["crosshair.rotation"])
		local gap = State["crosshair.gapSize"]
		local size = State["crosshair.size"]
		local thickness = State["crosshair.thickness"]
		local color = State["crosshair.color"]
		local transparency = State["crosshair.transparency"]
		local cosR, sinR = math.cos(rot), math.sin(rot)
		local cosN, sinN = math.cos(-rot), math.sin(-rot)

		setLine(crossLines[1], Vector2.new(axisX - cosR * gap, axisY - sinR * gap), Vector2.new(axisX - cosR * (size + gap), axisY - sinR * (size + gap)), color, transparency, thickness)
		setLine(crossLines[2], Vector2.new(axisX + cosR * gap, axisY + sinR * gap), Vector2.new(axisX + cosR * (size + gap), axisY + sinR * (size + gap)), color, transparency, thickness)
		setLine(crossLines[3], Vector2.new(axisX - sinN * gap, axisY - cosN * gap), Vector2.new(axisX - sinN * (size + gap), axisY - cosN * (size + gap)), color, transparency, thickness)
		setLine(crossLines[4], Vector2.new(axisX + sinN * gap, axisY + cosN * gap), Vector2.new(axisX + sinN * (size + gap), axisY + cosN * (size + gap)), color, transparency, thickness)

		if State["crosshair.centerDot"] then
			setCircle(crossDot, crossDotStroke, Vector2.new(axisX, axisY), State["crosshair.centerDotSize"], State["crosshair.centerDotColor"], State["crosshair.centerDotTransparency"], State["crosshair.centerDotThickness"] or 1, State["crosshair.centerDotFilled"])
		else
			crossDot.Visible = false
		end
	else
		for i = 1, 4 do
			crossLines[i].Visible = false
		end
		crossDot.Visible = false
	end
end

--// Wall Hack (ESP / Boxes / Chams / Tracers / Head Dots / Health Bars)

local FONT_MAP = {
	UI = Enum.Font.GothamMedium,
	System = Enum.Font.SourceSans,
	Plex = Enum.Font.Roboto,
	Monospace = Enum.Font.Code,
}

local function getVisualTarget()
	local player, part = nil, nil
	if aimLocked and aimLocked.Character then
		player = aimLocked
		part = aimLocked.Character:FindFirstChild(State["aimbot.lockPart"] or "Head") or aimLocked.Character:FindFirstChild("Head")
	end
	if not player and wallbangTarget and wallbangTarget.player and wallbangTarget.character == wallbangTarget.player.Character then
		player = wallbangTarget.player
		part = wallbangTarget.part
		if not part or not part.Parent then
			part = wallbangTarget.character and (wallbangTarget.character:FindFirstChild("Head") or wallbangTarget.character:FindFirstChild("HumanoidRootPart"))
		end
	end
	return player, part
end

local function updateSnapline(cam, vp, mouse, targetPlayer, targetPart)
	if not State["wallhack.enabled"] or not State["visuals.snaplines.enabled"] or not targetPlayer or not targetPart or not targetPart.Parent then
		snapLine.Visible = false
		return
	end
	local screen, onScreen = cam:WorldToViewportPoint(targetPart.Position)
	if not onScreen or screen.Z <= 0 then
		snapLine.Visible = false
		return
	end
	local from
	local startFrom = State["visuals.snaplines.startFrom"]
	if startFrom == "Center" then
		from = Vector2.new(vp.X * 0.5, vp.Y * 0.5)
	elseif startFrom == "Mouse" then
		from = Vector2.new(mouse.X, mouse.Y)
	else
		from = Vector2.new(vp.X * 0.5, vp.Y)
	end
	setLine(snapLine, from, Vector2.new(screen.X, screen.Y), resolveVisualColor(State["visuals.snaplines.color"], false), State["visuals.snaplines.transparency"], State["visuals.snaplines.thickness"])
end

local function updatePlayers(cam, vp, mouse)
	if not State["wallhack.enabled"] then
		for _, v in pairs(playerVisuals) do
			hidePlayerVisuals(v)
		end
		snapLine.Visible = false
		return
	end

	local targetPlayer, targetPart = getVisualTarget()
	local targetShown = false

	local espOn = State["esp.enabled"] == true
	local boxesOn = State["boxes.enabled"] == true
	local tracersOn = State["tracers.enabled"] == true
	local headDotsOn = State["headdots.enabled"] == true
	local healthBarsOn = State["healthbar.enabled"] == true
	local chamsOn = State["chams.enabled"] == true
	local boxType3D = State["boxes.type"] == "3D"

	local localChar = LocalPlayer.Character
	local localRoot = localChar and localChar:FindFirstChild("HumanoidRootPart")
	local localPos = localRoot and localRoot.Position

	for _, p in ipairs(Players:GetPlayers()) do
		if p ~= LocalPlayer then
			local v = playerVisuals[p]
			local char = p.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			local root = char and char:FindFirstChild("HumanoidRootPart")
			local head = char and char:FindFirstChild("Head")
			if not (char and hum and root and head) then
				if v then
					hidePlayerVisuals(v)
				end
			else
				local pass = true
				if State["wallhack.aliveCheck"] and hum.Health <= 0 then
					pass = false
				end
				if pass and State["wallhack.teamCheck"] and isTeammate(p) then
					pass = false
				end
				if not pass then
					if v then
						hidePlayerVisuals(v)
					end
				else
					v = v or getVisuals(p)
					local isTarget = targetPlayer ~= nil and targetPlayer == p
					if isTarget then
						targetShown = true
					end
					local rootScreen, rootOnScreen = cam:WorldToViewportPoint(root.Position)
					local headScreen, headOnScreen = cam:WorldToViewportPoint(head.Position)
					if not rootOnScreen then
						hidePlayerVisuals(v)
					else
						--// ESP text
						if espOn and headOnScreen then
							local tool = char:FindFirstChildOfClass("Tool")
							local name = (p.DisplayName == p.Name) and p.Name or (p.DisplayName .. " {" .. p.Name .. "}")
							local content = ""
							if State["esp.displayName"] then
								content = name
							end
							if State["esp.displayHealth"] then
								content = "(" .. tostring(math.floor(hum.Health)) .. ")" .. (State["esp.displayName"] and " " or "") .. content
							end
							if State["esp.displayDistance"] then
								local dist = 0
								if localPos then
									dist = math.floor((root.Position - localPos).Magnitude)
								end
								content = content .. " [" .. tostring(dist) .. "]"
							end
							local text = (tool and ("[" .. tool.Name .. "]\n") or "") .. content
							setTextLabel(v.esp, Vector2.new(headScreen.X, headScreen.Y - State["esp.offset"] - (tool and 10 or 0)), text, resolveVisualColor(State["esp.textColor"], isTarget), State["esp.textTransparency"], State["esp.textSize"], State["esp.outline"], State["esp.outlineColor"], FONT_MAP[State["esp.textFont"]] or Enum.Font.GothamMedium)
						else
							v.esp.Visible = false
						end

						--// Box
						if boxesOn then
							local color = resolveVisualColor(State["boxes.color"], isTarget)
							local transparency = State["boxes.transparency"]
							local thickness = State["boxes.thickness"]
							if boxType3D then
								v.box.Visible = false
								local size = root.Size * State["boxes.increase"]
								local cf = root.CFrame
								local tl = cam:WorldToViewportPoint((cf * CFrame.new(size.X, size.Y, 0)).Position)
								local tr = cam:WorldToViewportPoint((cf * CFrame.new(-size.X, size.Y, 0)).Position)
								local bl = cam:WorldToViewportPoint((cf * CFrame.new(size.X, -size.Y - 0.5, 0)).Position)
								local br = cam:WorldToViewportPoint((cf * CFrame.new(-size.X, -size.Y - 0.5, 0)).Position)
								if tl.Z > 0 and tr.Z > 0 and bl.Z > 0 and br.Z > 0 then
									setLine(v.boxLines[1], Vector2.new(tl.X, tl.Y), Vector2.new(tr.X, tr.Y), color, transparency, thickness)
									setLine(v.boxLines[2], Vector2.new(tr.X, tr.Y), Vector2.new(br.X, br.Y), color, transparency, thickness)
									setLine(v.boxLines[3], Vector2.new(bl.X, bl.Y), Vector2.new(tl.X, tl.Y), color, transparency, thickness)
									setLine(v.boxLines[4], Vector2.new(br.X, br.Y), Vector2.new(bl.X, bl.Y), color, transparency, thickness)
								else
									for i = 1, 4 do
										v.boxLines[i].Visible = false
									end
								end
							else
								for i = 1, 4 do
									v.boxLines[i].Visible = false
								end
								local headOff = cam:WorldToViewportPoint(head.Position + Vector3.new(0, 0.5, 0))
								local legsOff = cam:WorldToViewportPoint(root.Position - Vector3.new(0, 3, 0))
								local width = 2000 / rootScreen.Z
								local height = headOff.Y - legsOff.Y
								if height < 1 then
									height = 1
								end
								setBox(v.box, v.boxStroke, Vector2.new(rootScreen.X - width * 0.5, rootScreen.Y - height * 0.5), Vector2.new(width, height), color, transparency, thickness, State["boxes.filled"])
							end
						else
							v.box.Visible = false
							for i = 1, 4 do
								v.boxLines[i].Visible = false
							end
						end

						--// Tracer
						if tracersOn then
							local from
							local startFrom = State["tracers.startFrom"]
							if startFrom == "Center" then
								from = Vector2.new(vp.X * 0.5, vp.Y * 0.5)
							elseif startFrom == "Mouse" then
								from = Vector2.new(mouse.X, mouse.Y)
							else
								from = Vector2.new(vp.X * 0.5, vp.Y)
							end
							local toPoint
							if boxType3D then
								toPoint = cam:WorldToViewportPoint((root.CFrame * CFrame.new(0, -root.Size.Y - 0.5, 0)).Position)
							else
								toPoint = cam:WorldToViewportPoint(root.Position - Vector3.new(0, 2.5, 0))
							end
							if toPoint.Z > 0 then
								setLine(v.tracer, from, Vector2.new(toPoint.X, toPoint.Y), resolveVisualColor(State["tracers.color"], isTarget), State["tracers.transparency"], State["tracers.thickness"])
							else
								v.tracer.Visible = false
							end
						else
							v.tracer.Visible = false
						end

						--// Head dot
						if headDotsOn and headOnScreen then
							local top = cam:WorldToViewportPoint((head.CFrame * CFrame.new(0, head.Size.Y * 0.5, 0)).Position)
							local bottom = cam:WorldToViewportPoint((head.CFrame * CFrame.new(0, -head.Size.Y * 0.5, 0)).Position)
							local radius = math.abs(top.Y - bottom.Y) - 3
							if radius < 1 then
								radius = 1
							end
							setCircle(v.headDot, v.headDotStroke, Vector2.new(headScreen.X, headScreen.Y), radius, resolveVisualColor(State["headdots.color"], isTarget), State["headdots.transparency"], State["headdots.thickness"], State["headdots.filled"])
						else
							v.headDot.Visible = false
						end

						--// Health bar
						if healthBarsOn and rootScreen.Z > 0 then
							local frac = 0
							if hum.MaxHealth > 0 then
								frac = math.clamp(hum.Health / hum.MaxHealth, 0, 1)
							end
							local r = 255 - math.floor(frac * 255)
							local g = math.floor(frac * 255)
							local b = math.clamp(math.floor(State["healthbar.blue"]), 0, 255)
							local fillColor = Color3.fromRGB(math.clamp(r, 0, 255), math.clamp(g, 0, 255), b)
							local hbSize = State["healthbar.size"]
							local offset = State["healthbar.offset"]
							local posType = State["healthbar.position"]
							local outlinePos, outlineSize, fillPos, fillSize
							if posType == "Top" or posType == "Bottom" then
								local w = 2000 / rootScreen.Z
								outlineSize = Vector2.new(w, hbSize)
								if posType == "Top" then
									outlinePos = Vector2.new(rootScreen.X - w * 0.5, rootScreen.Y - w * 0.5 - offset)
								else
									outlinePos = Vector2.new(rootScreen.X - w * 0.5, rootScreen.Y + w * 0.5 + offset)
								end
								fillPos = outlinePos
								fillSize = Vector2.new(w * frac, hbSize)
							else
								local h = 2500 / rootScreen.Z
								local sideX
								if posType == "Left" then
									local side = cam:WorldToViewportPoint((root.CFrame * CFrame.new(root.Size.X, root.Size.Y * 0.5, 0)).Position)
									sideX = side.X - offset
								else
									local side = cam:WorldToViewportPoint((root.CFrame * CFrame.new(-root.Size.X, root.Size.Y * 0.5, 0)).Position)
									sideX = side.X + offset
								end
								outlineSize = Vector2.new(hbSize, h)
								outlinePos = Vector2.new(sideX, rootScreen.Y - h * 0.5)
								fillSize = Vector2.new(hbSize, h * frac)
								fillPos = Vector2.new(outlinePos.X, outlinePos.Y + h - h * frac)
							end
							v.hbOutline.Position = UDim2.fromOffset(outlinePos.X, outlinePos.Y)
							v.hbOutline.Size = UDim2.fromOffset(outlineSize.X, outlineSize.Y)
							v.hbOutline.BackgroundTransparency = 1
							v.hbOutline.Visible = true
							v.hbStroke.Color = State["healthbar.outlineColor"]
							v.hbStroke.Thickness = 2
							v.hbStroke.Transparency = State["healthbar.transparency"]
							v.hbFill.Position = UDim2.fromOffset(fillPos.X, fillPos.Y)
							v.hbFill.Size = UDim2.fromOffset(fillSize.X, fillSize.Y)
							v.hbFill.BackgroundColor3 = fillColor
							v.hbFill.BackgroundTransparency = State["healthbar.transparency"]
							v.hbFill.Visible = true
						else
							v.hbOutline.Visible = false
							v.hbFill.Visible = false
						end

						--// Chams (per body part, screen-space bounding boxes)
						if chamsOn then
							local parts = {}
							for _, d in ipairs(char:GetDescendants()) do
								if d:IsA("BasePart") and d.Name ~= "HumanoidRootPart" and d.Transparency < 1 then
									parts[#parts + 1] = d
								end
							end
							if not State["chams.entireBody"] then
								local filtered = {}
								for _, part in ipairs(parts) do
									if MAIN_CHAM_PARTS[part.Name] then
										filtered[#filtered + 1] = part
									end
								end
								if #filtered > 0 then
									parts = filtered
								end
							end
							local ci = 0
							local chamColor = resolveVisualColor(State["chams.color"], isTarget)
							local chamTransparency = State["chams.transparency"]
							local chamFilled = State["chams.filled"]
							local chamThickness = State["chams.thickness"]
							for _, part in ipairs(parts) do
								local cf, half = part.CFrame, part.Size * 0.5
								local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
								local okAll = true
								for _, sx in ipairs({ -1, 1 }) do
									for _, sy in ipairs({ -1, 1 }) do
										for _, sz in ipairs({ -1, 1 }) do
											local pos = cam:WorldToViewportPoint((cf * CFrame.new(sx * half.X, sy * half.Y, sz * half.Z)).Position)
											if pos.Z <= 0 then
												okAll = false
												break
											end
											if pos.X < minX then
												minX = pos.X
											end
											if pos.X > maxX then
												maxX = pos.X
											end
											if pos.Y < minY then
												minY = pos.Y
											end
											if pos.Y > maxY then
												maxY = pos.Y
											end
										end
										if not okAll then
											break
										end
									end
									if not okAll then
										break
									end
								end
								local w, h = maxX - minX, maxY - minY
								if okAll and w > 1 and h > 1 then
									ci += 1
									local c = v.chams[ci]
									if not c then
										c = newChamFrame()
										v.chams[ci] = c
									end
									local f = c.f
									f.Position = UDim2.fromOffset(minX, minY)
									f.Size = UDim2.fromOffset(w, h)
									f.BackgroundColor3 = chamColor
									if chamFilled then
										f.BackgroundTransparency = chamTransparency
										c.s.Transparency = 1
									else
										f.BackgroundTransparency = 1
										c.s.Color = chamColor
										c.s.Thickness = chamThickness
										c.s.Transparency = chamTransparency
									end
									f.Visible = true
								end
							end
							for i = ci + 1, #v.chams do
								v.chams[i].f.Visible = false
							end
						else
							for _, c in ipairs(v.chams) do
								c.f.Visible = false
							end
						end
					end
				end
			end
		end
	end
	updateSnapline(cam, vp, mouse, targetShown and targetPlayer or nil, targetPart)
end

local wmFps = 60
local wmLastClock = os.clock()
local function updateWatermark(targetPlayer)
	if not State["visuals.watermark"] then
		watermark.Visible = false
		return
	end
	local now = os.clock()
	local dt = now - wmLastClock
	wmLastClock = now
	if dt > 0.0005 and dt < 1 then
		wmFps = wmFps * 0.9 + (1 / dt) * 0.1
	end
	watermarkAccent.BackgroundColor3 = State["visuals.rainbow"] and rainbowColor() or Theme.Accent
	local targetName = "none"
	if targetPlayer then
		targetName = targetPlayer.DisplayName or targetPlayer.Name
	end
	watermarkLabel.Text = "AIRHUB  //  " .. AIRHUB_VERSION .. "  //  " .. tostring(math.floor(wmFps + 0.5)) .. " FPS  //  target: " .. targetName
	watermark.Visible = true
end

--// Render loop

local renderLogged = {}
local function safeRenderStep(name, fn)
	local ok, err = pcall(fn)
	if not ok and not renderLogged[name] then
		renderLogged[name] = true
		warn("[AirHubMenu] " .. tostring(name) .. " error: " .. tostring(err))
	end
end

local function render()
	local cam = workspace.CurrentCamera
	if not cam then
		return
	end
	local vp = cam.ViewportSize
	local mouse = UserInputService:GetMouseLocation()
	safeRenderStep("updateAim", function()
		updateAim(cam, mouse, vp)
	end)
	safeRenderStep("updateFovCircle", function()
		updateFovCircle(mouse)
	end)
	safeRenderStep("updateRivals", function()
		updateRivals(cam, vp)
	end)
	safeRenderStep("updateCrosshair", function()
		updateCrosshair(vp, mouse)
	end)
	safeRenderStep("updatePlayers", function()
		updatePlayers(cam, vp, mouse)
	end)
	safeRenderStep("updateWatermark", function()
		updateWatermark((getVisualTarget()))
	end)
end

-- Bound near the very end of the render step (after the default camera module
-- and after most game camera scripts) so the aimbot reliably overrides
-- Camera.CFrame.
RunService:BindToRenderStep("AirHubUI_Render", Enum.RenderPriority.Last.Value - 1, function()
	render()
end)

--// Aimbot hotkey (hold mode: used when "Toggle" is OFF; Toggle ON = auto aim)

connect(UserInputService.InputBegan, function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if State["aimbot.toggle"] then
		return
	end
	if hotkeyMatches(input) then
		aimRunning = true
	end
end)

connect(UserInputService.InputEnded, function(input)
	if State["aimbot.toggle"] then
		return
	end
	if hotkeyMatches(input) then
		aimRunning = false
		cancelLock()
	end
end)

--// Functions tab actions

Actions.reset = function()
	closePopup()
	aimRunning = false
	cancelLock()
	resetWallbang()
	for id, def in pairs(Defaults) do
		local setter = Setters[id]
		if setter then
			setter(def)
		else
			State[id] = def
		end
	end
	onMouseCursorToggle(State["crosshair.mouseCursor"])
	if visible then
		forceCursorVisible()
	end
	if scheduleSave then
		scheduleSave()
	end
end

Actions.restart = function()
	aimRunning = false
	cancelLock()
	resetWallbang()
	resetVisuals()
end

Actions.exit = function()
	if api and api.Destroy then
		api.Destroy()
	end
end

Actions.copy = function()
	local url = "https://github.com/sahabartosh07-cpu/AirHubMenu"
	if type(setclipboard) == "function" then
		pcall(setclipboard, url)
	end
end

--// Slider dragging

connect(UserInputService.InputChanged, function(input)
	if activeSlider and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
		activeSlider.update(input.Position.X)
	end
end)

connect(UserInputService.InputEnded, function(input)
	if activeSlider and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
		activeSlider = nil
	end
end)

--// Window dragging

local dragging = false
local dragStart = Vector2.zero
local dragStartCenter = Vector2.zero

topbar.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		closePopup()
		local absPos, absSize = root.AbsolutePosition, root.AbsoluteSize
		local center = Vector2.new(absPos.X + absSize.X * 0.5, absPos.Y + absSize.Y * 0.5)
		root.Position = UDim2.fromOffset(center.X, center.Y)
		dragStart = Vector2.new(input.Position.X, input.Position.Y)
		dragStartCenter = center
		dragging = true
	end
end)

connect(UserInputService.InputChanged, function(input)
	if not dragging then
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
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
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		dragging = false
	end
end)

--// Responsive scale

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

--// Show / hide

function setVisible(v)
	visible = v and true or false
	root.Visible = visible
	blur.Enabled = visible
	if visible then
		saveMouseState()
		forceCursorVisible()
	else
		closePopup()
		activeSlider = nil
		restoreMouseState()
	end
end

-- Keep the cursor visible/unlocked while the menu is open even if the game
-- locks or hides it every frame (e.g. first-person camera / shift-lock).
RunService:BindToRenderStep("AirHubUI_Cursor", Enum.RenderPriority.Last.Value, function()
	if visible then
		forceCursorVisible()
	end
end)

-- Sync the "Mouse Cursor" toggle with the current cursor state (unless a saved
-- config was loaded), then remember the game's mouse state and show the cursor
-- (menu starts open).
do
	if not configLoaded or State["crosshair.mouseCursor"] == nil then
		local initialCursor = UserInputService.MouseIconEnabled
		State["crosshair.mouseCursor"] = initialCursor
		if Setters["crosshair.mouseCursor"] then
			Setters["crosshair.mouseCursor"](initialCursor)
		end
	end
end
saveMouseState()
savedMouseIcon = State["crosshair.mouseCursor"] == true
forceCursorVisible()

connect(UserInputService.InputBegan, function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.RightShift then
		setVisible(not visible)
	end
end)

--// Unload / API

local function destroy()
	pcall(saveConfig) -- flush the latest settings to disk before unloading
	closePopup()
	cancelLock()
	aimRunning = false
	pcall(shutdownRivals)
	pcall(function()
		RunService:UnbindFromRenderStep("AirHubUI_Cursor")
	end)
	pcall(function()
		RunService:UnbindFromRenderStep("AirHubUI_Render")
	end)
	restoreMouseState()
	for i = #connections, 1, -1 do
		local conn = connections[i]
		connections[i] = nil
		pcall(function()
			conn:Disconnect()
		end)
	end
	if visualGui then
		visualGui:Destroy()
	end
	table.clear(playerVisuals)
	if gui then
		gui:Destroy()
	end
	if blur then
		blur:Destroy()
	end
	if env.AirHubUI == api then
		env.AirHubUI = nil
	end
end

api = {
	State = State,
	Menu = MENU,
	Version = AIRHUB_VERSION,
	SetVisible = setVisible,
	Toggle = function()
		setVisible(not visible)
	end,
	Destroy = destroy,
}

env.AirHubUI = api
