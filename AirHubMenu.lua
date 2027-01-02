--!nonstrict
--[[
	Sanny hook — experience-aware menu
	Owner: sahabartosh07-cpu
	Co-owner: jonnypups

	Blox Fruits has its own four tabs. The Rivals preview is exclusive
	to Rivals. Common controls and Functions are available everywhere.

	Toggle menu: PageUp
	Unload:      getgenv().SannyHook.Destroy()
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

local VERSION = "2027.01.08-hook"

-- GameId is shared across an experience's places (including all three seas).
local isBloxFruits = game.GameId == 994732206
local gameLabel = isBloxFruits and "Blox Fruits" or (game.GameId == 6035872082 and "Rivals" or "Universal")
local tabGame = {
	farm = "Blox Fruits", vision = "Blox Fruits", teleport = "Blox Fruits",
	custom = "Blox Fruits", rivals = "Rivals",
}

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

print("[SannyHook] build " .. VERSION .. " loaded (" .. gameLabel .. ")")

--// Menu palette. All dimensions below are in 1x design pixels.
local function rgb(hex)
	return Color3.fromHex(hex)
end
local Theme = {
	Black = rgb("05080F"), Window = rgb("0A0C12"), Panel = rgb("111219"),
	Border = rgb("1A1B21"), Line = rgb("1A1B23"), Selected = rgb("282931"),
	Field = rgb("191925"), Edge = rgb("21212A"), Hover = rgb("1B1C25"),
	Accent = rgb("4F7DFF"), AccentBright = rgb("83A5FF"), Knob = rgb("7D8791"),
	Text = rgb("D6D6DB"), TextSoft = rgb("A3A3A8"), TextMuted = rgb("65666C"),
	White = rgb("FFFFFF"), Danger = rgb("FF5270"),
}
local WIN_W, WIN_H, SIDE_W, TOP_H = 800, 613, 170, 56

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
local api
local scheduleSave
local closePopup
local beginPopup
local selectTab
local setVisible
local syncCursor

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
		if rest == "0" or rest == "1" then return rest == "1" end
		return nil
	elseif tag == "n:" then
		local n = tonumber(rest)
		if n and n == n and math.abs(n) < math.huge then return n end
		return nil
	elseif tag == "s:" then
		return unescapeString(rest)
	elseif tag == "c:" then
		local r, g, b = string.match(rest, "^(%d+),(%d+),(%d+)$")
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

-- Only a valid read or a confirmed first run may enable disk writes.
local config = { writable = false, dirty = false, pending = false, title = "Unnamed", inactive = {} }

local function configStatus(status, message)
	config.status = status
	if config.label then
		config.label.Text = status or config.title
		config.label.TextColor3 = message and Theme.Danger or Theme.Text
	end
	if message then warn("[SannyHook] " .. message) end
end

local function saveConfig()
	if not config.writable or not config.dirty then return end
	local lines = {}
	-- Round-trip other games' settings without activating them in this session.
	for id, encoded in pairs(config.inactive) do
		lines[#lines + 1] = id .. "=" .. encoded
	end
	for id, value in pairs(State) do
		local encoded = serializeValue(value)
		if encoded then
			lines[#lines + 1] = tostring(id) .. "=" .. encoded
		end
	end
	table.sort(lines)
	local data = table.concat(lines, "\n")
	local ok, result = pcall(writefile, CONFIG_FILE, data)
	if not ok or result == false then
		configStatus("Not saved", "Could not write settings. Changes are in memory only.")
		return
	end
	local readable, saved = pcall(readfile, CONFIG_FILE)
	if not readable or type(saved) ~= "string" or saved:gsub("\r\n", "\n") ~= data then
		configStatus("Unverified", "Could not verify saved settings. Further writes paused.")
		config.writable = false
		return
	end
	config.dirty = false
	configStatus(nil)
end

scheduleSave = function()
	if destroyed or not config.writable then return end
	config.dirty = true
	if config.pending then return end
	config.pending = true
	task.delay(0.4, function()
		config.pending = false
		if not destroyed then saveConfig() end
	end)
end

local function loadConfig()
	if not hasFileApi then
		configStatus("Session")
		return
	end
	local ok, data = pcall(readfile, CONFIG_FILE)
	if not ok or data == nil then
		if type(isfile) == "function" then
			local checked, exists = pcall(isfile, CONFIG_FILE)
			if checked and exists == false then
				config.writable = true
				return
			end
		end
		configStatus("Read only", "Settings could not be read. The existing file is protected.")
		return
	end
	-- Validate the whole file before applying any controls.
	local values = {}
	if type(data) == "string" then
		for line in string.gmatch(data, "[^\r\n]+") do
			local id, encoded = string.match(line, "^([^=]+)=(.+)$")
			local value = nil
			if encoded then value = deserializeValue(encoded) end
			if not id or value == nil or (Setters[id] and typeof(value) ~= typeof(Defaults[id])) then
				configStatus("Read only", "Invalid settings. The existing file is protected.")
				return
			end
			if Setters[id] then
				values[id] = value
			else
				local owner = tabGame[id:match("^([^.]+)%.")]
				if owner and owner ~= gameLabel then config.inactive[id] = encoded end
			end
		end
	end
	if next(values) == nil and next(config.inactive) == nil then
		configStatus("Read only", "No usable settings. The existing file is protected.")
		return
	end
	for id, value in pairs(values) do Setters[id](value) end
	config.writable = true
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
root.BackgroundColor3 = Theme.Black
root.Active = true
corner(root, 16)
stroke(root, rgb("13151A"), 1)

local scaleObj = create("UIScale", { Scale = 1, Parent = root })

--// Farm notification overlay (independent from the menu window)

local noFruitsBanner, sirenSound, blissSound, tungSound
if isBloxFruits then
	noFruitsBanner = create("Frame", {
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

	sirenSound = create("Sound", {
		Name = "NoFruitsSiren",
		Volume = 2,
		Looped = false,
		PlayOnRemove = false,
		Parent = gui,
	})

	blissSound = create("Sound", {
		Name = "UltimaBliss",
		Volume = 2,
		Looped = false,
		PlayOnRemove = false,
		Parent = gui,
	})

	tungSound = create("Sound", {
		Name = "TungSahurSound",
		Volume = 2,
		Looped = false,
		PlayOnRemove = false,
		Parent = gui,
	})
end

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

--// Menu definition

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
	Note("Flight speed is automatic."),
} })

local STAT_OPTIONS = { "Melee", "Defense", "Sword", "Gun", "Blox Fruit" }

local ALL_TABS = {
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
					Note("ULTIMA: flies above mobs, stacks them into one point, fast-attacks over a huge area, auto-quests and loops to the next mobs and quests. Plays the bliss sound for 3 seconds when enabled."),
				} },
				{ title = "Kill Aura", controls = {
					Toggle("farm.auraAutoAttack", "Auto Attack", true),
					Toggle("farm.auraPull", "Pull Enemies", true),
					Toggle("farm.auraPlayers", "Hit Players", false),
					Slider("farm.auraRadius", "Radius", 50, 5000, 600, 0),
					Slider("farm.auraDelay", "Attack Delay (ms)", 30, 1000, 100, 0),
					Note("Auto Attack OFF: aura only pulls enemies, you hit manually."),
				} },
				{ title = "Auto Saber & Stat", controls = {
					Toggle("farm.autoSaber", "Auto Saber", false),
					Toggle("farm.autoStat", "Auto Stat", false),
					Dropdown("farm.statSelect", "Stat", STAT_OPTIONS, "Melee"),
					Note("Auto Saber: completes the Saber puzzle and defeats Saber Expert automatically (Sea 1, Lv 200+)."),
					Note("Auto Stat: spends stat points on the selected stat."),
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
					Dropdown("farm.manualQuest", "Manual Quest", QUEST_LABELS, QUEST_LABELS[1]),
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
					Note("Game-specific tabs appear only in their own experience. Aimbot and Visuals are previews. Crosshair includes the menu cursor option."),
					Note("Build: " .. VERSION),
				} },
			},
		},
	},
}

-- Filter before building pages so search, navigation, restart and the public
-- menu all use the same list. Put the current game's section before Common.
local MENU = {}
for _, tab in ipairs(ALL_TABS) do
	if tabGame[tab.id] == gameLabel then table.insert(MENU, tab) end
end
for _, tab in ipairs(ALL_TABS) do
	if not tabGame[tab.id] then table.insert(MENU, tab) end
end

