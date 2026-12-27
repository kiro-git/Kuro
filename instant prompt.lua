--!nocheck
-- Standalone Instant Prompt toggle button
-- Tap to toggle instant ProximityPrompts; drag to move the button.
-- Multi-touch safe: only the finger that started the touch controls the button.

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")

local LocalPlayer = Players.LocalPlayer
local playerGui = LocalPlayer:WaitForChild("PlayerGui")

local BUTTON_WIDTH = 184
local BUTTON_HEIGHT = 46
local SCREEN_MARGIN = 16
local TAP_THRESHOLD = 10
local FOLLOW_TIME = 0.08

local INACTIVE_COLOR = Color3.fromRGB(28, 30, 42)
local ACTIVE_COLOR = Color3.fromRGB(0, 170, 110)

--------------------------------------------------------------------------------
-- Button
--------------------------------------------------------------------------------

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "InstantPromptToggle"
screenGui.ResetOnSpawn = false
screenGui.IgnoreGuiInset = true
screenGui.DisplayOrder = 1000
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

if gethui then
	screenGui.Parent = gethui()
else
	screenGui.Parent = playerGui
end

local viewport = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
local initialX = math.max(SCREEN_MARGIN, viewport.X - BUTTON_WIDTH - SCREEN_MARGIN)
local initialY = math.max(SCREEN_MARGIN, viewport.Y - BUTTON_HEIGHT - SCREEN_MARGIN)

local button = Instance.new("TextButton")
button.Name = "InstantPromptButton"
button.Size = UDim2.fromOffset(BUTTON_WIDTH, BUTTON_HEIGHT)
button.Position = UDim2.fromOffset(initialX, initialY)
button.BackgroundColor3 = INACTIVE_COLOR
button.BorderSizePixel = 0
button.AutoButtonColor = false
button.Active = true
button.Text = "Instant Prompt: OFF"
button.TextColor3 = Color3.fromRGB(255, 255, 255)
button.TextSize = 16
button.Font = Enum.Font.GothamBold
button.ZIndex = 10
button.Parent = screenGui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 12)
corner.Parent = button

--------------------------------------------------------------------------------
-- Instant Prompt toggle
--------------------------------------------------------------------------------

local active = false
local originalHoldDurations = {}
local descendantConnection = nil
local colorTween = nil

local function updateButtonVisual()
	button.Text = active and "Instant Prompt: ON" or "Instant Prompt: OFF"

	if colorTween then
		colorTween:Cancel()
	end
	colorTween = TweenService:Create(
		button,
		TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ BackgroundColor3 = active and ACTIVE_COLOR or INACTIVE_COLOR }
	)
	colorTween:Play()
end

local function makePromptInstant(prompt)
	if originalHoldDurations[prompt] == nil then
		originalHoldDurations[prompt] = prompt.HoldDuration
	end
	prompt.HoldDuration = 0
end

local function setActive(state)
	active = state

	if active then
		for _, obj in ipairs(workspace:GetDescendants()) do
			if obj:IsA("ProximityPrompt") then
				makePromptInstant(obj)
			end
		end

		if not descendantConnection then
			descendantConnection = workspace.DescendantAdded:Connect(function(child)
				if active and child:IsA("ProximityPrompt") then
					makePromptInstant(child)
				end
			end)
		end
	else
		if descendantConnection then
			descendantConnection:Disconnect()
			descendantConnection = nil
		end

		for prompt, originalDuration in pairs(originalHoldDurations) do
			if prompt.Parent ~= nil then
				prompt.HoldDuration = originalDuration
			end
		end
		table.clear(originalHoldDurations)
	end

	updateButtonVisual()
end

--------------------------------------------------------------------------------
-- Dragging (single active pointer, tweened follow)
--------------------------------------------------------------------------------

local activeInput = nil
local activeChangedConnection = nil
local dragStartInputPosition = nil
local dragStartButtonPosition = nil
local isDragging = false
local moveTween = nil

local function clampButtonPosition(x, y)
	local currentViewport = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
	local maxX = math.max(SCREEN_MARGIN, currentViewport.X - BUTTON_WIDTH - SCREEN_MARGIN)
	local maxY = math.max(SCREEN_MARGIN, currentViewport.Y - BUTTON_HEIGHT - SCREEN_MARGIN)
	return math.clamp(x, SCREEN_MARGIN, maxX), math.clamp(y, SCREEN_MARGIN, maxY)
end

local function tweenButtonTo(targetPosition)
	if moveTween then
		moveTween:Cancel()
		moveTween = nil
	end

	local tween = TweenService:Create(
		button,
		TweenInfo.new(FOLLOW_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Position = targetPosition }
	)
	moveTween = tween
	tween.Completed:Connect(function()
		if moveTween == tween then
			moveTween = nil
		end
	end)
	tween:Play()
end

local function onActiveInputChanged()
	local input = activeInput
	if not input then return end

	local state = input.UserInputState

	if state == Enum.UserInputState.Change then
		local delta = input.Position - dragStartInputPosition
		if not isDragging and delta.Magnitude > TAP_THRESHOLD then
			isDragging = true
		end

		if isDragging then
			local targetX = dragStartButtonPosition.X.Offset + delta.X
			local targetY = dragStartButtonPosition.Y.Offset + delta.Y
			local clampedX, clampedY = clampButtonPosition(targetX, targetY)
			tweenButtonTo(UDim2.fromOffset(clampedX, clampedY))
		end
	elseif state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
		local wasDragging = isDragging
		local endPosition = input.Position

		activeInput = nil
		isDragging = false

		if activeChangedConnection then
			activeChangedConnection:Disconnect()
			activeChangedConnection = nil
		end

		if wasDragging then
			if state == Enum.UserInputState.End then
				local delta = endPosition - dragStartInputPosition
				local targetX = dragStartButtonPosition.X.Offset + delta.X
				local targetY = dragStartButtonPosition.Y.Offset + delta.Y
				local clampedX, clampedY = clampButtonPosition(targetX, targetY)
				tweenButtonTo(UDim2.fromOffset(clampedX, clampedY))
			end
		elseif state == Enum.UserInputState.End then
			setActive(not active)
		end
	end
end

button.InputBegan:Connect(function(input)
	if activeInput then return end

	local inputType = input.UserInputType
	if inputType ~= Enum.UserInputType.Touch and inputType ~= Enum.UserInputType.MouseButton1 then
		return
	end

	if moveTween then
		moveTween:Cancel()
		moveTween = nil
	end

	activeInput = input
	dragStartInputPosition = input.Position
	dragStartButtonPosition = button.Position
	isDragging = false

	activeChangedConnection = input.Changed:Connect(onActiveInputChanged)
end)

if workspace.CurrentCamera then
	workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
		if activeInput then return end
		local x, y = clampButtonPosition(button.Position.X.Offset, button.Position.Y.Offset)
		button.Position = UDim2.fromOffset(x, y)
	end)
end

updateButtonVisual()
