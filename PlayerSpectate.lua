--!nocheck
--[[
	Player Spectate
	---------------
	Modern, compact and mobile-friendly player spectating UI built on the
	expandable single-button GUI reference.

	• Main GUI (separate ScreenGui) uses the reference layout:
	    - One square spectator logo button (◉) is BOTH the expand and
	      minimize button, and the ONLY drag handle.
	    - Tapping the button opens / closes the player dropdown panel.
	    - Pressing and dragging moves the whole dropdown assembly.
	    - The button stays pinned on the panel's top-left corner and the
	      panel grows from that corner toward the right and bottom.
	    - The panel stays inside the safe area and is clamped on resize.
	• The dropdown panel lists all other players (avatars + usernames only),
	  sorted, deduplicated, incrementally synced on join / leave. Selecting a
	  player starts / switches spectating and minimizes the dropdown again.
	• Spectate overlay (its own ScreenGui) with avatar, username, status,
	  previous / next arrows, a Teleport (TP) button that moves your character
	  to the spectated player's position, and a close button.
	• Avatars use the native rbxthumb headshot (w/h form) immediately, then
	  upgrade through GetUserThumbnailAsync or the thumbnails web API.
	• Camera control uses Workspace.CurrentCamera with CameraType.Custom and
	  follows the target's Humanoid across deaths / respawns; stopping or the
	  target leaving restores the original camera (including Scriptable CFrame).
	• Works in Roblox (LocalScript) and in executors that provide gethui().

	Usage: run as a LocalScript / executor script. Everything is self-contained.
--]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")

local LocalPlayer = Players.LocalPlayer
if not LocalPlayer then
	warn("PlayerSpectate must be run from a LocalScript on the client.")
	return
end
local playerGui = LocalPlayer:WaitForChild("PlayerGui")

--------------------------------------------------------------------------------
-- 1. Configuration (reference GUI layout, adapted for the player dropdown)
--------------------------------------------------------------------------------

local BUTTON_SIZE = 42
local PANEL_WIDTH = 260
local PANEL_MAX_HEIGHT = 320
local HEADER_HEIGHT = 44
local ROW_HEIGHT = 34
local ROW_GAP = 3
local PANEL_BOTTOM_PADDING = 8

local CORNER_RADIUS = 10
local PANEL_CORNER_RADIUS = 14

local EXPAND_TIME = 0.30
local COLLAPSE_TIME = 0.30
local DRAG_SMOOTH_TIME = 0.12
local BUTTON_FEEDBACK_TIME = 0.08
local VIEWPORT_TWEEN_TIME = 0.15

local DRAG_THRESHOLD = 8
local INITIAL_POSITION = Vector2.new(24, 24)
local EDGE_PADDING = 8

local SPECTATE_PANEL_HEIGHT = 72
local SPECTATE_BUTTON_SIZE = 40
local SPECTATE_AVATAR_SIZE = 42
local SPECTATE_HIDDEN_Y = 96
local SPECTATE_VISIBLE_Y = -24

local THUMBNAIL_SIZE = 150
local THUMBNAIL_RETRY_SECONDS = 30

local ROW_BACKGROUND_TRANSPARENCY = 0.955
local ROW_HOVER_TRANSPARENCY = 0.90
local ROW_SELECTED_TRANSPARENCY = 0.86

local C = {
	panel = Color3.fromRGB(22, 22, 30),
	button = Color3.fromRGB(34, 35, 47),
	buttonPressed = Color3.fromRGB(50, 51, 70),
	icon = Color3.fromRGB(245, 246, 252),
	text = Color3.fromRGB(243, 244, 250),
	muted = Color3.fromRGB(148, 151, 171),
	accent = Color3.fromRGB(196, 181, 253),
	accentBright = Color3.fromRGB(224, 214, 255),
	badge = Color3.fromRGB(42, 43, 62),
	stroke = Color3.fromRGB(255, 255, 255),
	row = Color3.fromRGB(255, 255, 255),
	danger = Color3.fromRGB(255, 110, 128),
	dangerBg = Color3.fromRGB(64, 26, 38),
	dangerHover = Color3.fromRGB(84, 34, 48),
	warning = Color3.fromRGB(255, 198, 96),
}

local STROKE_TRANSPARENCY = 0.84

local EXPAND_TWEEN_INFO = TweenInfo.new(EXPAND_TIME, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
local COLLAPSE_TWEEN_INFO = TweenInfo.new(COLLAPSE_TIME, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
local DRAG_TWEEN_INFO = TweenInfo.new(DRAG_SMOOTH_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local VIEWPORT_TWEEN_INFO = TweenInfo.new(VIEWPORT_TWEEN_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local BUTTON_FEEDBACK_TWEEN_INFO = TweenInfo.new(BUTTON_FEEDBACK_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

--------------------------------------------------------------------------------
-- 2. Small UI helpers
--------------------------------------------------------------------------------

local function new(className, properties, parent)
	local instance = Instance.new(className)
	if properties then
		for property, value in pairs(properties) do
			instance[property] = value
		end
	end
	instance.Parent = parent
	return instance
end

local function addCorner(parent, radius)
	return new("UICorner", { CornerRadius = UDim.new(0, radius) }, parent)
end

local function addStroke(parent, color, transparency, thickness)
	return new("UIStroke", {
		Color = color,
		Transparency = transparency or 0,
		Thickness = thickness or 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, parent)
end

-- Press-scale / hover-scale feedback that works with mouse and touch.
local function addPressScale(button, pressScale, hoverScale)
	local scale = new("UIScale", { Scale = 1 }, button)
	local activeTween = nil

	local function animateScale(target, duration)
		if activeTween then
			activeTween:Cancel()
		end
		activeTween = TweenService:Create(
			scale,
			TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Scale = target }
		)
		activeTween:Play()
	end

	button.InputBegan:Connect(function(input)
		local inputType = input.UserInputType
		if inputType == Enum.UserInputType.Touch or inputType == Enum.UserInputType.MouseButton1 then
			animateScale(pressScale, 0.08)
		end
	end)

	button.InputEnded:Connect(function(input)
		local inputType = input.UserInputType
		if inputType == Enum.UserInputType.Touch or inputType == Enum.UserInputType.MouseButton1 then
			animateScale(1, 0.14)
		end
	end)

	button.MouseEnter:Connect(function()
		animateScale(hoverScale, 0.1)
	end)

	button.MouseLeave:Connect(function()
		animateScale(1, 0.1)
	end)

	return scale
end

-- Animated background tint for desktop hover.
local function addHoverTint(button, normalColor, hoverColor)
	local currentNormal = normalColor
	local currentHover = hoverColor
	local isHovered = false
	local activeTween = nil

	local function tweenTo(color, duration)
		if activeTween then
			activeTween:Cancel()
		end
		activeTween = TweenService:Create(
			button,
			TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ BackgroundColor3 = color }
		)
		activeTween:Play()
	end

	button.MouseEnter:Connect(function()
		isHovered = true
		tweenTo(currentHover, 0.12)
	end)

	button.MouseLeave:Connect(function()
		isHovered = false
		tweenTo(currentNormal, 0.14)
	end)

	return {
		setColors = function(newNormal, newHover, snap)
			currentNormal = newNormal
			currentHover = newHover
			if snap then
				if activeTween then
					activeTween:Cancel()
				end
				button.BackgroundColor3 = isHovered and currentHover or currentNormal
			else
				tweenTo(isHovered and currentHover or currentNormal, 0.14)
			end
		end,
		reset = function()
			isHovered = false
			tweenTo(currentNormal, 0.14)
		end,
	}
end

-- Row highlight: reference-style translucent white row that brightens on
-- hover and turns lavender when it is the selected player.
local function addRowHighlight(button)
	local selected = false
	local hovered = false
	local activeTween = nil

	local function apply(snap)
		if activeTween then
			activeTween:Cancel()
			activeTween = nil
		end

		local color, transparency
		if selected then
			color = C.accent
			transparency = hovered and 0.78 or ROW_SELECTED_TRANSPARENCY
		else
			color = C.row
			transparency = hovered and ROW_HOVER_TRANSPARENCY or ROW_BACKGROUND_TRANSPARENCY
		end

		if snap then
			button.BackgroundColor3 = color
			button.BackgroundTransparency = transparency
			return
		end

		local tween = TweenService:Create(
			button,
			TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ BackgroundColor3 = color, BackgroundTransparency = transparency }
		)
		activeTween = tween
		tween.Completed:Connect(function()
			if activeTween == tween then
				activeTween = nil
			end
		end)
		tween:Play()
	end

	button.MouseEnter:Connect(function()
		hovered = true
		apply(false)
	end)

	button.MouseLeave:Connect(function()
		hovered = false
		apply(false)
	end)

	return {
		setSelected = function(isSelected, snap)
			selected = isSelected
			apply(snap)
		end,
	}
end

--------------------------------------------------------------------------------
-- 3. Avatar thumbnails (native rbxthumb + upgrade / fallbacks)
--------------------------------------------------------------------------------

local function headshotUri(userId)
	-- Native Roblox thumbnail URL. The `w` / `h` pair is the form the client
	-- resolves reliably; the old `size=` shorthand can leave the image blank.
	return string.format(
		"rbxthumb://type=AvatarHeadShot&id=%d&w=%d&h=%d",
		userId,
		THUMBNAIL_SIZE,
		THUMBNAIL_SIZE
	)
end

local function thumbnailsApiUrl(userId)
	return string.format(
		"https://thumbnails.roblox.com/v1/users/avatar-headshot?userIds=%d&size=%dx%d&format=Png&isCircular=false",
		userId,
		THUMBNAIL_SIZE,
		THUMBNAIL_SIZE
	)
end

local function extractThumbnailUrl(body)
	if type(body) ~= "string" then
		return nil
	end
	local url = string.match(body, '"imageUrl"%s*:%s*"([^"]+)"')
	if not url or url == "" or url == "null" then
		return nil
	end
	url = string.gsub(url, "\\/", "/")
	url = string.gsub(url, "\\u0026", "&")
	return url
end

-- Executors such as Delta expose optional HTTP helpers. When none exist the
-- native rbxthumb image is kept, so avatars still render.
local function httpGet(url)
	local gameHttpGet = nil
	pcall(function()
		gameHttpGet = game.HttpGet
	end)
	if type(gameHttpGet) == "function" then
		local ok, body = pcall(function()
			return game:HttpGet(url)
		end)
		if ok and type(body) == "string" and body ~= "" then
			return body
		end
	end

	if type(request) == "function" then
		local ok, response = pcall(request, { Url = url, Method = "GET" })
		if ok and type(response) == "table" and type(response.Body) == "string" then
			return response.Body
		end
	end

	if type(http_request) == "function" then
		local ok, response = pcall(http_request, { Url = url, Method = "GET" })
		if ok and type(response) == "table" and type(response.Body) == "string" then
			return response.Body
		end
	end

	if type(syn) == "table" and type(syn.request) == "function" then
		local ok, response = pcall(syn.request, { Url = url, Method = "GET" })
		if ok and type(response) == "table" and type(response.Body) == "string" then
			return response.Body
		end
	end

	return nil
end

local thumbnailCache = {}
local thumbnailWaiting = {}
local thumbnailFailedAt = {}
local avatarOwners = setmetatable({}, { __mode = "k" })

local function resolveThumbnail(userId)
	local ok, content = pcall(function()
		return Players:GetUserThumbnailAsync(userId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size150x150)
	end)
	if ok and type(content) == "string" and content ~= "" then
		return content
	end

	local url = extractThumbnailUrl(httpGet(thumbnailsApiUrl(userId)))
	if url then
		return url
	end

	return nil
end

-- Show the native rbxthumb headshot immediately, then upgrade it to the
-- resolved CDN URL when one is available. Requests are cached per UserId,
-- shared between all labels, and failed lookups back off briefly.
local function setAvatarImage(imageLabel, player)
	if not imageLabel or not player then
		return
	end
	local userId = player.UserId
	avatarOwners[imageLabel] = userId
	imageLabel.Image = headshotUri(userId)

	local cached = thumbnailCache[userId]
	if cached then
		imageLabel.Image = cached
		return
	end

	local waiters = thumbnailWaiting[userId]
	if waiters then
		table.insert(waiters, imageLabel)
		return
	end

	local failedAt = thumbnailFailedAt[userId]
	if failedAt and (os.clock() - failedAt) < THUMBNAIL_RETRY_SECONDS then
		return
	end

	waiters = { imageLabel }
	thumbnailWaiting[userId] = waiters
	task.spawn(function()
		local url = resolveThumbnail(userId)
		thumbnailWaiting[userId] = nil
		if url then
			thumbnailCache[userId] = url
			thumbnailFailedAt[userId] = nil
			for _, label in ipairs(waiters) do
				if label.Parent ~= nil and avatarOwners[label] == userId then
					label.Image = url
				end
			end
		else
			thumbnailFailedAt[userId] = os.clock()
		end
	end)
end

local function clearAvatarImage(imageLabel)
	if not imageLabel then
		return
	end
	avatarOwners[imageLabel] = nil
	imageLabel.Image = ""
end

--------------------------------------------------------------------------------
-- 4. Screen GUIs (main reference dropdown + separate spectate overlay)
--------------------------------------------------------------------------------

local function getGuiParent()
	if gethui then
		local ok, hiddenUi = pcall(gethui)
		if ok and hiddenUi then
			return hiddenUi
		end
	end
	return playerGui
end

local guiParent = getGuiParent()

-- Remove a previous copy when the script is re-run in the same session.
for _, guiName in ipairs({ "PlayerSpectateMain", "PlayerSpectateOverlay" }) do
	local oldGui = guiParent:FindFirstChild(guiName)
	if oldGui then
		oldGui:Destroy()
	end
end

-- CoreUISafeInsets keeps every child clear of the top bar and device cutouts
-- (notches, rounded corners). All main GUI positions are relative to that
-- safe area, so no manual inset math is needed.
local mainGui = new("ScreenGui", {
	Name = "PlayerSpectateMain",
	ResetOnSpawn = false,
	ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	DisplayOrder = 1000,
	Enabled = true,
}, guiParent)

local spectateGui = new("ScreenGui", {
	Name = "PlayerSpectateOverlay",
	ResetOnSpawn = false,
	ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	DisplayOrder = 1001,
	Enabled = false,
}, guiParent)

--------------------------------------------------------------------------------
-- 5. Main GUI: reference expandable dropdown
--------------------------------------------------------------------------------

-- Invisible window / drag origin.
-- Its top-left corner is the button's top-left corner AND the panel's top-left
-- corner. It is sized for the expanded panel; only its Position changes while
-- dragging.
local window = new("Frame", {
	Name = "Window",
	Position = UDim2.fromOffset(INITIAL_POSITION.X, INITIAL_POSITION.Y),
	Size = UDim2.fromOffset(PANEL_WIDTH, HEADER_HEIGHT + ROW_HEIGHT + PANEL_BOTTOM_PADDING),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Active = false,
	ClipsDescendants = false,
	ZIndex = 1,
}, mainGui)

-- Expanding panel. It starts at button size, under the button, and grows
-- right / down from the shared top-left corner.
local panel = new("Frame", {
	Name = "Panel",
	Position = UDim2.fromOffset(0, 0),
	Size = UDim2.fromOffset(BUTTON_SIZE, BUTTON_SIZE),
	BackgroundColor3 = C.panel,
	BorderSizePixel = 0,
	ClipsDescendants = true,
	Active = true,
	Visible = false,
	ZIndex = 1,
}, window)
addCorner(panel, PANEL_CORNER_RADIUS)
addStroke(panel, C.stroke, STROKE_TRANSPARENCY, 1)

-- Content is drawn inside a CanvasGroup so the whole dropdown can fade as one.
local content = new("CanvasGroup", {
	Name = "Content",
	Position = UDim2.fromOffset(0, 0),
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	GroupTransparency = 1,
	Visible = false,
	ZIndex = 2,
}, panel)

-- Header (sits to the right of the button).
local headingLabel = new("TextLabel", {
	Name = "Heading",
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(BUTTON_SIZE + 12, 7),
	Size = UDim2.new(1, -(BUTTON_SIZE + 22), 0, 16),
	Text = "SPECTATE",
	Font = Enum.Font.GothamBold,
	TextSize = 12,
	TextColor3 = C.text,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextYAlignment = Enum.TextYAlignment.Center,
	Active = false,
	ZIndex = 3,
}, content)

local subheadingLabel = new("TextLabel", {
	Name = "Subheading",
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(BUTTON_SIZE + 12, 22),
	Size = UDim2.new(1, -(BUTTON_SIZE + 22), 0, 13),
	Text = "Select a player",
	Font = Enum.Font.Gotham,
	TextSize = 10,
	TextColor3 = C.muted,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextYAlignment = Enum.TextYAlignment.Center,
	TextTruncate = Enum.TextTruncate.AtEnd,
	Active = false,
	ZIndex = 3,
}, content)

-- Player rows live in a scrolling frame below the header.
local playerScroll = new("ScrollingFrame", {
	Name = "PlayerScroll",
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Position = UDim2.fromOffset(0, HEADER_HEIGHT),
	Size = UDim2.new(1, 0, 1, -HEADER_HEIGHT),
	CanvasSize = UDim2.new(0, 0, 0, 0),
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
	ScrollingDirection = Enum.ScrollingDirection.Y,
	ScrollingEnabled = true,
	ScrollBarThickness = 3,
	ScrollBarImageColor3 = C.accent,
	ScrollBarImageTransparency = 0.3,
	ElasticBehavior = Enum.ElasticBehavior.Never,
	ClipsDescendants = true,
	Active = true,
	ZIndex = 3,
}, content)

new("UIListLayout", {
	SortOrder = Enum.SortOrder.LayoutOrder,
	FillDirection = Enum.FillDirection.Vertical,
	HorizontalAlignment = Enum.HorizontalAlignment.Center,
	Padding = UDim.new(0, ROW_GAP),
}, playerScroll)

new("UIPadding", {
	PaddingTop = UDim.new(0, 0),
	PaddingBottom = UDim.new(0, PANEL_BOTTOM_PADDING),
	PaddingLeft = UDim.new(0, 8),
	PaddingRight = UDim.new(0, 8),
}, playerScroll)

-- Main button: on top of the panel's top-left corner, at window-local (0, 0).
-- It is both the expand and the minimize button, and the only drag handle.
local mainButton = new("TextButton", {
	Name = "MainButton",
	Position = UDim2.fromOffset(0, 0),
	Size = UDim2.fromOffset(BUTTON_SIZE, BUTTON_SIZE),
	BackgroundColor3 = C.button,
	BorderSizePixel = 0,
	AutoButtonColor = false,
	Active = true,
	Selectable = false,
	Text = "",
	ZIndex = 10,
}, window)
addCorner(mainButton, CORNER_RADIUS)
addStroke(mainButton, C.stroke, STROKE_TRANSPARENCY, 1)

-- Spectator logo glyph (round mark, never a minus icon).
new("TextLabel", {
	Name = "Glyph",
	BackgroundTransparency = 1,
	Position = UDim2.fromScale(0, 0),
	Size = UDim2.fromScale(1, 1),
	Text = "◉",
	Font = Enum.Font.GothamBold,
	TextSize = 20,
	TextColor3 = C.icon,
	TextXAlignment = Enum.TextXAlignment.Center,
	TextYAlignment = Enum.TextYAlignment.Center,
	Active = false,
	ZIndex = 11,
}, mainButton)

--------------------------------------------------------------------------------
-- 6. Spectate overlay GUI (separate ScreenGui)
--------------------------------------------------------------------------------

local spectatePanel = new("Frame", {
	Name = "SpectatePanel",
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, SPECTATE_HIDDEN_Y),
	Size = UDim2.new(1, -24, 0, SPECTATE_PANEL_HEIGHT),
	BackgroundColor3 = C.panel,
	BorderSizePixel = 0,
	ClipsDescendants = true,
	Active = true,
}, spectateGui)
new("UISizeConstraint", {
	MaxSize = Vector2.new(430, SPECTATE_PANEL_HEIGHT),
}, spectatePanel)
addCorner(spectatePanel, 18)
addStroke(spectatePanel, C.stroke, STROKE_TRANSPARENCY, 1)

local spectateScale = new("UIScale", { Scale = 1 }, spectatePanel)

-- Profile block (avatar + username + status) is what slides/fades on switch.
local profileGroup = new("Frame", {
	Name = "ProfileGroup",
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Position = UDim2.fromOffset(58, 0),
	Size = UDim2.new(1, -208, 0, SPECTATE_PANEL_HEIGHT),
	Active = false,
}, spectatePanel)

local spectateAvatar = new("ImageLabel", {
	Name = "Avatar",
	BackgroundColor3 = C.badge,
	BorderSizePixel = 0,
	Position = UDim2.fromOffset(0, 15),
	Size = UDim2.fromOffset(SPECTATE_AVATAR_SIZE, SPECTATE_AVATAR_SIZE),
	Image = "",
	ScaleType = Enum.ScaleType.Fit,
	Active = false,
}, profileGroup)
addCorner(spectateAvatar, 13)
addStroke(spectateAvatar, C.stroke, STROKE_TRANSPARENCY, 1)

local spectateDetails = new("Frame", {
	Name = "Details",
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Position = UDim2.fromOffset(50, 11),
	Size = UDim2.new(1, -50, 0, 50),
	Active = false,
}, profileGroup)

local spectateName = new("TextLabel", {
	Name = "Username",
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(0, 1),
	Size = UDim2.new(1, 0, 0, 24),
	Text = "",
	Font = Enum.Font.GothamBold,
	TextSize = 15,
	TextColor3 = C.text,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextYAlignment = Enum.TextYAlignment.Center,
	TextTruncate = Enum.TextTruncate.AtEnd,
	Active = false,
}, spectateDetails)

local spectateStatusDot = new("Frame", {
	Name = "StatusDot",
	BackgroundColor3 = C.accent,
	BorderSizePixel = 0,
	Position = UDim2.fromOffset(0, 31),
	Size = UDim2.fromOffset(7, 7),
	Active = false,
}, spectateDetails)
addCorner(spectateStatusDot, 4)

local spectateStatus = new("TextLabel", {
	Name = "Status",
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(12, 23),
	Size = UDim2.new(1, -12, 0, 22),
	Text = "Spectating",
	Font = Enum.Font.Gotham,
	TextSize = 12,
	TextColor3 = C.accent,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextYAlignment = Enum.TextYAlignment.Center,
	TextTruncate = Enum.TextTruncate.AtEnd,
	Active = false,
}, spectateDetails)

-- Previous player
local prevButton = new("TextButton", {
	Name = "PreviousPlayer",
	AutoButtonColor = false,
	Active = true,
	Position = UDim2.fromOffset(10, 16),
	Size = UDim2.fromOffset(SPECTATE_BUTTON_SIZE, SPECTATE_BUTTON_SIZE),
	BackgroundColor3 = C.button,
	BorderSizePixel = 0,
	Text = "<",
	Font = Enum.Font.GothamBold,
	TextSize = 24,
	TextColor3 = C.text,
	TextXAlignment = Enum.TextXAlignment.Center,
	TextYAlignment = Enum.TextYAlignment.Center,
}, spectatePanel)
addCorner(prevButton, 13)
addStroke(prevButton, C.stroke, STROKE_TRANSPARENCY, 1)
addHoverTint(prevButton, C.button, C.buttonPressed)
addPressScale(prevButton, 0.9, 1.06)

-- Next player
local nextButton = new("TextButton", {
	Name = "NextPlayer",
	AutoButtonColor = false,
	Active = true,
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -102, 0, 16),
	Size = UDim2.fromOffset(SPECTATE_BUTTON_SIZE, SPECTATE_BUTTON_SIZE),
	BackgroundColor3 = C.button,
	BorderSizePixel = 0,
	Text = ">",
	Font = Enum.Font.GothamBold,
	TextSize = 24,
	TextColor3 = C.text,
	TextXAlignment = Enum.TextXAlignment.Center,
	TextYAlignment = Enum.TextYAlignment.Center,
}, spectatePanel)
addCorner(nextButton, 13)
addStroke(nextButton, C.stroke, STROKE_TRANSPARENCY, 1)
addHoverTint(nextButton, C.button, C.buttonPressed)
addPressScale(nextButton, 0.9, 1.06)

-- Teleport to the spectated player's position ("TP" fits the compact 40px button).
local teleportButton = new("TextButton", {
	Name = "TeleportButton",
	AutoButtonColor = false,
	Active = true,
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -56, 0, 16),
	Size = UDim2.fromOffset(SPECTATE_BUTTON_SIZE, SPECTATE_BUTTON_SIZE),
	BackgroundColor3 = C.accent,
	BorderSizePixel = 0,
	Text = "TP",
	Font = Enum.Font.GothamBold,
	TextSize = 13,
	TextColor3 = C.panel,
	TextXAlignment = Enum.TextXAlignment.Center,
	TextYAlignment = Enum.TextYAlignment.Center,
}, spectatePanel)
addCorner(teleportButton, 13)
addStroke(teleportButton, C.stroke, 0.7, 1)
addHoverTint(teleportButton, C.accent, C.accentBright)
addPressScale(teleportButton, 0.9, 1.06)

-- Stop spectating
local closeButton = new("TextButton", {
	Name = "StopSpectating",
	AutoButtonColor = false,
	Active = true,
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -10, 0, 16),
	Size = UDim2.fromOffset(SPECTATE_BUTTON_SIZE, SPECTATE_BUTTON_SIZE),
	BackgroundColor3 = C.dangerBg,
	BorderSizePixel = 0,
	Text = "×",
	Font = Enum.Font.GothamBold,
	TextSize = 26,
	TextColor3 = C.danger,
	TextXAlignment = Enum.TextXAlignment.Center,
	TextYAlignment = Enum.TextYAlignment.Center,
}, spectatePanel)
addCorner(closeButton, 13)
addStroke(closeButton, C.danger, 0.55, 1)
addHoverTint(closeButton, C.dangerBg, C.dangerHover)
addPressScale(closeButton, 0.9, 1.06)