--// Two-column menu
local restoreButton, animateVisibility, paintFruitHeader
do
	local C, off, dim = Theme, UDim2.fromOffset, UDim2.new
	local regular, medium, bold = Enum.Font.BuilderSans, Enum.Font.BuilderSansMedium, Enum.Font.BuilderSansBold
	local left, center, right = Enum.TextXAlignment.Left, Enum.TextXAlignment.Center, Enum.TextXAlignment.Right
	local touch, mouse, motion = Enum.UserInputType.Touch, Enum.UserInputType.MouseButton1, Enum.UserInputType.MouseMovement
	local activeTab, pages, tabs, byId = nil, {}, {}, {}
	local narrow, height, width, scale = false, WIN_H, WIN_W, 1
	local draggingInput, scrollingLock
	local filter, jump, toggleDrawer, showSearch
	local mode = "Global"
	local headerH, lastTab = 55, nil
	local reduced = false
	pcall(function()
		local service = game:GetService("GuiService")
		local function sync() reduced = service.ReducedMotionEnabled end
		sync()
		connect(service:GetPropertyChangedSignal("ReducedMotionEnabled"),sync)
	end)

	-- Tween only when the UI changes. A fresh request supersedes a pending transition.
	local playing = setmetatable({}, {__mode="kv"})
	local function cancelMotion(obj)
		local prev = playing[obj]
		if prev then
			playing[obj] = nil
			prev:Cancel()
		end
	end
	local function ease(obj, duration, goal, done)
		cancelMotion(obj)
		if reduced or duration <= 0 then
			for k,v in pairs(goal) do obj[k]=v end
			if done then done() end
			return
		end
		local t = TweenService:Create(obj,TweenInfo.new(duration,Enum.EasingStyle.Quart,Enum.EasingDirection.Out),goal)
		playing[obj]=t
		t.Completed:Once(function(state)
			if playing[obj]~=t then return end
			playing[obj]=nil
			if done and not destroyed and state==Enum.PlaybackState.Completed then done() end
		end)
		t:Play()
	end
	local function box(p, name, x, y, w, h, color, radius, z, kind)
		local ob = create(kind or "Frame", {
			Name = name, Position = off(x,y), Size = off(w,h), BorderSizePixel = 0,
			BackgroundColor3 = color or C.Panel, BackgroundTransparency = color and 0 or 1,
			ZIndex = z or 1, Parent = p,
		})
		if radius then corner(ob, radius) end
		return ob
	end
	local function text(p, s, x, y, w, h, size, color, font, align)
		return makeLabel(p, s, off(x,y), off(w,h), {
			Font = font or regular, TextSize = size or 13, TextColor3 = color or C.Text,
			TextXAlignment = align or left, TextTruncate = Enum.TextTruncate.AtEnd,
			AutoLocalize = false,
		})
	end
	local function hit(p,name,x,y,w,h,fn,z)
		local b = box(p,name,x,y,w,h,nil,nil,z or 5,"TextButton")
		b.Text, b.AutoButtonColor = "", false
		if fn then b.Activated:Connect(fn) end
		return b
	end
	local function hover(b, normal, over)
		b.MouseEnter:Connect(function() ease(b,.12,{BackgroundColor3=over}) end)
		b.MouseLeave:Connect(function() ease(b,.15,{BackgroundColor3=normal}) end)
	end
	local function edge(o,col)
		return stroke(o,col or C.Edge,1)
	end
	local function field(p, name, x,y,w,h)
		local f = box(p,name,x+1,y+1,w-2,h-2,C.Field,5)
		edge(f)
		return f
	end
	local function input(p, name, x,y,w,h, size)
		local b = box(p,name,x,y,w,h,nil,nil,4,"TextBox")
		b.ClearTextOnFocus, b.MultiLine, b.AutoLocalize = false, false, false
		b.Text, b.Font, b.TextSize, b.TextColor3 = "", regular, size or 13, C.Text
		b.TextXAlignment, b.PlaceholderColor3 = left, C.TextMuted
		b.ClipsDescendants = true
		return b
	end
	local function scroll(p,name,x,y,w,h)
		local s = box(p,name,x,y,w,h,nil,nil,2,"ScrollingFrame")
		s.CanvasSize, s.ScrollingDirection = off(0,0), Enum.ScrollingDirection.Y
		s.ElasticBehavior, s.ClipsDescendants = Enum.ElasticBehavior.Never, true
		s.ScrollBarThickness, s.ScrollBarImageColor3 = 2, C.Selected
		s.Active = true
		return s
	end
	local function line(p,x1,y1,x2,y2,t,col)
		local dx,dy = x2-x1, y2-y1
		local o = box(p,"Ink",0,0,math.max(1,math.round(math.sqrt(dx*dx+dy*dy))),t,col,1,2)
		o.AnchorPoint = Vector2.new(.5,.5)
		o.Position, o.Rotation = off((x1+x2)/2,(y1+y2)/2), math.deg(math.atan2(dy,dx))
		return o
	end
	local function chevron(p,x,y,down,col)
		if down then
			line(p,x-4,y-2,x,y+2,1,col); line(p,x,y+2,x+4,y-2,1,col)
		else
			line(p,x-2,y-4,x+2,y,1,col); line(p,x+2,y,x-2,y+4,1,col)
		end
	end
	-- Icons use native UI shapes: no remote images or font glyph dependency.
	local function icon(p, key, x,y, color, bg)
		local a = box(p,"Glyph",x,y,16,16,nil,nil,2)
		local function ink(x0,y0,x1,y1,t) line(a,x0,y0,x1,y1,t or 2,color) end
		local function dot(x0,y0,w,h,r,fill) return box(a,"Ink",x0,y0,w,h,fill or color,r or 0,2) end
		local function ring(x0,y0,w,t)
			local f=box(a,"Circle",x0,y0,w,w,nil,20,2)
			stroke(f,color,t or 1)
		end
		if key == "farm" or key == "crosshair" then
			ring(3,3,10,1); dot(7,7,2,2,1)
			dot(7,1,2,4); dot(7,11,2,4); dot(1,7,4,2); dot(11,7,4,2)
		elseif key == "vision" then
			ink(1,8,5,4); ink(5,4,11,4); ink(11,4,15,8)
			ink(1,8,5,12); ink(5,12,11,12); ink(11,12,15,8); dot(6,6,4,4,2)
		elseif key == "teleport" then
			ink(2,7,14,2); ink(14,2,9,14); ink(2,7,8,8); ink(8,8,9,14); ink(8,8,14,2,1)
		elseif key == "custom" then
			dot(4,4,8,10,1); ink(1,6,5,3,3); ink(11,3,15,6,3); dot(6,2,4,3,2,bg)
		elseif key == "aimbot" then
			dot(3,1,10,14,5); dot(7,1,1,6,0,bg); dot(3,7,10,1,0,bg)
		elseif key == "visuals" then
			dot(1,2,14,12,2); dot(3,4,3,3,2,bg)
			line(a,4,12,8,8,3,bg); line(a,8,8,12,12,3,bg); dot(4,11,8,2,0,bg)
		elseif key == "rivals" then
			for i=0,2 do ink(2,4+4*i,8,7+4*i); ink(8,7+4*i,14,4+4*i) end
		elseif key == "functions" then
			dot(2,2,12,12,2); dot(4,5,8,1,0,bg); dot(4,10,8,1,0,bg)
			dot(5,4,3,3,2,bg); dot(9,9,3,3,2,bg)
		elseif key == "save" then
			dot(2,2,12,12,2); dot(5,3,6,4,1,bg); dot(6,9,4,4,2,bg)
		elseif key == "search" then ring(2,2,9,1.5); ink(10,10,14,14)
		elseif key == "close" then ink(3,3,13,13,1); ink(13,3,3,13,1)
		elseif key == "bars" then for i=0,2 do ink(1,4+i*4,15,4+i*4) end
		end
		return a
	end
	local function logo(p,x,y,round)
		local badge = box(p,"Monogram",x,y,35,35,rgb("121926"),round and 18 or 7,2)
		text(badge,"SH",1,1,35,35,18,rgb("284282"),bold,center)
		text(badge,"SH",0,0,35,35,18,C.White,bold,center)
	end
	local function press(inp)
		return inp.UserInputType == mouse or inp.UserInputType == touch
	end
	local function matches(began,inp,ending)
		if not began then return false end
		if began.UserInputType == touch then return inp == began end
		return inp.UserInputType == (ending and mouse or motion)
	end
	local function stopDrag()
		if activeSlider and activeSlider.thumb then
			ease(activeSlider.thumb,.14,{Size=off(12,12)})
		end
		if scrollingLock then scrollingLock.ScrollingEnabled = true end
		scrollingLock, activeSlider, draggingInput, dragging = nil, nil, nil, false
	end
	local function bindRange(parent, target, bar, update, thumb)
		target.InputBegan:Connect(function(inp)
			if not press(inp) or activeSlider or dragging then return end
			if parent then scrollingLock = parent; parent.ScrollingEnabled = false end
			local function drag(x)
				local size = bar.AbsoluteSize.X
				if size > 0 then update(math.clamp((x-bar.AbsolutePosition.X)/size,0,1)) end
			end
			activeSlider = {input=inp, update=drag, thumb=thumb}
			if thumb then ease(thumb,.1,{Size=off(15,15)}) end
			drag(inp.Position.X)
		end)
	end
	local function popup(anchor,name,w,h,keyStyle)
		stopDrag()
		beginPopup(name)
		local vp, origin = overlay.AbsoluteSize, overlay.AbsolutePosition
		local a, b = anchor.AbsolutePosition, anchor.AbsoluteSize
		local s = math.min(scale,(vp.X-12)/w,(vp.Y-12)/h)
		s = math.max(.1,s)
		local x,y = a.X-origin.X+b.X-w*s, a.Y-origin.Y+b.Y+5
		if y+h*s > vp.Y-6 then y=a.Y-origin.Y-h*s-5 end
		x = math.clamp(x,6,math.max(6,vp.X-w*s-6))
		y = math.clamp(y,6,math.max(6,vp.Y-h*s-6))
		popupFrame=box(overlay,"Popup",x,y,w,h,keyStyle and rgb("12121A") or C.Panel,keyStyle and 13 or 10,6)
		popupFrame.Active = true
		edge(popupFrame,keyStyle and rgb("1A1A22") or rgb("30313D"))
		local popScale=create("UIScale",{Scale=s*.965, Parent=popupFrame})
		ease(popScale,.14,{Scale=s})
		return popupFrame
	end
	local function choices(anchor, key, opts, current, onPick, w)
		w=w or 184
		local n = math.min(#opts,8)
		local pan=popup(anchor,key,w,10+n*32)
		local list=scroll(pan,"Choices",4,5,w-8,n*32)
		list.CanvasSize=off(0,#opts*32)
		for index,option in ipairs(opts) do
			local b = hit(list,"Choice",1,(index-1)*32,w-12,31,function()
				closePopup()
				onPick(option,index)
			end)
			local selected=option==current
			local normal=selected and C.Selected or C.Panel
			b.BackgroundColor3,b.BackgroundTransparency=normal,0
			corner(b,5); hover(b,normal,C.Hover)
			text(b,tostring(option),10,0,w-32,31,13,selected and C.White or C.Text)
			if selected then list.CanvasPosition=Vector2.new(0,math.clamp(index-4,0,#opts-n)*32) end
		end
	end
	local function detail(anchor,title,body)
		local pan=popup(anchor,"Detail",282,148)
		text(pan,title,14,5,253,26,13,C.White,medium)
		local msg=text(pan,body,14,32,254,108,13,C.TextSoft)
		msg.TextWrapped,msg.TextYAlignment=true,Enum.TextYAlignment.Top
	end
	local function colorMenu(anchor,spec,apply)
		local pan=popup(anchor,spec.id,249,163)
		text(pan,spec.label,12,6,122,28,13,C.White,medium)
		local code=field(pan,"Hex",143,8,94,24)
		local edit=input(code,"HexInput",6,0,82,22,12)
		edit.TextXAlignment=center
		local channels={}
		local function sync(col)
			edit.Text="#"..col:ToHex():upper()
			for i,v in ipairs({col.R,col.G,col.B}) do
				channels[i].Size=dim(v,0,1,0)
				channels[i].Parent.Value.Text=tostring(math.round(v*255))
			end
		end
		for i,tag in ipairs({"R","G","B"}) do
			local y=40+(i-1)*39
			text(pan,tag,13,y,21,32,13,C.Text,medium)
			local rail=box(pan,"Channel",36,y+14,157,4,C.Selected,2)
			local c=({rgb("F07385"),rgb("71CD94"),C.Accent})[i]
			channels[i]=box(rail,"Fill",0,0,20,4,c,2)
			local v=text(rail,"",163,-14,36,32,12,C.TextSoft,regular,right)
			v.Name="Value"
			local knob=box(channels[i],"Thumb",0,0,12,12,C.White,6,3)
			knob.AnchorPoint,knob.Position=Vector2.new(.5,.5),UDim2.fromScale(1,.5)
			bindRange(nil,hit(pan,"Drag",30,y,169,32),rail,function(q)
				local col=State[spec.id]
				local a={col.R,col.G,col.B}; a[i]=q
				local n=Color3.new(a[1],a[2],a[3])
				apply(n); sync(n)
			end)
		end
		edit.FocusLost:Connect(function()
			local hex=edit.Text:match("^%s*#?(%x%x%x%x%x%x)%s*$")
			if hex then apply(Color3.fromHex(hex)) end
			if pan.Parent then sync(State[spec.id]) end
		end)
		sync(State[spec.id])
	end

	-- The views refer to the original specs, without changing option IDs or defaults.
	local function sections(tab)
		if tab.id ~= "farm" then return tab.columns end
		local src,used = {},{}
		for _,col in ipairs(tab.columns) do
			for _,sec in ipairs(col) do
				for _,s in ipairs(sec.controls) do
					if s.id then src[s.id]=s end
				end
			end
		end
		local function group(title,keys,link)
			local t={title=title,controls={}}
			for _,key in ipairs(keys) do
				local id="farm."..key
				if src[id] then
					table.insert(t.controls,src[id])
					used[id]=true
				end
			end
			if link then table.insert(t.controls,{type="link",label=link}) end
			return t
		end
		local l={
			group("Farm Controls",{"ultima","autoTp","autoQuest","autoChest","autoFruit","killAura"}),
			group("Ultima Settings",{"ultimaHeight","ultimaRadius","ultimaAttackDelay","blissId","blissVolume","noclip"}),
			group("Auto Saber & Stat",{"autoSaber","autoStat","statSelect"}),
			group("Live Status",{"status","questInfo","fruitInfo"}),
		}
		table.insert(l[4].controls,{type="timer",label="Fruit timer"})
		local r={
			group("Quest & Timings",{"questMode","manualQuest","tpDelay","fruitDelay","chestDelay"},"Notifications"),
			group("Kill Aura",{"auraAutoAttack","auraPull","auraPlayers","auraRadius","auraDelay"},"Live Status"),
			group("Notifications",{"sirenId","sirenVolume"}),
		}
		local extra={title="Info",controls={}}
		for _,col in ipairs(tab.columns) do
			for _,sec in ipairs(col) do
				for _,s in ipairs(sec.controls) do
					if not s.id or not used[s.id] then table.insert(extra.controls,s) end
				end
			end
		end
		if #extra.controls>0 then table.insert(r,extra) end
		return {l,r}
	end
	local titles={
		["farm.ultima"]="Auto Farm Ultima", ["farm.autoTp"]="Auto TP (Quest Mobs)",
		["farm.ultimaRadius"]="Pull / Attack Radius", ["farm.tpDelay"]="Attack Interval (ms)",
		["farm.statSelect"]="Stat to Level",
	}
	local function viewName(s)
		return titles[s.id] or s.label
	end
	-- Two-row Key / Mode editor. Settings are per control, not global input actions.
	local function addKeyOptions(row, id, x, resetValue)
		local keyId, modeId = id..".uiKey", id..".uiMode"
		local base, hoverBg, chip = rgb("12121A"), rgb("1D1D25"), rgb("26262E")
		local muted, bright, accent = rgb("ADADB3"), rgb("D6D6DB"), rgb("4F7DFF")
		Defaults[keyId], Defaults[modeId] = "", "Toggle"
		Setters[keyId] = function(v)
			State[keyId] = type(v)=="string" and #v<=24 and v:match("^%w+$") and v or ""
		end
		Setters[modeId] = function(v) State[modeId] = v=="Hold" and "Hold" or "Toggle" end
		State[keyId],State[modeId] = "", "Toggle"
		local function save(which, value)
			Setters[which](value)
			scheduleSave()
			if mode=="Changed" then filter() end
		end

		local button=hit(row,"Options",x-12,3,24,33)
		for i=-1,1 do box(button,"Dot",11+i*4,15,3,3,C.Text,2) end
		local function keyboard(parent, px, py, compact)
			local h=compact and 7 or 9
			local face=box(parent,"Keyboard",px,py,13,h,bright,2,2)
			for j=0,(compact and 0 or 1) do
				for i=0,3 do box(face,"Key",1+i*3,1+j*2,2,1,chip,0) end
			end
			box(face,"Space",3,h-3,7,1,chip,0)
			if compact then
				for i=0,3 do box(parent,"Caret",px+3+i,py+h+1+i,7-2*i,1,bright,0,2) end
			end
		end
		local function show()
			local pan=popup(button,id..".more",210,70,true)
			local top=box(pan,"KeyRow",6,7,198,28,base,7)
			local bottom=box(pan,"ModeRow",6,36,198,28,hoverBg,7)
			-- Key-press glyph: three rays and a segmented baseline.
			line(top,15,11,17,14,2,muted)
			line(top,20,10,20,14,2,muted)
			line(top,25,11,23,14,2,muted)
			box(top,"Dash",13,16,3,2,muted,1)
			box(top,"Space",17,16,7,2,muted,1)
			box(top,"Dash",25,16,3,2,muted,1)
			text(top,"Key",40,0,47,28,12,muted,medium)
			local cap=box(top,"KeyCap",168,3,20,22,hoverBg,5)
			local value=text(cap,"-",0,0,20,22,12,muted,medium,center)
			local function caption(s,active)
				local w=math.clamp(9+#s*7,20,116)
				cap.Position,cap.Size=off(188-w,3),off(w,22)
				value.Size,value.Text=off(w,22),s
				value.TextColor3=active and accent or muted
			end
			local function refreshKey()
				caption(State[keyId]=="" and "-" or State[keyId],false)
			end
			refreshKey()

			keyboard(bottom,13,10,false)
			text(bottom,"Mode",40,0,48,28,12,bright,medium)
			local pill=box(bottom,"ModeChip",92,3,67,22,chip,6)
			local track=box(pill,"Switch",6,7,13,8,accent,4)
			local knob=box(track,"Knob",6,1,6,6,chip,3)
			local label=text(pill,"Toggle",23,0,43,22,12,accent,medium,center)
			keyboard(bottom,168,8,true)
			local function refreshMode()
				local hold=State[modeId]=="Hold"
				label.Text=State[modeId]
				knob.Position=off(hold and 1 or 6,1)
			end
			refreshMode()

			-- Listen for one keyboard choice only while the Key row is armed.
			local listener
			local function disarm()
				if listener then listener:Disconnect(); listener=nil end
			end
			popupCleanup=disarm
			local function chooseKey(input)
				if popupFrame~=pan then return end
				if listener then disarm(); refreshKey(); return end
				if input and input.UserInputType==touch then
					local keys={"-"}
					for n=65,90 do table.insert(keys,string.char(n)) end
					for i=1,12 do table.insert(keys,"F"..i) end
					choices(button,id..".keys",keys,State[keyId]=="" and "-" or State[keyId],function(k)
						save(keyId,k=="-" and "" or k)
						show()
					end,130)
					return
				end
				caption("...",true)
				listener=UserInputService.InputBegan:Connect(function(inp,processed)
					if not listener or popupFrame~=pan or destroyed or not visible then return end
					if processed or inp.UserInputType~=Enum.UserInputType.Keyboard or UserInputService:GetFocusedTextBox() then return end
					local k=inp.KeyCode
					if not k or k==Enum.KeyCode.Unknown or k==Enum.KeyCode.Escape or k==Enum.KeyCode.PageUp then return end
					disarm()
					save(keyId,(k==Enum.KeyCode.Backspace or k==Enum.KeyCode.Delete) and "" or k.Name)
					refreshKey()
				end)
			end
			hit(top,"ChooseKey",0,0,198,28,chooseKey)
			hit(bottom,"CycleMode",0,0,161,28,function()
				disarm();refreshKey()
				save(modeId,State[modeId]=="Toggle" and "Hold" or "Toggle")
				refreshMode()
			end)
			hit(bottom,"ChooseMode",161,0,37,28,function()
				choices(button,id..".modes",{"Toggle","Hold"},State[modeId],function(name)
					save(modeId,name)
					show()
				end,132)
			end)
		end
		button.Activated:Connect(show)
		button.MouseButton2Click:Connect(function()
			choices(button,id..".reset",{"Reset to default"},nil,function()
				Setters[keyId](Defaults[keyId])
				Setters[modeId](Defaults[modeId])
				resetValue()
			end,155)
		end)
	end

	local function paintRow(page,card,s,w)
		local kind,id,name=s.type,s.id,viewName(s)
		local h=(kind=="status" or kind=="timer") and 76 or 39
		local row=box(card,"Row_"..(id or kind),0,0,w,h)
		local divider=box(row,"Divider",15,h,w-30,1,C.Line)
		local data={obj=row,divider=divider,spec=s,height=h}
		local rebind
		local function apply(value)
			Setters[id](value)
			scheduleSave()
			if mode~="Global" and not activeSlider then filter() end
		end
		if kind=="status" or kind=="timer" then
			text(row,name,15,6,w-30,17,12,C.TextSoft,medium)
			local val=text(row,s.default or "—",15,25,w-30,h-30,12,C.Text)
			val.TextWrapped=true
			val.TextYAlignment=Enum.TextYAlignment.Top
			if kind=="timer" then fruitBarLabel=val else StatusLabels[id]=val end
			hit(row,"Details",5,0,w-10,h,function() detail(row,name,val.Text) end)
			return data
		elseif kind=="button" or kind=="link" or kind=="note" then
			local caption=name
			local label=text(row,caption,15,0,w-52,h,13,kind=="note" and C.TextSoft or C.Text)
			chevron(row,w-25,20,false,C.Text)
			local b=hit(row,"Open",4,0,w-8,h,function()
				if kind=="note" then detail(row,"Info",name)
				elseif kind=="link" then jump(page.id,name)
				else
					local fn=Actions[s.action]
					if fn then fn() end
				end
			end)
			b.MouseEnter:Connect(function()
				ease(label,.12,{Position=off(18,0),TextColor3=C.White})
			end)
			b.MouseLeave:Connect(function()
				ease(label,.16,{Position=off(15,0),TextColor3=kind=="note" and C.TextSoft or C.Text})
			end)
			return data
		end
		local label=text(row,name,15,0,w-80,h,13,C.Text)
		if kind=="toggle" then
			local pill=box(row,"Switch",w-47,10,32,20,C.Black,10)
			local knob=box(pill,"Knob",2,2,16,16,C.Knob,8)
			local seen=false
			local function slide(ob,props)
				ease(ob,seen and page.obj.Visible and visible and .16 or 0,props)
			end
			rebind=function(v)
				local on=v==true
				State[id]=on
				if id=="crosshair.mouseCursor" then
					forceCursor=on
					if syncCursor then syncCursor() end
				end
				slide(pill,{BackgroundColor3=on and C.Accent or C.Black})
				slide(knob,{Position=off(on and 14 or 2,2),BackgroundColor3=on and C.White or C.Knob})
				seen=true
			end
			local function flip() apply(not State[id]) end
			addKeyOptions(row,id,w-65,function() apply(Defaults[id]) end)
			label.Size=off(w-96,h)
			hit(row,"LabelHit",3,1,w-81,h-2,flip)
			hit(row,"SwitchHit",w-52,1,50,h-2,flip)
		elseif kind=="slider" then
			local factor=10^s.decimals
			local pad=(s.decimals>0 or s.max>=1000) and 41 or 34
			local x=math.floor(w*.5+.5)
			local len=w-15-pad-12-x
			label.Size=off(x-19,h)
			local track=box(row,"Track",x,18,len,4,C.Hover,2)
			local fill=box(track,"Fill",0,0,1,4,C.Accent,2)
			local thumb=box(track,"Thumb",0,0,12,12,C.White,8,3)
			thumb.AnchorPoint=Vector2.new(.5,.5)
			local chip=field(row,"Value",w-pad-15,9,pad,22)
			local edit=input(chip,"Number",0,0,pad-2,20,11)
			edit.TextXAlignment=center
			rebind=function(v)
				local n=math.clamp(math.floor((tonumber(v) or s.default)*factor+.5)/factor,s.min,s.max)
				local q=(n-s.min)/math.max(s.max-s.min,.00001)
				State[id]=n
				fill.Size=dim(q,0,1,0)
				fill.Visible=q>0
				thumb.Position=UDim2.fromScale(q,.5)
				edit.Text=string.format("%."..s.decimals.."f",n)
			end
			edit.FocusLost:Connect(function()
				local number=tonumber((edit.Text:gsub(",",".")))
				apply(number or State[id])
			end)
			bindRange(page.obj,hit(row,"SliderHit",x-7,1,len+14,h-2),track,function(q)
				apply(s.min+q*(s.max-s.min))
			end,thumb)
		elseif kind=="dropdown" then
			local n=math.min(135,math.floor(w*.45))
			label.Size=off(w-36-n,h)
			local f=field(row,"Dropdown",w-15-n,8,n,24)
			local cur=text(f,"",6,0,n-26,22,13,C.Text)
			chevron(f,n-13,11,true,C.Text)
			rebind=function(v)
				local opt=table.find(s.options,v) and v or s.default or s.options[1]
				State[id]=opt
				cur.Text=opt=="Auto (Best for Level)" and "Auto (level)" or tostring(opt)
			end
			hit(row,"Options",4,1,w-8,h-2,function()
				choices(f,id,s.options,State[id],apply,#s.options>10 and 226 or 188)
			end)
		elseif kind=="colorpicker" then
			local col=box(row,"Swatch",w-46,11,30,17,C.White,5)
			edge(col,C.Selected)
			local hex=text(row,"",w-122,0,65,h,11,C.TextSoft,regular,right)
			label.Size=off(w-136,h)
			rebind=function(v)
				if typeof(v)~="Color3" then v=s.default end
				State[id]=v; col.BackgroundColor3=v; hex.Text="#"..v:ToHex():upper()
			end
			hit(row,"Options",4,1,w-8,h-2,function() colorMenu(col,s,apply) end)
		elseif kind=="textbox" then
			local f=field(row,"Value",w-150,8,135,24)
			label.Size=off(w-172,h)
			local edit=input(f,"Text",6,0,121,22,12)
			rebind=function(v)
				State[id]=tostring(v or "")
				edit.Text=State[id]
			end
			edit.FocusLost:Connect(function() apply(edit.Text) end)
		end
		if rebind then
			Setters[id], Defaults[id]=rebind,s.default
			rebind(s.default)
		end
		return data
	end

	-- 800 x 613. Offsets include the one-pixel borders.
	local body=box(root,"Body",SIDE_W+1,1,WIN_W-SIDE_W-2,WIN_H-2,C.Window,15,2)
	edge(body,rgb("1A1B1E"))
	local head=box(body,"Header",0,0,628,55,nil,nil,4)
	local rule=box(head,"Rule",10,54,608,1,rgb("171820"))
	local fruitHud
	if isBloxFruits then
		-- Mirror the existing status clock. No second counter or extra map scans.
		fruitHud=box(head,"FruitTimer",270,11,282,32,nil,nil,3)
		local dial=box(fruitHud,"Clock",7,9,14,14,nil,7)
		stroke(dial,C.Accent,1.5)
		line(dial,7,3,7,7,1,C.AccentBright)
		line(dial,7,7,10,9,1,C.AccentBright)
		text(fruitHud,"Фрукт через",31,0,84,32,13,C.Text)
		local timeLeft=text(fruitHud,"≈ --:--",115,0,63,32,14,C.AccentBright,medium,center)
		timeLeft.Name="Countdown"
		box(fruitHud,"Separator",186,9,1,14,C.Edge)
		local onMap=text(fruitHud,"На карте: —",200,0,82,32,12,C.TextSoft)
		onMap.Name="OnMap"
		paintFruitHeader=function(count,clock)
			local displayTime="≈ "..clock
			if timeLeft.Text~=displayTime then timeLeft.Text=displayTime end
			local summary="На карте: "..tostring(count)
			if onMap.Text~=summary then
				onMap.Text=summary
				ease(onMap,.2,{TextColor3=count>0 and C.White or C.TextSoft})
			end
		end
	end
	local grip=hit(head,"Drag",248,0,325,54)
	local menuBtn=hit(head,"Menu",5,5,39,44,function() toggleDrawer() end)
	icon(menuBtn,"bars",12,14,C.Text)
	local profile=hit(head,"Profile",11,13,132,28,nil,3)
	profile.BackgroundTransparency,profile.BackgroundColor3=0,C.Window
	edge(profile,rgb("16171B")); corner(profile,5)
	icon(profile,"save",9,6,C.Text,C.Window)
	box(profile,"Sep",34,0,1,28,rgb("16171B"))
	config.label=text(profile,config.title,42,0,70,28,12,C.Text)
	chevron(profile,116,14,true,C.Text)
	local scope=hit(head,"Scope",160,13,83,28,nil,3)
	scope.BackgroundTransparency,scope.BackgroundColor3=0,C.Window
	edge(scope,rgb("16171B")); corner(scope,5)
	local scopeLabel=text(scope,mode,10,0,55,28,13,C.Text)
	chevron(scope,66,14,true,C.Text)
	hover(scope,C.Window,C.Hover)
	hover(profile,C.Window,C.Hover)
	local searchButton=hit(head,"SearchButton",580,7,40,40,function() showSearch(true) end)
	icon(searchButton,"search",12,12,C.Text)
	local searchBar=box(head,"Search",8,8,610,38,C.Panel,7,8)
	local query=input(searchBar,"Query",12,0,550,38,14)
	query.PlaceholderText="Search settings"
	local cancel=hit(searchBar,"Cancel",568,1,36,36,function() showSearch(false) end)
	icon(cancel,"close",10,10,C.Text)
	searchBar.Visible=false
	local noResults=text(body,"No matches",10,90,608,44,13,C.TextSoft,regular,center)
	noResults.Visible=false
	local curtain=hit(root,"CloseNavigation",0,0,1,1,function() toggleDrawer(false) end,7)
	curtain.BackgroundColor3,curtain.BackgroundTransparency,curtain.Visible=C.Black,.36,false
	local rail=box(root,"Sidebar",1,1,168,611,C.Black,15,9)
	logo(rail,14,9,false)
	text(rail,"Sanny Hook",59,9,106,21,14,C.White,medium)
	text(rail,gameLabel,59,29,100,14,9,C.TextMuted)
	box(rail,"Rule",9,54,150,1,rgb("14171E"))
	local nav=scroll(rail,"Navigation",5,55,161,500)
	nav.ScrollBarThickness=0
	local focus=box(nav,"SelectedTab",4,29,150,32,C.Selected,7,1)
	local foot=hit(rail,"Minimize",9,556,150,55,function() setVisible(false) end)
	box(foot,"Rule",0,0,150,1,rgb("14171E"))
	logo(foot,5,11,true)
	text(foot,"Sanny Hook",49,9,88,20,14,C.White,medium)
	headerStatusLabel=text(foot,"SYSTEM ONLINE",49,28,88,17,10,C.TextMuted)
	chevron(foot,142,28,false,C.White)
	restoreButton=hit(gui,"Restore",12,76,45,45,function() setVisible(true) end,100)
	restoreButton.Visible=false
	logo(restoreButton,5,5,false)

	local navY=6
	local groups={farm="BLOX FRUITS",rivals="RIVALS",aimbot="COMMON",functions="EXTENSIONS"}
	local function buildTab(tab)
		if groups[tab.id] then
			if navY>6 then navY=navY+9 end
			text(nav,groups[tab.id],14,navY,139,22,10,C.TextMuted)
			navY=navY+23
		end
		local b=hit(nav,"Tab_"..tab.id,4,navY,150,32,function()
			showSearch(false); mode="Global"; scopeLabel.Text=mode; selectTab(tab.id)
		end)
		b.BackgroundColor3=C.Panel; corner(b,7)
		local normal=icon(b,tab.id,9,8,C.TextSoft,C.Black)
		local lit=icon(b,tab.id,9,8,C.Accent,C.Selected)
		local title=text(b,tab.title,35,0,112,32,13,C.TextSoft,medium)
		tabs[tab.id]={btn=b,off=normal,on=lit,title=title}
		b.MouseEnter:Connect(function()
			if activeTab~=tab.id then ease(b,.12,{BackgroundTransparency=.2}) end
		end)
		b.MouseLeave:Connect(function() ease(b,.14,{BackgroundTransparency=1}) end)
		navY=navY+37
		local obj=scroll(body,"Page_"..tab.id,0,55,628,556)
		obj.Visible=false; obj.ScrollBarImageTransparency=.28
		local page={id=tab.id, obj=obj, cards={}}
		table.insert(pages,page)
		byId[tab.id]=page
		for col,column in ipairs(sections(tab)) do
			local w=col==1 and 301 or 296
			for order,sec in ipairs(column) do
				local titleLabel=text(obj,string.upper(sec.title),0,0,w-16,22,10,C.TextMuted)
				local frame=box(obj,"Card_"..sec.title,0,0,w-2,1,C.Panel,15)
				edge(frame,C.Border)
				local card={title=sec.title,heading=titleLabel,frame=frame,rows={},col=col,w=w,order=order}
				table.insert(page.cards,card)
				for _,s in ipairs(sec.controls) do
					local data=paintRow(page,frame,s,w)
					data.index=string.lower(table.concat({tab.title,sec.title,s.label,s.id or ""}," "))
					table.insert(card.rows,data)
				end
			end
		end
		table.sort(page.cards,function(a,b)
			if a.order==b.order then return a.col<b.col end
			return a.order<b.order
		end)
	end
	for _,tab in ipairs(MENU) do buildTab(tab) end
	nav.CanvasSize=off(0,navY+4)

	-- Reflow the existing controls, preserving all state and status-label references.
	local function arrange(page,needle)
		local y={29,29}
		local count=0
		for _,card in ipairs(page.cards) do
			local col=narrow and 1 or card.col
			local x=narrow and math.floor((width-2-card.w)*.5) or (col==1 and 10 or 321)
			local total,last=0,nil
			for _,r in ipairs(card.rows) do
				local id=r.spec.id
				local match=needle=="" or string.find(r.index,needle,1,true)~=nil
				if mode=="Enabled" then match=match and State[id]==true
				elseif mode=="Changed" then
					local changed=Setters[id]~=nil and State[id]~=Defaults[id]
					if r.spec.type=="toggle" then
						changed=changed or State[id..".uiKey"]~="" or State[id..".uiMode"]~="Toggle"
					end
					match=match and changed
				end
				r.obj.Visible=match
				if match then
					r.obj.Position=off(-1,total-1)
					if last then last.divider.Visible=true end
					last=r; total=total+r.height; count=count+1
				end
			end
			local enabled=total>0
			card.frame.Visible,card.heading.Visible=enabled,enabled
			if enabled then
				last.divider.Visible=false
				card.top=y[col]-29
				card.heading.Position=off(x+14,y[col]-23)
				card.frame.Position=off(x+1,y[col]+1)
				card.frame.Size=off(card.w-2,total-1)
				y[col]=y[col]+total+37
			end
		end
		page.obj.CanvasSize=off(0,math.max(y[1],y[2])-14)
		page.count=count
	end
	local drawerOpen=false
	toggleDrawer=function(value,instant)
		if value==nil then value=not drawerOpen end
		if not narrow or instant then
			cancelMotion(rail); cancelMotion(curtain)
			drawerOpen=false
			rail.Position,rail.Visible,curtain.Visible=off(1,1),not narrow,false
			return
		end
		if value==drawerOpen then return end
		drawerOpen=value
		if value then
			if not rail.Visible then
				rail.Position=off(-28,1)
				curtain.BackgroundTransparency=1
			end
			rail.Visible,curtain.Visible=true,true
			ease(rail,.19,{Position=off(1,1)})
			ease(curtain,.17,{BackgroundTransparency=.36})
		else
			ease(curtain,.11,{BackgroundTransparency=1})
			ease(rail,.12,{Position=off(-28,1)},function()
				if not drawerOpen then rail.Visible,curtain.Visible=false,false end
			end)
		end
	end
	local function display(id)
		local changed=lastTab~=id
		local transition=changed and lastTab~=nil and visible
		if changed then
			ease(focus,transition and .19 or 0,{Position=tabs[id].btn.Position})
			local page=byId[id].obj
			if transition then
				cancelMotion(page)
				page.Position=off(0,headerH+8)
				ease(page,.18,{Position=off(0,headerH)})
			end
		end
		lastTab=id
		activeTab=id
		for _,p in ipairs(pages) do
			local on=p.id==id
			p.obj.Visible=on
			local t=tabs[p.id]
			if on and changed then ease(t.btn,0,{BackgroundTransparency=1}) end
			t.off.Visible,t.on.Visible=not on,on
			local tint=on and C.White or (p.count==0 and C.TextMuted or C.TextSoft)
			if changed or t.title.TextColor3~=tint then
				ease(t.title,transition and .15 or 0,{TextColor3=tint})
			end
		end
		noResults.Visible=(byId[id].count==0)
	end
	filter=function()
		local needle=string.lower(query.Text:match("^%s*(.-)%s*$"))
		local first
		for _,p in ipairs(pages) do
			arrange(p,needle)
			if p.count>0 and not first then first=p.id end
		end
		local id=activeTab or pages[1].id
		if byId[id].count==0 and first then id=first end
		display(id)
	end
	selectTab=function(id)
		if not byId[id] then return end
		stopDrag()
		closePopup()
		toggleDrawer(false)
		activeTab=id
		filter()
		byId[id].obj.CanvasPosition=Vector2.zero
	end
	jump=function(id,group)
		showSearch(false); mode="Global"; scopeLabel.Text=mode
		selectTab(id)
		local p=byId[id]
		for _,card in ipairs(p.cards) do
			if card.title==group then
				p.obj.CanvasPosition=Vector2.new(0,math.min(card.top,math.max(0,p.obj.CanvasSize.Y.Offset-p.obj.Size.Y.Offset)))
				break
			end
		end
	end
	showSearch=function(on)
		searchBar.Visible=on
		searchButton.Visible=not on
		if on then
			cancelMotion(searchBar)
			searchBar.Position=off(15,8)
			ease(searchBar,.15,{Position=off(8,8)})
			query:CaptureFocus()
		else
			query:ReleaseFocus()
			query.Text=""
		end
	end
	query:GetPropertyChangedSignal("Text"):Connect(function()
		filter()
		for _,p in ipairs(pages) do p.obj.CanvasPosition=Vector2.zero end
	end)
	-- Enter cycles through pages containing matches, including on narrow screens.
	query.FocusLost:Connect(function(enter)
		if not enter or query.Text=="" or not searchBar.Visible then return end
		local start=table.find(pages,byId[activeTab]) or 1
		for n=1,#pages do
			local p=pages[(start+n-1)%#pages+1]
			if p.count>0 then display(p.id); break end
		end
	end)
	scope.Activated:Connect(function()
		choices(scope,"Scope",{"Global","Enabled","Changed"},mode,function(choice)
			mode=choice; scopeLabel.Text=choice
			filter()
			for _,p in ipairs(pages) do p.obj.CanvasPosition=Vector2.zero end
		end,133)
	end)
	local snapshot
	profile.Activated:Connect(function()
		local opts={"Save snapshot","Reset this tab","Hide menu"}
		if snapshot then table.insert(opts,2,"Load snapshot") end
		choices(profile,"Profile",opts,nil,function(choice)
			if choice=="Hide menu" then setVisible(false); return end
			if choice=="Save snapshot" then
				snapshot=table.clone(State)
				config.title="Snapshot"
				if not config.status then config.label.Text=config.title end
				if config.writable then
					config.dirty=true
					saveConfig()
				end
			elseif choice=="Load snapshot" then
				for id,value in pairs(snapshot) do if Setters[id] then Setters[id](value) end end
				scheduleSave()
			else
				for _,card in ipairs(byId[activeTab].cards) do
					for _,r in ipairs(card.rows) do
						local id=r.spec.id
						if Setters[id] then Setters[id](Defaults[id]) end
						if r.spec.type=="toggle" then
							Setters[id..".uiKey"]("")
							Setters[id..".uiMode"]("Toggle")
						end
					end
				end
				scheduleSave()
			end
			filter()
		end,179)
	end)
	-- Keep the final window anchor and the scale chosen by fit(), even on fast toggles.
	animateVisibility=function(open)
		cancelMotion(scaleObj)
		root.Interactable=open
		if open then
			restoreButton.Visible=false
			if not root.Visible then scaleObj.Scale=scale*.954 end
			root.Visible=true
			ease(scaleObj,.21,{Scale=scale})
		else
			stopDrag()
			toggleDrawer(false,true)
			showSearch(false)
			ease(scaleObj,.11,{Scale=scale*.96},function()
				if not visible then
					root.Visible=false
					restoreButton.Visible=true
					scaleObj.Scale=scale
				end
			end)
		end
	end
	local function fit()
		local vp=gui.AbsoluteSize
		if vp.X<1 or vp.Y<1 then return end
		stopDrag(); closePopup()
		narrow=vp.X<665
		width=narrow and 326 or WIN_W
		scale=math.min(1,math.max(.15,(vp.X-16)/width))
		height=math.clamp(math.floor((vp.Y-16)/scale),227,WIN_H)
		scale=math.max(.1,math.min(scale,(vp.Y-12)/height))
		cancelMotion(scaleObj)
		scaleObj.Scale=scale
		root.Visible,restoreButton.Visible=visible,not visible
		root.Size=off(width,height)
		root.Position=UDim2.fromScale(.5,.5)
		local panelW=width-(narrow and 0 or SIDE_W)-2
		body.Position=off(narrow and 1 or SIDE_W+1,1)
		body.Size=off(panelW,height-2)
		headerH=(narrow and fruitHud) and 82 or 55
		head.Size=off(panelW,headerH)
		if fruitHud then
			fruitHud.Position=narrow and off(math.floor((panelW-282)/2),45) or off(270,11)
		end
		rule.Position=off(10,headerH-1)
		rule.Size=off(panelW-20,1)
		rail.Size=off(168,height-2)
		nav.Size=off(161,height-111)
		foot.Position=off(9,height-57)
		curtain.Size=off(width,height)
		menuBtn.Visible=narrow
		toggleDrawer(false,true)
		profile.Position=off(narrow and 46 or 11,13)
		scope.Position=off(narrow and 186 or 160,13)
		searchButton.Position=off(panelW-48,7)
		local searchW=narrow and panelW-16 or 243
		searchBar.Size=off(searchW,38)
		query.Size=off(searchW-54,38)
		cancel.Position=off(searchW-39,1)
		grip.Visible=not narrow
		noResults.Size=off(panelW-20,44)
		for _,p in ipairs(pages) do
			cancelMotion(p.obj)
			p.obj.Position=off(0,headerH)
			p.obj.Size=off(panelW,height-2-headerH)
		end
		filter()
	end
	grip.InputBegan:Connect(function(inp)
		if not press(inp) or activeSlider or dragging then return end
		draggingInput, dragging=inp,true
		dragStart=Vector2.new(inp.Position.X,inp.Position.Y)
		dragStartCenter=root.AbsolutePosition-overlay.AbsolutePosition+root.AbsoluteSize*.5
	end)
	connect(UserInputService.InputChanged,function(inp)
		if activeSlider and matches(activeSlider.input,inp,false) then
			activeSlider.update(inp.Position.X)
		elseif dragging and matches(draggingInput,inp,false) then
			local vp,half=overlay.AbsoluteSize,root.AbsoluteSize*.5
			local v=dragStartCenter+Vector2.new(inp.Position.X,inp.Position.Y)-dragStart
			root.Position=off(math.clamp(v.X,half.X,math.max(half.X,vp.X-half.X)),
				math.clamp(v.Y,half.Y,math.max(half.Y,vp.Y-half.Y)))
		end
	end)
	connect(UserInputService.InputEnded,function(inp)
		if matches(activeSlider and activeSlider.input,inp,true) or matches(draggingInput,inp,true) then
			stopDrag()
			if mode~="Global" then filter() end
		end
	end)
	connect(UserInputService.WindowFocusReleased,function()
		stopDrag()
		if popupCleanup then closePopup() end
	end)
	connect(UserInputService.InputBegan,function(inp)
		if inp.KeyCode~=Enum.KeyCode.Escape or not visible then return end
		if popupFrame then closePopup()
		elseif searchBar.Visible then showSearch(false)
		elseif narrow and rail.Visible then toggleDrawer(false) end
	end)
	-- Restart the view, not the user's settings.
	Actions.restart = function()
		stopDrag()
		closePopup()
		mode="Global"
		scopeLabel.Text=mode
		showSearch(false)
		for _,p in ipairs(pages) do p.obj.CanvasPosition=Vector2.zero end
		nav.CanvasPosition=Vector2.zero
		selectTab(MENU[1].id)
		fit()
	end
	connect(gui:GetPropertyChangedSignal("AbsoluteSize"),fit)
	fit()
	root.Visible=false
end

--// Load saved UI settings (after all controls are built)

if not pcall(loadConfig) then
	config.writable = false
	configStatus("Read only", "Error loading settings. The existing file is protected.")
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

syncCursor = function()
	if visible and forceCursor and not destroyed then
		saveMouseState()
		forceCursorVisible()
	else
		restoreMouseState()
	end
end

setVisible = function(v)
	visible = v and true or false
	animateVisibility(visible)
	if not visible then
		closePopup()
		activeSlider = nil
	end
	syncCursor()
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
	if visible and forceCursor and not destroyed then
		forceCursorVisible()
	end
end)

--// Initial state

setVisible(true)

--// Blox Fruits Farm logic (flight, fast attack, auto quest, ultima)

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
	hoverHeld = false,
	hoverPos = nil,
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
	-- Auto Stat
	statNext = 0,
	statPending = false,
	statPendingPoints = 0,
	statVariant = 1,
	statLastStat = nil,
	statUseOne = false,
	-- Auto Saber
	autoSaberWasOn = false,
	saberProgress = nil,
	saberProgressAt = 0,
	saberStage = nil,
	saberSub = nil,
	saberActAt = 0,
	saberStuck = 0,
	saberPullAt = 0,
	saberAttackAt = 0,
	saberBossPos = nil,
	saberPlateIndex = 1,
	saberPlateAt = 0,
	saberFallbackGoal = nil,
	saberLastSaberCheck = 0,
}

local combatFramework = nil
local combatController = nil
local netAttack = nil
local netHit = nil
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

-- Hover hold: anchor the root part in place so gravity cannot pull the character
-- down once it has arrived at the hover point (ULTIMA / waiting for mobs).
local function releaseHover()
	if not farmState.hoverHeld then
		return
	end
	farmState.hoverHeld = false
	farmState.hoverPos = nil
	local char = LocalPlayer.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if hrp then
		pcall(function()
			hrp.Anchored = false
			hrp.AssemblyLinearVelocity = Vector3.zero
		end)
	end
end

local function holdHover(pos)
	local _, hrp = getCharacter()
	if not hrp then
		releaseHover()
		return false
	end
	local ok = pcall(function()
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.AssemblyAngularVelocity = Vector3.zero
		hrp.CFrame = CFrame.new(pos)
		hrp.Anchored = true
	end)
	if ok then
		farmState.hoverHeld = true
		farmState.hoverPos = pos
	else
		releaseHover()
	end
	return ok
end

local function cancelFly()
	releaseHover()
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

local function travelTo(pos, speed, arriveDist, hold)
	local _, hrp = getCharacter()
	if not hrp then
		cancelFly()
		return false
	end
	local d = (hrp.Position - pos).Magnitude
	if d <= (arriveDist or 5) then
		if hold and farmState.hoverHeld and farmState.hoverPos and (farmState.hoverPos - pos).Magnitude <= 0.5 then
			return true
		end
		cancelFly()
		if hold then
			holdHover(pos)
		end
		return true
	end
	releaseHover()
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
		or State["farm.autoSaber"] == true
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
			pcall(function()
				local model = t.model
				local part = t.part
				-- Stack every pulled mob on the exact same point (inside each other)
				-- and turn off collisions on every body part so overlapping bodies
				-- can never launch the player upward.
				if model and model.Parent then
					for _, d in ipairs(model:GetDescendants()) do
						if d:IsA("BasePart") then
							d.CanCollide = false
						end
					end
				end
				part.CFrame = CFrame.new(anchor)
				part.AssemblyLinearVelocity = Vector3.zero
				part.AssemblyAngularVelocity = Vector3.zero
				part.CanCollide = false
				if part.Size.X < 30 then
					part.Size = Vector3.new(30, 30, 30)
					part.Transparency = 1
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
	-- Equip the best melee/sword so RegisterHit uses its damage. Nothing is
	-- swung: hits are delivered only through the remotes below (silent attack,
	-- no swing animation, no virtual mouse click on the screen).
	getAuraWeapon(char)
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
	local primaryHead = nil
	local allParts = {}
	for _, t in ipairs(targets) do
		local model = t.model
		if model and model.Parent then
			local hitPart = getHitPart(model) or t.head or t.part
			if not primaryHead and hitPart then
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
		end
	end
	if primaryHead and #allParts > 0 then
		-- Primary: encrypted RegisterHit (Common.764 / Id attribute)
		encryptedRegisterHit(primaryHead, allParts)
		-- Fallback: plain RegisterHit with session id
		if netAttack and netHit then
			local hitId = farmState.hitId
			if not hitId then
				local ok, generated = pcall(function()
					return tostring(LocalPlayer.UserId):sub(2, 4) .. tostring(coroutine.running()):sub(11, 15)
				end)
				if ok then
					hitId = generated
				end
			end
			pcall(function()
				netAttack:FireServer()
				netHit:FireServer(primaryHead, allParts, {}, hitId)
			end)
		end
	end
end

--// Auto Stat + Auto Saber
-- Wrapped in a do-block because Luau limits a function to 200 active locals
-- and the main menu chunk already declares almost that many.

local AutoFarm = {}

do

local function getStatPoints()
	local ok, points = pcall(function()
		local data = LocalPlayer:FindFirstChild("Data")
		local pts = data and data:FindFirstChild("Points")
		return pts and tonumber(pts.Value) or 0
	end)
	return (ok and points) or 0
end

local function updateAutoStat(now)
	if State["farm.autoStat"] ~= true then
		farmState.statPending = false
		farmState.statNext = 0
		return
	end
	if now < farmState.statNext then
		return
	end
	farmState.statNext = now + 0.3
	local points = getStatPoints()
	if farmState.statPending then
		if points > 0 and points == farmState.statPendingPoints then
			-- Previous add did not spend points: switch stat alias / 1 point fallback.
			if farmState.statPendingPoints > 1 then
				farmState.statUseOne = true
			end
			farmState.statVariant = farmState.statVariant + 1
		else
			farmState.statUseOne = false
		end
		farmState.statPending = false
	end
	if points <= 0 then
		return
	end
	local commF = getCommF()
	if not commF then
		return
	end
	local stat = tostring(State["farm.statSelect"] or "Melee")
	if farmState.statLastStat ~= stat then
		farmState.statLastStat = stat
		farmState.statVariant = 1
		farmState.statUseOne = false
	end
	local variants = { stat }
	if stat == "Blox Fruit" then
		variants = { "Blox Fruit", "Demon Fruit" }
	elseif stat == "Demon Fruit" then
		variants = { "Demon Fruit", "Blox Fruit" }
	end
	local idx = ((farmState.statVariant - 1) % #variants) + 1
	local sendStat = variants[idx]
	local amount = farmState.statUseOne and 1 or math.min(points, 100)
	farmState.statPending = true
	farmState.statPendingPoints = points
	pcall(function()
		commF:InvokeServer("AddPoint", sendStat, amount)
	end)
	farmState.statNext = now + 0.3
end

--// Auto Saber

local SABER_POS = {
	torch = Vector3.new(-1610.00757, 11.5049858, 164.001587),
	burn = Vector3.new(1114.61475, 5.04679728, 4350.22803),
	cup = Vector3.new(1110, 4, 4362),
	ice = Vector3.new(1397.0614, 37.3480072, -1321.03955),
	sick = Vector3.new(1457.87976, 88.2521744, -1390.39575),
	rich = Vector3.new(-909.106689, 13.7520342, 4077.34888),
	mob = Vector3.new(-2852.90234, 9, 5367.72412),
	relic = Vector3.new(-1404.91504, 29.9773273, 3.80598116),
	shanks = Vector3.new(-1461, 32, -51),
}

local function findTool(name)
	local char = LocalPlayer.Character
	local tool = char and char:FindFirstChild(name)
	if tool then
		return tool
	end
	local backpack = LocalPlayer:FindFirstChild("Backpack")
	return backpack and backpack:FindFirstChild(name) or nil
end

local function hasTool(name)
	return findTool(name) ~= nil
end

local function equipToolByName(name)
	local char, _, hum = getCharacter()
	local tool = findTool(name)
	if not char or not tool then
		return nil
	end
	if tool.Parent ~= char then
		pcall(function()
			if hum then
				hum:EquipTool(tool)
			end
		end)
		if tool.Parent ~= char then
			pcall(function()
				tool.Parent = char
			end)
		end
	end
	return tool
end

local function invokeSaber(action, ...)
	local commF = getCommF()
	if not commF then
		return false
	end
	local args = table.pack(...)
	local ok, res = pcall(function()
		return commF:InvokeServer("ProQuestProgress", action, table.unpack(args, 1, args.n))
	end)
	return ok, res
end

local function getSaberProgress()
	local commF = getCommF()
	if not commF then
		return nil
	end
	local ok, data = pcall(function()
		return commF:InvokeServer("ProQuestProgress")
	end)
	if ok and type(data) == "table" then
		return data
	end
	return nil
end

local function getMissingPlate(prog)
	local plates = prog and prog.Plates
	if type(plates) ~= "table" then
		return nil
	end
	local list = {}
	for key, done in pairs(plates) do
		if done ~= true then
			list[#list + 1] = key
		end
	end
	table.sort(list, function(a, b)
		return tostring(a) < tostring(b)
	end)
	return list[1]
end

local function getSaberPlateButtons()
	local list = {}
	local map = workspace:FindFirstChild("Map")
	local jungle = map and map:FindFirstChild("Jungle")
	local folder = jungle and jungle:FindFirstChild("QuestPlates")
	if not folder then
		return list
	end
	for _, child in ipairs(folder:GetChildren()) do
		local btn = child:FindFirstChild("Button")
		if btn and btn:IsA("BasePart") then
			list[#list + 1] = btn
		end
	end
	return list
end

local function findEnemyByPrefix(prefix)
	local enemies = workspace:FindFirstChild("Enemies")
	if not enemies then
		return nil
	end
	local function norm(s)
		return string.lower(tostring(s)):gsub("[%s_%-]", "")
	end
	local want = norm(prefix)
	for _, model in ipairs(enemies:GetChildren()) do
		if model:IsA("Model") then
			local name = norm(model.Name)
			if string.sub(name, 1, #want) == want then
				local hum = model:FindFirstChildOfClass("Humanoid")
				local part = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
				if hum and hum.Health > 0 and part and part:IsA("BasePart") then
					return model
				end
			end
		end
	end
	return nil
end

local function makeSaberTarget(model)
	local hum = model and model:FindFirstChildOfClass("Humanoid")
	local part = model and (model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart)
	if not model or not hum or hum.Health <= 0 or not part or not part:IsA("BasePart") then
		return nil
	end
	return {
		model = model,
		hum = hum,
		part = part,
		head = model:FindFirstChild("Head") or part,
		isPlayer = false,
	}
end

local function fightSaberBoss(now, char, hrp, prefix)
	local model = findEnemyByPrefix(prefix)
	if not model then
		return false
	end
	local target = makeSaberTarget(model)
	if not target then
		return false
	end
	ensureCombat()
	farmState.saberBossPos = target.part.Position
	if now >= farmState.saberPullAt then
		farmState.saberPullAt = now + 0.1
		pullMobsToAnchor(hrp.Position, { target })
	end
	local delay = math.clamp(tonumber(State["farm.auraDelay"]) or 100, 30, 1000) / 1000
	if now >= farmState.saberAttackAt then
		farmState.saberAttackAt = now + math.min(delay, 0.12)
		performFastAttack(char, { target }, 200)
	end
	local pct = target.hum.MaxHealth > 0 and math.floor(target.hum.Health / target.hum.MaxHealth * 100) or 0
	farmState.statusTarget = string.format("%s HP %d%%", model.Name, pct)
	return true
end

local function tryPickupSaberDrop()
	if hasTool("Saber") then
		return true
	end
	local function touchObj(obj)
		if not obj then
			return
		end
		if obj:IsA("BasePart") then
			touchPart(obj)
		elseif obj:IsA("Model") or obj:IsA("Tool") then
			local handle = obj:FindFirstChild("Handle") or obj.PrimaryPart or obj:FindFirstChildWhichIsA("BasePart", true)
			if handle then
				touchPart(handle)
			end
		end
	end
	local roots = { workspace }
	for _, folderName in ipairs({ "Tools", "Items", "Drops", "Folder" }) do
		local folder = workspace:FindFirstChild(folderName)
		if folder then
			roots[#roots + 1] = folder
		end
	end
	local char = LocalPlayer.Character
	for _, root in ipairs(roots) do
		for _, obj in ipairs(root:GetChildren()) do
			if obj ~= char and (obj:IsA("Tool") or obj:IsA("Model") or obj:IsA("BasePart")) then
				if string.find(string.lower(obj.Name), "saber", 1, true) then
					touchObj(obj)
				end
			end
		end
	end
	return hasTool("Saber")
end

local function stopAutoSaberToggle()
	if Setters["farm.autoSaber"] then
		Setters["farm.autoSaber"](false)
	else
		State["farm.autoSaber"] = false
	end
	if scheduleSave then
		pcall(scheduleSave)
	end
end

local function touchPair(a, b)
	if not a or not b then
		return
	end
	if type(firetouchinterest) == "function" then
		pcall(function()
			firetouchinterest(a, b, 0)
			firetouchinterest(a, b, 1)
		end)
	end
end

local function getSaberMapFolder(...)
	local node = workspace:FindFirstChild("Map")
	for _, name in ipairs({ ... }) do
		if not node then
			return nil
		end
		node = node:FindFirstChild(name)
	end
	return node
end

local function touchSaberObject(obj)
	if not obj then
		return
	end
	if obj:IsA("BasePart") then
		touchPart(obj)
	elseif obj:IsA("Model") or obj:IsA("Tool") or obj:IsA("Folder") then
		local part = obj:FindFirstChildWhichIsA("BasePart", true)
		if part then
			touchPart(part)
		end
	end
end

local function speedUpSaberProgress(now, interval)
	if farmState.saberProgressAt > now + interval then
		farmState.saberProgressAt = now + interval
	end
end

local function resetAutoSaberState()
	farmState.saberProgress = nil
	farmState.saberProgressAt = 0
	farmState.saberStage = nil
	farmState.saberSub = nil
	farmState.saberActAt = 0
	farmState.saberStuck = 0
	farmState.saberPullAt = 0
	farmState.saberAttackAt = 0
	farmState.saberBossPos = nil
	farmState.saberPlateIndex = 1
	farmState.saberPlateAt = 0
end

local function handleAutoSaber(now, char, hrp)
	local speed = farmState.autoFlySpeed or 120
	if getCurrentSea() ~= 1 then
		farmState.statusPhase = "Auto Saber: only works in Sea 1"
		farmState.statusTarget = "Wrong sea"
		return false
	end
	if getLevel() < 200 then
		farmState.statusPhase = "Auto Saber: requires Lv 200+"
		farmState.statusTarget = "Level up first"
		return false
	end
	if hasTool("Saber") then
		farmState.statusPhase = "Auto Saber: Saber obtained!"
		farmState.statusTarget = "Done"
		stopAutoSaberToggle()
		return true
	end
	if farmState.saberProgressAt == 0 or now >= farmState.saberProgressAt then
		farmState.saberProgressAt = now + 1.0
		local p = getSaberProgress()
		if p then
			farmState.saberProgress = p
		end
	end
	local prog = farmState.saberProgress
	if not prog then
		farmState.statusPhase = "Auto Saber: waiting for quest data"
		farmState.statusTarget = "No data"
		return false
	end

	local stage, stageKey
	local missingPlate = getMissingPlate(prog)
	if prog.UsedRelic then
		stage, stageKey = "expert", "expert"
	elseif prog.KilledMob then
		stage, stageKey = "relic", "relic"
	elseif prog.UsedCup then
		if not prog.TalkedSon then
			stage, stageKey = "richson", "richson"
		else
			stage, stageKey = "mob", "mob"
		end
	elseif prog.UsedTorch then
		stage, stageKey = "cup", "cup"
	elseif missingPlate ~= nil then
		stage, stageKey = "plate", "plate:" .. tostring(missingPlate)
	else
		stage, stageKey = "torch", "torch"
	end

	if farmState.saberStage ~= stageKey then
		farmState.saberStage = stageKey
		farmState.saberSub = nil
		farmState.saberStuck = 0
		farmState.saberActAt = 0
		farmState.saberPlateIndex = 1
		farmState.saberPlateAt = 0
	end

	-- 1) Jungle puzzle plates: try the remote first, then touch the plate buttons.
	if stage == "plate" then
		farmState.statusPhase = "Auto Saber: pressing puzzle plates"
		farmState.statusTarget = "Plate " .. tostring(missingPlate)
		if farmState.saberStuck < 4 then
			if now >= farmState.saberActAt then
				farmState.saberActAt = now + 0.7
				farmState.saberStuck = farmState.saberStuck + 1
				invokeSaber("Plate", missingPlate)
				farmState.saberProgressAt = 0
			end
		else
			local buttons = getSaberPlateButtons()
			if #buttons == 0 then
				if now >= farmState.saberActAt then
					farmState.saberActAt = now + 1.0
					invokeSaber("Plate", missingPlate)
					farmState.saberProgressAt = 0
				end
			else
				local idx = ((farmState.saberPlateIndex - 1) % #buttons) + 1
				local btn = buttons[idx]
				local goal = btn.Position + Vector3.new(0, 3, 0)
				local arrived = travelTo(goal, speed, 6, true)
				if arrived then
					if now >= farmState.saberPlateAt then
						touchPart(btn)
						farmState.saberPlateAt = now + 1.2
						farmState.saberPlateIndex = idx + 1
						farmState.saberProgressAt = 0
					end
				else
					farmState.statusPhase = "Auto Saber: touching plates"
					farmState.statusTarget = string.format("Plate %d/%d", idx, #buttons)
				end
			end
		end
		return true
	end

	-- 2) Torch: pick it up in the Jungle, burn the curtain in the Desert.
	if stage == "torch" then
		if hasTool("Torch") then
			farmState.statusPhase = "Auto Saber: burning the curtain"
			farmState.statusTarget = "Torch"
			local arrived = travelTo(SABER_POS.burn, speed, 8, true)
			if arrived and now >= farmState.saberActAt then
				farmState.saberActAt = now + 0.8
				farmState.saberStuck = farmState.saberStuck + 1
				local torch = equipToolByName("Torch")
				invokeSaber("DestroyTorch")
				local fire = getSaberMapFolder("Desert", "Burn", "Fire")
				if torch and fire and fire:IsA("BasePart") then
					local handle = torch:FindFirstChild("Handle")
					if handle and handle:IsA("BasePart") then
						touchPair(handle, fire)
					end
					touchPart(fire)
				end
				farmState.saberProgressAt = 0
			end
		else
			farmState.statusPhase = "Auto Saber: getting the Torch"
			farmState.statusTarget = "Torch"
			local arrived = travelTo(SABER_POS.torch, speed, 8, true)
			if arrived and now >= farmState.saberActAt then
				farmState.saberActAt = now + 0.8
				farmState.saberStuck = farmState.saberStuck + 1
				invokeSaber("GetTorch")
				touchSaberObject(getSaberMapFolder("Jungle", "Torch"))
				farmState.saberProgressAt = 0
			end
		end
		return true
	end

	-- 3) Cup: pick it up in the Desert, fill it at the Icicle, give it to Sick Man.
	if stage == "cup" then
		if not hasTool("Cup") then
			farmState.saberSub = "getcup"
			farmState.statusPhase = "Auto Saber: getting the Cup"
			farmState.statusTarget = "Cup"
			local arrived = travelTo(SABER_POS.cup, speed, 8, true)
			if arrived and now >= farmState.saberActAt then
				farmState.saberActAt = now + 0.8
				farmState.saberStuck = farmState.saberStuck + 1
				invokeSaber("GetCup")
				touchSaberObject(getSaberMapFolder("Desert", "Cup"))
				farmState.saberProgressAt = 0
			end
		elseif farmState.saberSub ~= "sick" then
			farmState.saberSub = "fill"
			farmState.statusPhase = "Auto Saber: filling the Cup"
			farmState.statusTarget = "Icicle"
			local arrived = travelTo(SABER_POS.ice, speed, 8, true)
			if arrived and now >= farmState.saberActAt then
				farmState.saberActAt = now + 0.9
				farmState.saberStuck = farmState.saberStuck + 1
				local cup = equipToolByName("Cup")
				if cup then
					invokeSaber("FillCup", cup)
				end
				farmState.saberSub = "sick"
				farmState.saberProgressAt = 0
			end
		else
			farmState.statusPhase = "Auto Saber: giving the Cup to Sick Man"
			farmState.statusTarget = "Sick Man"
			local arrived = travelTo(SABER_POS.sick, speed, 8, true)
			if arrived and now >= farmState.saberActAt then
				farmState.saberActAt = now + 0.9
				farmState.saberStuck = farmState.saberStuck + 1
				invokeSaber("SickMan")
				farmState.saberProgressAt = 0
				if farmState.saberStuck >= 5 then
					-- Sick Man did not accept the cup: refill it and try again.
					farmState.saberSub = "fill"
					farmState.saberStuck = 0
				end
			end
		end
		return true
	end

	-- 4) Rich Son gives the next step of the quest.
	if stage == "richson" then
		farmState.statusPhase = "Auto Saber: talking to Rich Man"
		farmState.statusTarget = "Rich Son"
		local arrived = travelTo(SABER_POS.rich, speed, 8, true)
		if arrived and now >= farmState.saberActAt then
			farmState.saberActAt = now + 0.9
			farmState.saberStuck = farmState.saberStuck + 1
			invokeSaber("RichSon")
			farmState.saberProgressAt = 0
		end
		return true
	end

	-- 5) Defeat Mob Leader on the Mob Island.
	if stage == "mob" then
		farmState.statusPhase = "Auto Saber: Mob Leader"
		if fightSaberBoss(now, char, hrp, "Mob Leader") then
			speedUpSaberProgress(now, 0.4)
			return true
		end
		farmState.statusPhase = "Auto Saber: waiting for Mob Leader"
		local arrived = travelTo(SABER_POS.mob, speed, 10, true)
		farmState.statusTarget = arrived and "Waiting for Mob Leader" or "Mob Island"
		speedUpSaberProgress(now, 0.4)
		return true
	end

	-- 6) Claim the Relic from Rich Son, then place it at the Jungle door.
	if stage == "relic" then
		if hasTool("Relic") then
			farmState.statusPhase = "Auto Saber: placing the Relic"
			farmState.statusTarget = "Jungle door"
			local arrived = travelTo(SABER_POS.relic, speed, 8, true)
			if arrived and now >= farmState.saberActAt then
				farmState.saberActAt = now + 0.9
				farmState.saberStuck = farmState.saberStuck + 1
				local relic = equipToolByName("Relic")
				invokeSaber("PlaceRelic")
				local invis = getSaberMapFolder("Jungle", "Final", "Invis")
				if relic and invis and invis:IsA("BasePart") then
					local handle = relic:FindFirstChild("Handle")
					if handle and handle:IsA("BasePart") then
						touchPair(handle, invis)
					end
					touchPart(invis)
				end
				farmState.saberProgressAt = 0
			end
		else
			farmState.statusPhase = "Auto Saber: claiming the Relic"
			farmState.statusTarget = "Rich Man"
			local arrived = travelTo(SABER_POS.rich, speed, 8, true)
			if arrived and now >= farmState.saberActAt then
				farmState.saberActAt = now + 0.9
				farmState.saberStuck = farmState.saberStuck + 1
				invokeSaber("RichSon")
				farmState.saberProgressAt = 0
			end
		end
		return true
	end

	-- 7) Defeat Saber Expert inside the Jungle room and pick up the Saber.
	if stage == "expert" then
		farmState.statusPhase = "Auto Saber: Saber Expert"
		if fightSaberBoss(now, char, hrp, "Saber Expert") then
			speedUpSaberProgress(now, 0.4)
			return true
		end
		if tryPickupSaberDrop() then
			farmState.statusPhase = "Auto Saber: Saber obtained!"
			farmState.statusTarget = "Done"
			stopAutoSaberToggle()
			return true
		end
		farmState.statusPhase = "Auto Saber: waiting for Saber Expert"
		local goal = farmState.saberBossPos or SABER_POS.shanks
		local arrived = travelTo(goal, speed, 8, true)
		farmState.statusTarget = arrived and "Waiting at Saber room" or "Saber Expert room"
		if arrived then
			tryPickupSaberDrop()
		end
		speedUpSaberProgress(now, 0.4)
		return true
	end
	return false
end

AutoFarm.updateStat = updateAutoStat
AutoFarm.handleSaber = handleAutoSaber
AutoFarm.resetSaber = resetAutoSaberState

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
		travelTo(goal, speed, 8, true)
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
	local arrived = travelTo(hoverPos, speed, 6, true)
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
		local clock = formatTimer(nextSpawn)
		paintFruitHeader(fruitCount,clock)
		fruitBarLabel.Text = string.format(
			"FRUITS ON MAP: %d  //  NEXT FRUIT SPAWN: %s  //  SPAWN EVERY %dm  //  AUTO FRUIT: %s",
			fruitCount,
			clock,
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
		or State["farm.autoSaber"] == true
		or State["farm.autoStat"] == true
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
		or State["farm.autoSaber"] == true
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

	AutoFarm.updateStat(now)

	if ultimaOn then
		handleUltima(now, char, hrp)
		return
	end

	if State["farm.autoSaber"] == true then
		if not farmState.autoSaberWasOn then
			farmState.autoSaberWasOn = true
			AutoFarm.resetSaber()
			farmState.statusPhase = "Auto Saber starting"
		end
		if AutoFarm.handleSaber(now, char, hrp) then
			return
		end
	elseif farmState.autoSaberWasOn then
		farmState.autoSaberWasOn = false
		farmState.saberStage = nil
		farmState.saberSub = nil
		farmState.saberProgress = nil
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

if isBloxFruits then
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
end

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

if isBloxFruits then
	task.spawn(function()
		while not destroyed do
			local ok, err = pcall(updateSuperVision, os.clock())
			if not ok then
				farmWarn(err)
			end
			task.wait(0.1)
		end
	end)
end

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
	-- Flush only unsaved changes; old delayed callbacks now see destroyed.
	if config.dirty and config.writable then
		local ok = pcall(saveConfig)
		if not ok then warn("[SannyHook] Could not save settings on exit.") end
	end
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
