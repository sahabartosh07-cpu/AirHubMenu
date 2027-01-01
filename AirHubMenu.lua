--!nonstrict
--[[
	AirHub UI - Roblox recreation of the AirHub menu (github.com/Exunys/AirHub)
	Visual style inspired by ImGui-LianFlow (dark, rounded, lavender accent).

	NOTE: ImGui-LianFlow is a C++ desktop library and cannot run inside Roblox,
	so this is a native Roblox ScreenGui recreation.

	All gameplay functions are intentionally removed for now. Controls only
	update the local State table (getgenv().AirHubUI.State), so real logic can
	be hooked up later via onChange() in this file.

	Toggle menu: Right Shift
	Unload:      getgenv().AirHubUI.Destroy()
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local Lighting = game:GetService("Lighting")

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

--// State (survives until Destroy; ready to be used by real functions later)

local State = {}

local function onChange(id, value)
	-- Intentionally empty: hook real functionality up here when needed.
end

local activeSlider = nil
local visible = true
local setVisible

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
		-- Functions are intentionally not implemented yet.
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

--// Menu definition (same tabs, sections and controls as AirHub)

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
local function Button(id, label)
	return { type = "button", id = id, label = label }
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
					Toggle("aimbot.toggle", "Toggle", false),
					Dropdown("aimbot.lockPart", "Lock Part", LOCK_PARTS, "Head"),
					Textbox("aimbot.hotkey", "Hotkey", "MouseButton2"),
					Slider("aimbot.sensitivity", "Sensitivity", 0, 1, 0, 2),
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
					Button("functions.reset", "Reset Settings"),
					Button("functions.restart", "Restart"),
					Button("functions.exit", "Exit"),
					Button("functions.copy", "Copy Script Page"),
					Note("All functions are disabled for now. The menu only stores values in State."),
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
	if not visible then
		closePopup()
		activeSlider = nil
	end
end

connect(UserInputService.InputBegan, function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.RightShift then
		setVisible(not visible)
	end
end)

--// Unload / API

local api

local function destroy()
	closePopup()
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
	SetVisible = setVisible,
	Toggle = function()
		setVisible(not visible)
	end,
	Destroy = destroy,
}

env.AirHubUI = api