--------------------------------------------------------------------------------
-- 7. Shared state
--------------------------------------------------------------------------------

local selectedPlayer = nil
local orderedPlayers = {}
local playerItems = {}
local leavingPlayers = setmetatable({}, { __mode = "k" })
local emptyStateLabel = nil

local isExpanded = false
local expandedHeight = HEADER_HEIGHT + ROW_HEIGHT + PANEL_BOTTOM_PADDING
local anchorPosition = Vector2.new(INITIAL_POSITION.X, INITIAL_POSITION.Y)

-- Active pointer press (only set when the press began inside the logo button).
local activeInput = nil
local activeInputType = nil
local pressStartPosition = Vector2.new(0, 0)
local pressStartAnchorPosition = Vector2.new(0, 0)
local isDragging = false

-- Running tweens kept so animations can be cancelled and reversed cleanly.
local panelSizeTween = nil
local contentTween = nil
local positionTween = nil
local buttonColorTween = nil

-- Spectate / camera state.
local isSpectating = false
local currentTarget = nil
local originalCamera = nil
local targetCharacterConnection = nil
local targetHumanoidConnection = nil
local targetBindToken = 0
local currentStatusText = "Spectating"
local currentStatusColor = C.accent
local teleportFeedbackToken = 0
local profileTransitionToken = 0
local profileTweens = {}
local spectateVisible = false
local spectatePanelToken = 0
local spectatePanelTweens = {}
local viewportConnection = nil

-- Forward declarations for callbacks assigned later.
local selectPlayerFromDropdown
local startSpectating
local switchSpectating
local stopSpectating
local handleTargetLeft

--------------------------------------------------------------------------------
-- 8. Safe-area sizing, clamping, movement and expand / collapse
--------------------------------------------------------------------------------

-- With CoreUISafeInsets, mainGui.AbsoluteSize is the usable safe-area size
-- (viewport minus top bar and cutouts). Window positions are relative to it.
local function getSafeAreaSize()
	local area = mainGui.AbsoluteSize
	if area and area.X > 0 and area.Y > 0 then
		return area
	end
	local camera = workspace.CurrentCamera
	return (camera and camera.ViewportSize) or Vector2.new(1280, 720)
end

-- Expanded size: width fixed (clamped on tiny screens), height follows the
-- number of rows up to PANEL_MAX_HEIGHT (extra rows scroll).
local function getExpandedSize()
	local safeArea = getSafeAreaSize()
	local available = safeArea - Vector2.new(EDGE_PADDING * 2, EDGE_PADDING * 2)
	return Vector2.new(
		math.max(BUTTON_SIZE, math.min(PANEL_WIDTH, available.X)),
		math.max(BUTTON_SIZE, math.min(expandedHeight, available.Y))
	)
end

local function getFootprint(expandedState)
	if expandedState then
		return getExpandedSize()
	end
	return Vector2.new(BUTTON_SIZE, BUTTON_SIZE)
end

local function clampAnchorPosition(position, expandedState)
	local footprint = getFootprint(expandedState)
	local safeArea = getSafeAreaSize()
	local maxX = math.max(EDGE_PADDING, safeArea.X - footprint.X - EDGE_PADDING)
	local maxY = math.max(EDGE_PADDING, safeArea.Y - footprint.Y - EDGE_PADDING)
	return Vector2.new(
		math.clamp(position.X, EDGE_PADDING, maxX),
		math.clamp(position.Y, EDGE_PADDING, maxY)
	)
end

local function getWindowPosition()
	local position = window.Position
	return Vector2.new(position.X.Offset, position.Y.Offset)
end

local function tweenWindowPosition(targetPosition, tweenInfo)
	if positionTween then
		positionTween:Cancel()
		positionTween = nil
	end

	anchorPosition = targetPosition

	local tween = TweenService:Create(window, tweenInfo, {
		Position = UDim2.fromOffset(targetPosition.X, targetPosition.Y),
	})
	positionTween = tween
	tween.Completed:Connect(function()
		if positionTween == tween then
			positionTween = nil
		end
	end)
	tween:Play()
end

-- Recompute the window footprint after the row count or safe area changes and
-- keep the current state inside the safe area.
local function refreshPanelSize(animate)
	local size = getExpandedSize()
	window.Size = UDim2.fromOffset(size.X, size.Y)

	if isExpanded then
		if panelSizeTween then
			local oldTween = panelSizeTween
			panelSizeTween = nil
			oldTween:Cancel()
		end

		local targetSize = UDim2.fromOffset(size.X, size.Y)
		if animate and panel.Visible then
			local tween = TweenService:Create(
				panel,
				TweenInfo.new(0.18, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
				{ Size = targetSize }
			)
			panelSizeTween = tween
			tween.Completed:Connect(function()
				if panelSizeTween == tween then
					panelSizeTween = nil
				end
			end)
			tween:Play()
		else
			panel.Size = targetSize
		end
	end

	local goalPosition = clampAnchorPosition(anchorPosition, isExpanded)
	if (goalPosition - anchorPosition).Magnitude > 0.01 then
		tweenWindowPosition(
			goalPosition,
			TweenInfo.new(0.18, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
		)
	end
end

local function setButtonPressed(pressed)
	if buttonColorTween then
		buttonColorTween:Cancel()
		buttonColorTween = nil
	end

	local tween = TweenService:Create(mainButton, BUTTON_FEEDBACK_TWEEN_INFO, {
		BackgroundColor3 = pressed and C.buttonPressed or C.button,
	})
	buttonColorTween = tween
	tween.Completed:Connect(function()
		if buttonColorTween == tween then
			buttonColorTween = nil
		end
	end)
	tween:Play()
end

local function setExpanded(shouldExpand)
	if isExpanded == shouldExpand then
		return
	end

	isExpanded = shouldExpand

	-- Cancel any in-progress panel animation and continue from current values
	-- so rapid tap reversals stay smooth.
	if panelSizeTween then
		panelSizeTween:Cancel()
		panelSizeTween = nil
	end
	if contentTween then
		contentTween:Cancel()
		contentTween = nil
	end

	panel.Visible = true
	content.Visible = true

	local duration = shouldExpand and EXPAND_TIME or COLLAPSE_TIME
	local tweenInfo = shouldExpand and EXPAND_TWEEN_INFO or COLLAPSE_TWEEN_INFO
	local targetSize = shouldExpand and getExpandedSize() or Vector2.new(BUTTON_SIZE, BUTTON_SIZE)

	local expandedSize = getExpandedSize()
	window.Size = UDim2.fromOffset(expandedSize.X, expandedSize.Y)

	-- If the expanded panel would cross a safe-area edge, slide the whole
	-- assembly inward just enough to keep it visible.
	local goalPosition = clampAnchorPosition(anchorPosition, isExpanded)
	if (goalPosition - anchorPosition).Magnitude > 0.01 then
		tweenWindowPosition(goalPosition, tweenInfo)
	else
		anchorPosition = goalPosition
	end

	-- Top-left is fixed, so animating Size stretches right and downward.
	local sizeTween = TweenService:Create(panel, tweenInfo, {
		Size = UDim2.fromOffset(targetSize.X, targetSize.Y),
	})
	panelSizeTween = sizeTween
	sizeTween.Completed:Connect(function()
		if panelSizeTween == sizeTween then
			panelSizeTween = nil
		end
	end)
	sizeTween:Play()

	-- Fade content in while opening and out while closing.
	local fadeDuration = math.max(duration * (shouldExpand and 0.65 or 0.45), 0.01)
	local fadeTween = TweenService:Create(
		content,
		TweenInfo.new(fadeDuration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ GroupTransparency = shouldExpand and 0 or 1 }
	)
	contentTween = fadeTween
	fadeTween.Completed:Connect(function()
		if contentTween == fadeTween then
			contentTween = nil
		end
	end)
	fadeTween:Play()

	if not shouldExpand then
		sizeTween.Completed:Connect(function(playbackState)
			if playbackState == Enum.PlaybackState.Completed and not isExpanded then
				panel.Visible = false
				content.Visible = false
			end
		end)
	end
end

--------------------------------------------------------------------------------
-- 9. Drag + tap input (reference behavior)
--------------------------------------------------------------------------------

local function isPressInputType(inputType)
	return inputType == Enum.UserInputType.MouseButton1
		or inputType == Enum.UserInputType.Touch
end

local function inputPositionToVector2(input)
	local position = input.Position
	return Vector2.new(position.X, position.Y)
end

-- A press is accepted ONLY if it starts inside the logo button.
local function beginPress(input)
	if activeInput ~= nil then
		return -- one pointer at a time; ignore extra fingers
	end
	if not isPressInputType(input.UserInputType) then
		return
	end

	-- Stop any running movement tween so dragging starts from the true position.
	if positionTween then
		positionTween:Cancel()
		positionTween = nil
	end
	anchorPosition = getWindowPosition()

	activeInput = input
	activeInputType = input.UserInputType
	pressStartPosition = inputPositionToVector2(input)
	pressStartAnchorPosition = anchorPosition
	isDragging = false

	setButtonPressed(true)
end

-- Once movement passes the threshold, drag the whole assembly smoothly.
local function handleInputChanged(input)
	if activeInput == nil then
		return
	end

	local pointerPosition

	if activeInputType == Enum.UserInputType.MouseButton1 then
		if input.UserInputType ~= Enum.UserInputType.MouseMovement then
			return
		end
		pointerPosition = inputPositionToVector2(input)
	elseif activeInputType == Enum.UserInputType.Touch then
		-- Match the exact touch that started the press, so a second finger
		-- can never take over the drag.
		if input.UserInputType ~= Enum.UserInputType.Touch or input ~= activeInput then
			return
		end
		pointerPosition = inputPositionToVector2(input)
	else
		return
	end

	local totalDelta = pointerPosition - pressStartPosition

	if not isDragging then
		if totalDelta.Magnitude < DRAG_THRESHOLD then
			return -- still a potential tap
		end
		isDragging = true
	end

	-- Compute from the press-start position (not frame deltas) so short
	-- smoothing tweens never accumulate drift.
	local desiredPosition = clampAnchorPosition(pressStartAnchorPosition + totalDelta, isExpanded)
	tweenWindowPosition(desiredPosition, DRAG_TWEEN_INFO)
end

local function matchesReleaseInput(input)
	if activeInput == nil then
		return false
	end
	if activeInputType == Enum.UserInputType.MouseButton1 then
		return input.UserInputType == Enum.UserInputType.MouseButton1
	end
	return input.UserInputType == Enum.UserInputType.Touch and input == activeInput
end

-- Release decides between drag and tap.
local function finishPress(input)
	if not matchesReleaseInput(input) then
		return
	end

	local wasDragging = isDragging

	activeInput = nil
	activeInputType = nil
	isDragging = false
	setButtonPressed(false)

	if wasDragging then
		-- A drag never toggles the dropdown. Settle on the last clamped target.
		local settledPosition = clampAnchorPosition(anchorPosition, isExpanded)
		tweenWindowPosition(settledPosition, DRAG_TWEEN_INFO)
	else
		-- The pointer never crossed the drag threshold: it was a tap.
		setExpanded(not isExpanded)
	end
end

-- If Roblox loses window focus mid-press, cancel without toggling anything.
local function cancelInteraction()
	if activeInput == nil then
		return
	end

	local wasDragging = isDragging

	activeInput = nil
	activeInputType = nil
	isDragging = false
	setButtonPressed(false)

	if wasDragging then
		local settledPosition = clampAnchorPosition(anchorPosition, isExpanded)
		tweenWindowPosition(settledPosition, DRAG_TWEEN_INFO)
	end
end

-- Keep the dropdown inside the safe area when the viewport / safe area changes
-- (for example when a phone rotates between portrait and landscape).
local function handleViewportChange()
	if activeInput ~= nil then
		return
	end

	local size = getExpandedSize()
	window.Size = UDim2.fromOffset(size.X, size.Y)

	if isExpanded and panel.Visible then
		if panelSizeTween then
			panelSizeTween:Cancel()
			panelSizeTween = nil
		end
		panel.Size = UDim2.fromOffset(size.X, size.Y)
	end

	local goalPosition = clampAnchorPosition(anchorPosition, isExpanded)
	if (goalPosition - anchorPosition).Magnitude > 0.01 then
		tweenWindowPosition(goalPosition, VIEWPORT_TWEEN_INFO)
	end
end

--------------------------------------------------------------------------------
-- 10. Player list, dropdown rows and live sync
--------------------------------------------------------------------------------

local function isPlayerSelectable(player)
	return player ~= nil
		and player ~= LocalPlayer
		and not leavingPlayers[player]
		and player.Parent ~= nil
end

local function getPlayerList(excludePlayer)
	local list = {}
	local seenUserIds = {}

	-- Players:GetPlayers() is the authoritative live roster, so every player
	-- currently in the server is listed (deduplicated by UserId) except the
	-- LocalPlayer and anyone explicitly excluded.
	for _, player in ipairs(Players:GetPlayers()) do
		if
			isPlayerSelectable(player)
			and player ~= excludePlayer
			and not seenUserIds[player.UserId]
		then
			seenUserIds[player.UserId] = true
			table.insert(list, player)
		end
	end

	table.sort(list, function(a, b)
		local lowerA = string.lower(a.Name)
		local lowerB = string.lower(b.Name)
		if lowerA == lowerB then
			return a.UserId < b.UserId
		end
		return lowerA < lowerB
	end)

	return list
end

local function computeContentHeight(playerCount)
	if playerCount <= 0 then
		return ROW_HEIGHT + PANEL_BOTTOM_PADDING
	end
	return (playerCount * ROW_HEIGHT) + ((playerCount - 1) * ROW_GAP) + PANEL_BOTTOM_PADDING
end

local function computePanelHeight(playerCount)
	return math.min(HEADER_HEIGHT + computeContentHeight(playerCount), PANEL_MAX_HEIGHT)
end

local function updateSubheading()
	if isSpectating and currentTarget and isPlayerSelectable(currentTarget) then
		subheadingLabel.Text = "Watching " .. currentTarget.Name
	elseif #orderedPlayers == 0 then
		subheadingLabel.Text = "No other players online"
	else
		subheadingLabel.Text = string.format(
			"%d %s available",
			#orderedPlayers,
			#orderedPlayers == 1 and "player" or "players"
		)
	end
end

local function updateItemHighlights(snap)
	for player, item in pairs(playerItems) do
		item.highlight.setSelected(player == selectedPlayer, snap)
	end
end

local function updateEmptyState(playerCount)
	if playerCount > 0 then
		if emptyStateLabel then
			emptyStateLabel:Destroy()
			emptyStateLabel = nil
		end
		return
	end
	if emptyStateLabel and emptyStateLabel.Parent then
		return
	end
	emptyStateLabel = new("TextLabel", {
		Name = "EmptyState",
		LayoutOrder = 1,
		Size = UDim2.new(1, -16, 0, ROW_HEIGHT),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Text = "No other players online",
		Font = Enum.Font.Gotham,
		TextSize = 12,
		TextColor3 = C.muted,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Center,
		Active = false,
		ZIndex = 4,
	}, playerScroll)
end

local function createPlayerItem(player, order)
	local itemButton = new("TextButton", {
		Name = "Player_" .. tostring(player.UserId),
		LayoutOrder = order,
		Size = UDim2.new(1, -16, 0, ROW_HEIGHT),
		BackgroundColor3 = C.row,
		BackgroundTransparency = ROW_BACKGROUND_TRANSPARENCY,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		Active = true,
		ClipsDescendants = true,
		ZIndex = 3,
	}, playerScroll)

	local highlight = addRowHighlight(itemButton)
	addPressScale(itemButton, 0.985, 1)

	local avatar = new("ImageLabel", {
		Name = "Avatar",
		BackgroundColor3 = C.badge,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(5, 4),
		Size = UDim2.fromOffset(26, 26),
		Image = "",
		ScaleType = Enum.ScaleType.Fit,
		Active = false,
		ZIndex = 4,
	}, itemButton)
	addCorner(avatar, 8)
	setAvatarImage(avatar, player)

	local nameLabel = new("TextLabel", {
		Name = "Username",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(37, 0),
		Size = UDim2.new(1, -43, 1, 0),
		Text = player.Name,
		Font = Enum.Font.Gotham,
		TextSize = 13,
		TextColor3 = C.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Active = false,
		ZIndex = 4,
	}, itemButton)

	itemButton.Activated:Connect(function()
		if selectPlayerFromDropdown then
			selectPlayerFromDropdown(player)
		end
	end)

	playerItems[player] = {
		button = itemButton,
		highlight = highlight,
		avatar = avatar,
		nameLabel = nameLabel,
	}
	return playerItems[player]
end

-- Incremental sync: existing rows are kept and re-ordered, only joined players
-- get new rows and only departed players are removed. No flicker, no duplicates.
local function syncPlayerRows(players)
	local wanted = {}
	for _, player in ipairs(players) do
		wanted[player] = true
	end

	local removeList = {}
	for player in pairs(playerItems) do
		if not wanted[player] then
			table.insert(removeList, player)
		end
	end
	for _, player in ipairs(removeList) do
		local item = playerItems[player]
		playerItems[player] = nil
		if item and item.button then
			item.button:Destroy()
		end
	end

	for index, player in ipairs(players) do
		local item = playerItems[player]
		if item then
			item.button.LayoutOrder = index
			item.nameLabel.Text = player.Name
		else
			createPlayerItem(player, index)
		end
	end

	updateEmptyState(#players)

	-- Manual canvas size keeps rows scrollable in every environment while
	-- AutomaticCanvasSize (set on the ScrollingFrame) also tracks content height.
	playerScroll.CanvasSize = UDim2.new(0, 0, 0, computeContentHeight(#players))
	if #players == 0 then
		playerScroll.CanvasPosition = Vector2.new(0, 0)
	end
end

local function refreshPlayerList()
	local list = getPlayerList()
	orderedPlayers = list

	syncPlayerRows(list)
	expandedHeight = computePanelHeight(#list)
	refreshPanelSize(isExpanded)

	updateSubheading()
	updateItemHighlights(false)
end

--------------------------------------------------------------------------------
-- 11. Spectate status and overlay profile visuals
--------------------------------------------------------------------------------

local PROFILE_BASE_X = 58
local PROFILE_SLIDE_DISTANCE = 16
local PROFILE_FADE_ITEMS = {
	{ object = spectateAvatar, property = "ImageTransparency" },
	{ object = spectateName, property = "TextTransparency" },
	{ object = spectateStatus, property = "TextTransparency" },
	{ object = spectateStatusDot, property = "BackgroundTransparency" },
}

local function setSpectateStatus(text, color)
	currentStatusText = text
	currentStatusColor = color or C.accent
	spectateStatus.Text = currentStatusText
	spectateStatus.TextColor3 = currentStatusColor
	spectateStatusDot.BackgroundColor3 = currentStatusColor
end

local function applyProfileInfo(player)
	if not player then
		return
	end
	setAvatarImage(spectateAvatar, player)
	spectateName.Text = player.Name
	spectateStatus.Text = currentStatusText
	spectateStatus.TextColor3 = currentStatusColor
	spectateStatusDot.BackgroundColor3 = currentStatusColor
end

local function cancelProfileTweens()
	local tweens = profileTweens
	profileTweens = {}
	for _, tween in ipairs(tweens) do
		tween:Cancel()
	end
end

local function resetProfileVisuals()
	profileTransitionToken = profileTransitionToken + 1
	cancelProfileTweens()

	profileGroup.Position = UDim2.fromOffset(PROFILE_BASE_X, 0)
	for _, item in ipairs(PROFILE_FADE_ITEMS) do
		item.object[item.property] = 0
	end
	clearAvatarImage(spectateAvatar)
	spectateName.Text = ""
	setSpectateStatus("Spectating", C.accent)
end

local function cancelSpectatePanelTweens()
	local tweens = spectatePanelTweens
	spectatePanelTweens = {}
	for _, tween in ipairs(tweens) do
		tween:Cancel()
	end
end

local function showSpectatePanel()
	spectatePanelToken = spectatePanelToken + 1
	cancelSpectatePanelTweens()

	spectateVisible = true
	spectatePanel.Position = UDim2.new(0.5, 0, 1, SPECTATE_HIDDEN_Y)
	spectateScale.Scale = 0.92
	spectateGui.Enabled = true

	local info = TweenInfo.new(0.3, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	local positionTween = TweenService:Create(
		spectatePanel,
		info,
		{ Position = UDim2.new(0.5, 0, 1, SPECTATE_VISIBLE_Y) }
	)
	local scaleTween = TweenService:Create(spectateScale, info, { Scale = 1 })
	spectatePanelTweens = { positionTween, scaleTween }
	positionTween:Play()
	scaleTween:Play()
end

local function hideSpectatePanel()
	if not spectateVisible then
		return
	end

	spectateVisible = false
	spectatePanelToken = spectatePanelToken + 1
	local token = spectatePanelToken
	cancelSpectatePanelTweens()

	local info = TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	local positionTween = TweenService:Create(
		spectatePanel,
		info,
		{ Position = UDim2.new(0.5, 0, 1, SPECTATE_HIDDEN_Y) }
	)
	local scaleTween = TweenService:Create(spectateScale, info, { Scale = 0.9 })
	spectatePanelTweens = { positionTween, scaleTween }

	positionTween.Completed:Connect(function(state)
		if
			token == spectatePanelToken
			and not spectateVisible
			and state == Enum.PlaybackState.Completed
		then
			spectateGui.Enabled = false
		end
	end)
	positionTween:Play()
	scaleTween:Play()
end

-- Slide + cross-fade the profile block whenever the spectated player changes.
local function animateProfileSwitch(direction)
	profileTransitionToken = profileTransitionToken + 1
	local token = profileTransitionToken
	cancelProfileTweens()

	direction = direction or 1
	local outX = PROFILE_BASE_X - (PROFILE_SLIDE_DISTANCE * direction)
	local inX = PROFILE_BASE_X + (PROFILE_SLIDE_DISTANCE * direction)

	local outInfo = TweenInfo.new(0.09, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	for _, item in ipairs(PROFILE_FADE_ITEMS) do
		local tween = TweenService:Create(item.object, outInfo, { [item.property] = 1 })
		table.insert(profileTweens, tween)
		tween:Play()
	end

	local moveTween = TweenService:Create(
		profileGroup,
		outInfo,
		{ Position = UDim2.fromOffset(outX, 0) }
	)
	table.insert(profileTweens, moveTween)
	moveTween.Completed:Connect(function(state)
		if token ~= profileTransitionToken then
			return
		end
		if state ~= Enum.PlaybackState.Completed then
			return
		end
		if not isSpectating or not currentTarget then
			return
		end

		-- Always use currentTarget: rapid arrow taps should land on the latest pick.
		applyProfileInfo(currentTarget)
		profileGroup.Position = UDim2.fromOffset(inX, 0)
		profileTweens = {}

		local inInfo = TweenInfo.new(0.18, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
		for _, item in ipairs(PROFILE_FADE_ITEMS) do
			local tween = TweenService:Create(item.object, inInfo, { [item.property] = 0 })
			table.insert(profileTweens, tween)
			tween:Play()
		end

		local enterTween = TweenService:Create(
			profileGroup,
			inInfo,
			{ Position = UDim2.fromOffset(PROFILE_BASE_X, 0) }
		)
		table.insert(profileTweens, enterTween)
		enterTween.Completed:Connect(function()
			if token == profileTransitionToken then
				profileTweens = {}
			end
		end)
		enterTween:Play()
	end)
	moveTween:Play()
end

--------------------------------------------------------------------------------
-- 12. Camera and target lifecycle
--------------------------------------------------------------------------------

local function getLocalHumanoid()
	local character = LocalPlayer.Character
	if character then
		return character:FindFirstChildOfClass("Humanoid")
	end
	return nil
end

local function saveOriginalCamera()
	local camera = workspace.CurrentCamera
	if not camera then
		originalCamera = nil
		return
	end
	originalCamera = {
		type = camera.CameraType,
		subject = camera.CameraSubject,
		cframe = camera.CFrame,
	}
end

local function restoreOriginalCamera()
	local camera = workspace.CurrentCamera
	local saved = originalCamera
	originalCamera = nil

	if not camera then
		return
	end

	local restoreType = (saved and saved.type) or Enum.CameraType.Custom
	local restoreSubject = saved and saved.subject or nil

	-- The saved LocalPlayer humanoid may have been replaced by a respawn.
	-- IsDescendantOf(workspace) also catches old humanoids inside destroyed models.
	local subjectStillValid = false
	if restoreSubject then
		local ok, result = pcall(function()
			return restoreSubject:IsDescendantOf(workspace)
		end)
		subjectStillValid = ok and result
	end
	if not subjectStillValid then
		restoreSubject = getLocalHumanoid()
	end

	if restoreSubject then
		camera.CameraSubject = restoreSubject
	else
		pcall(function()
			camera.CameraSubject = nil
		end)
	end

	-- Switch camera type last so the saved Scriptable CFrame is applied after
	-- Roblox's default camera script stops controlling the camera.
	camera.CameraType = restoreType
	if restoreType == Enum.CameraType.Scriptable and saved and saved.cframe then
		camera.CFrame = saved.cframe
	end
end

local function disconnectTargetConnections()
	if targetCharacterConnection then
		targetCharacterConnection:Disconnect()
		targetCharacterConnection = nil
	end
	if targetHumanoidConnection then
		targetHumanoidConnection:Disconnect()
		targetHumanoidConnection = nil
	end
end

local function cleanupCurrentTarget()
	targetBindToken = targetBindToken + 1
	disconnectTargetConnections()
	currentTarget = nil
end

local function applyHumanoid(humanoid, token)
	if token ~= targetBindToken or not isSpectating or not currentTarget then
		return
	end

	if not humanoid or not humanoid:IsA("Humanoid") or not humanoid.Parent then
		setSpectateStatus("Character unavailable", C.warning)
		return
	end

	if targetHumanoidConnection then
		targetHumanoidConnection:Disconnect()
		targetHumanoidConnection = nil
	end

	targetHumanoidConnection = humanoid.Died:Connect(function()
		if token == targetBindToken and isSpectating and currentTarget then
			setSpectateStatus("Respawning...", C.warning)
		end
	end)

	local camera = workspace.CurrentCamera
	if camera then
		camera.CameraSubject = humanoid
		camera.CameraType = Enum.CameraType.Custom
		setSpectateStatus("Spectating", C.accent)
	else
		setSpectateStatus("Camera unavailable", C.warning)
	end
end

local function attachCharacter(character, token)
	if token ~= targetBindToken or not isSpectating or not currentTarget then
		return
	end

	if not character then
		setSpectateStatus("Waiting for character...", C.warning)
		return
	end

	-- Apply synchronously when the humanoid already exists so switching is instant.
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		applyHumanoid(humanoid, token)
		return
	end

	setSpectateStatus("Loading character...", C.warning)
	task.spawn(function()
		local ok, found = pcall(function()
			return character:WaitForChild("Humanoid", 8)
		end)
		if token ~= targetBindToken or not isSpectating or not currentTarget then
			return
		end
		if ok and found and found:IsA("Humanoid") then
			applyHumanoid(found, token)
		else
			setSpectateStatus("Character unavailable", C.warning)
		end
	end)
end

local function bindTarget(player)
	disconnectTargetConnections()
	targetBindToken = targetBindToken + 1
	local token = targetBindToken

	targetCharacterConnection = player.CharacterAdded:Connect(function(character)
		if player ~= currentTarget or not isSpectating then
			return
		end

		-- Invalidate any pending humanoid wait from the previous character.
		targetBindToken = targetBindToken + 1
		local newToken = targetBindToken
		if targetHumanoidConnection then
			targetHumanoidConnection:Disconnect()
			targetHumanoidConnection = nil
		end

		setSpectateStatus("Loading character...", C.warning)
		attachCharacter(character, newToken)
	end)

	local character = player.Character
	if character then
		attachCharacter(character, token)
	else
		setSpectateStatus("Waiting for character...", C.warning)
	end
end

--------------------------------------------------------------------------------
-- 13. Spectate actions, target switching and teleport
--------------------------------------------------------------------------------

switchSpectating = function(player, direction)
	if not isPlayerSelectable(player) then
		return
	end

	if not isSpectating then
		startSpectating(player)
		return
	end

	if player == currentTarget then
		return
	end

	selectedPlayer = player
	currentTarget = player
	setSpectateStatus("Spectating", C.accent)
	bindTarget(player)
	updateSubheading()
	updateItemHighlights(false)
	animateProfileSwitch(direction or 1)
end

startSpectating = function(player)
	if not isPlayerSelectable(player) then
		return
	end

	if isSpectating then
		if player ~= currentTarget then
			switchSpectating(player, 1)
		end
		return
	end

	saveOriginalCamera()
	isSpectating = true
	selectedPlayer = player
	currentTarget = player

	resetProfileVisuals()
	bindTarget(player)
	applyProfileInfo(player)
	updateSubheading()
	updateItemHighlights(false)
	showSpectatePanel()
end

stopSpectating = function()
	if not isSpectating then
		if selectedPlayer then
			selectedPlayer = nil
			updateSubheading()
			updateItemHighlights(false)
		end
		return
	end

	isSpectating = false
	selectedPlayer = nil
	cleanupCurrentTarget()
	restoreOriginalCamera()
	hideSpectatePanel()
	resetProfileVisuals()
	updateSubheading()
	updateItemHighlights(false)
end

handleTargetLeft = function(player)
	-- If the leaving player is not the active target, only clear a stale selection.
	if not isSpectating or currentTarget ~= player then
		if selectedPlayer == player then
			selectedPlayer = nil
			updateSubheading()
			updateItemHighlights(false)
		end
		return
	end

	-- PlayerRemoving already runs after Player list updates in most cases, but
	-- exclude the leaving player explicitly so we never re-select them.
	local available = getPlayerList(player)
	if #available == 0 then
		stopSpectating()
		return
	end

	-- Prefer the next player alphabetically, wrapping back to the first.
	local replacement = available[1]
	local leavingName = string.lower(player.Name)
	for _, candidate in ipairs(available) do
		if string.lower(candidate.Name) > leavingName then
			replacement = candidate
			break
		end
	end

	switchSpectating(replacement, 1)
end

selectPlayerFromDropdown = function(player)
	if activeInput or not isPlayerSelectable(player) then
		return
	end

	if not isSpectating then
		startSpectating(player)
	elseif player ~= currentTarget then
		switchSpectating(player, 1)
	end

	-- A dropdown closes after choosing a player: collapse back to the logo.
	setExpanded(false)
end

local function cycleTarget(step)
	if not isSpectating then
		return
	end

	-- Always rebuild from the live Player list: skips LocalPlayer, left players
	-- and anyone currently in the process of leaving.
	local available = getPlayerList()
	if #available == 0 then
		stopSpectating()
		return
	end

	local currentIndex = nil
	for index, player in ipairs(available) do
		if player == currentTarget then
			currentIndex = index
			break
		end
	end

	local nextIndex
	if currentIndex then
		nextIndex = ((currentIndex - 1 + step) % #available) + 1
	else
		nextIndex = (step > 0) and 1 or #available
	end

	local nextPlayer = available[nextIndex]
	if nextPlayer and nextPlayer ~= currentTarget then
		switchSpectating(nextPlayer, step)
	end
end

-- Teleport your own character to the spectated player's current position.
local function teleportToTarget()
	if not isSpectating or not currentTarget then
		return false
	end
	if not isPlayerSelectable(currentTarget) then
		setSpectateStatus("Teleport unavailable", C.warning)
		return false
	end

	local localCharacter = LocalPlayer.Character
	local targetCharacter = currentTarget.Character
	if not localCharacter or not targetCharacter then
		setSpectateStatus("Teleport unavailable", C.warning)
		return false
	end

	local targetRoot = targetCharacter:FindFirstChild("HumanoidRootPart")
		or targetCharacter:FindFirstChild("UpperTorso")
		or targetCharacter:FindFirstChild("Torso")
	if not targetRoot then
		setSpectateStatus("Teleport unavailable", C.warning)
		return false
	end

	local targetCFrame = targetRoot.CFrame
	if targetCFrame == nil then
		setSpectateStatus("Teleport unavailable", C.warning)
		return false
	end

	local moved = false
	if type(localCharacter.PivotTo) == "function" then
		moved = pcall(function()
			localCharacter:PivotTo(targetCFrame)
		end)
	end
	if not moved then
		local localRoot = localCharacter:FindFirstChild("HumanoidRootPart")
		if localRoot then
			moved = pcall(function()
				localRoot.CFrame = targetCFrame
			end)
		end
	end

	if not moved then
		setSpectateStatus("Teleport failed", C.warning)
		return false
	end

	teleportFeedbackToken = teleportFeedbackToken + 1
	local feedbackToken = teleportFeedbackToken
	setSpectateStatus("Teleported", C.accent)
	task.delay(1.2, function()
		if
			feedbackToken == teleportFeedbackToken
			and isSpectating
			and currentStatusText == "Teleported"
		then
			setSpectateStatus("Spectating", C.accent)
		end
	end)
	return true
end

--------------------------------------------------------------------------------
-- 14. Events and initialization
--------------------------------------------------------------------------------

local function bindViewportSignals()
	if viewportConnection then
		viewportConnection:Disconnect()
		viewportConnection = nil
	end
	local camera = workspace.CurrentCamera
	if camera then
		viewportConnection = camera:GetPropertyChangedSignal("ViewportSize"):Connect(handleViewportChange)
	end
end

-- The main logo button is the only press / drag origin.
mainButton.InputBegan:Connect(beginPress)
UserInputService.InputChanged:Connect(handleInputChanged)
UserInputService.InputEnded:Connect(finishPress)
UserInputService.WindowFocusReleased:Connect(cancelInteraction)

prevButton.Activated:Connect(function()
	if activeInput then
		return
	end
	cycleTarget(-1)
end)

nextButton.Activated:Connect(function()
	if activeInput then
		return
	end
	cycleTarget(1)
end)

teleportButton.Activated:Connect(function()
	if activeInput then
		return
	end
	teleportToTarget()
end)

closeButton.Activated:Connect(function()
	if activeInput then
		return
	end
	stopSpectating()
end)

-- Keep the dropdown synchronized with the server player list.
Players.PlayerAdded:Connect(function(player)
	leavingPlayers[player] = nil
	refreshPlayerList()
end)

Players.PlayerRemoving:Connect(function(player)
	leavingPlayers[player] = true
	handleTargetLeft(player)
	refreshPlayerList()
end)

-- Keep the dropdown inside the safe area on rotation / viewport changes.
mainGui:GetPropertyChangedSignal("AbsoluteSize"):Connect(handleViewportChange)

workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
	bindViewportSignals()
	handleViewportChange()

	-- If the game swaps cameras mid-spectate, re-apply the spectate camera.
	if isSpectating and currentTarget then
		local character = currentTarget.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local camera = workspace.CurrentCamera
		if humanoid and camera then
			camera.CameraSubject = humanoid
			camera.CameraType = Enum.CameraType.Custom
		end
	end
end)

-- Start collapsed with the spectator logo button at its initial position.
anchorPosition = clampAnchorPosition(INITIAL_POSITION, false)
window.Position = UDim2.fromOffset(anchorPosition.X, anchorPosition.Y)
window.Size = UDim2.fromOffset(PANEL_WIDTH, HEADER_HEIGHT + ROW_HEIGHT + PANEL_BOTTOM_PADDING)

refreshPlayerList()
bindViewportSignals()
