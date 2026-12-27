--[[
	Rizz Trip Hub — recreation using the reference gravity mechanic
	----------------------------------------------------------------
	Based on the deobfuscated reference script (original credits:
	@botreal1 on TikTok).

	The reference gravity code this is built around:

	    workspace.Gravity = 0
	    while flag and humanoid do
	        humanoid:ChangeState(Enum.HumanoidStateType.Ragdoll)
	        task.wait(0.1)
	    end

	How it works:
	  * Toggle ON  -> workspace.Gravity = 0 on your client, then the
	    humanoid is forced into the "Ragdoll" state every 0.1 seconds.
	    Because you only drop gravity locally and ragdoll your own
	    character, the server accepts your client-simulated position /
	    state, so other players see you ragdolling and drifting.
	  * Toggle OFF -> restores the original workspace gravity and lets
	    the humanoid get back up.
	  * Respawning resets the toggle and restores gravity, exactly like
	    the reference does.

	Usage: execute with a client script executor. RightShift (or the
	minimize / floating RZ button) shows and hides the panel.
--]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer

local CoreGui = nil
pcall(function()
	CoreGui = game:GetService("CoreGui")
end)

local function getContainer()
	if type(gethui) == "function" then
		local ok, hui = pcall(gethui)
		if ok and hui then
			return hui
		end
	end
	if CoreGui then
		return CoreGui
	end
	return LocalPlayer:WaitForChild("PlayerGui")
end

local env = (type(getgenv) == "function" and getgenv()) or _G

-- If the script is re-executed, clean up the previous run first so its
-- ragdoll loop and modified gravity do not stick around.
if type(env.RizzTripCleanup) == "function" then
	pcall(env.RizzTripCleanup)
end

-- Remember the game's real gravity across re-executions.
local originalGravity = env.RizzTripOriginalGravity
if type(originalGravity) ~= "number" then
	originalGravity = Workspace.Gravity
	env.RizzTripOriginalGravity = originalGravity
end

--------------------------------------------------------------------------------
-- State
--------------------------------------------------------------------------------

local state = {
	enabled = false, -- toggle flag (like "flag" in the reference)
	character = nil,
	humanoid = nil,
}

local updateUI = function() end -- replaced once the GUI exists

-- Stop everything and restore the game to normal. Also used as the cleanup
-- hook if this script gets executed again.
local function shutdown()
	state.enabled = false
	Workspace.Gravity = originalGravity
	local hum = state.humanoid
	if hum and hum.Parent then
		pcall(function()
			hum:ChangeState(Enum.HumanoidStateType.GettingUp)
		end)
	end
	local gui = (CoreGui and CoreGui:FindFirstChild("RizzTripHub")) or LocalPlayer:FindFirstChild("RizzTripHub")
	if gui then
		pcall(function()
			gui:Destroy()
		end)
	end
end
env.RizzTripCleanup = shutdown

--------------------------------------------------------------------------------
-- Gravity / ragdoll (the reference mechanic)
--------------------------------------------------------------------------------

-- Forced into the humanoid every 0.1s while the toggle is on, matching:
--   while flag and humanoid do
--       humanoid:ChangeState(Enum.HumanoidStateType.Ragdoll)
--       task.wait(0.1)
--   end
local function ragdollLoop()
	while state.enabled do
		local hum = state.humanoid
		local char = state.character
		if hum and hum.Parent and char and char.Parent then
			pcall(function()
				hum:ChangeState(Enum.HumanoidStateType.Ragdoll)
			end)
		end
		task.wait(0.1)
	end
end

local function setEnabled(on)
	on = on and true or false
	if state.enabled == on then
		return
	end

	if on then
		state.enabled = true
		-- Local-only change: the server's gravity and other players'
		-- gravity are untouched, but our own character simulates weightless.
		Workspace.Gravity = 0
		task.spawn(ragdollLoop)
	else
		state.enabled = false
		Workspace.Gravity = originalGravity
		local hum = state.humanoid
		if hum and hum.Parent then
			pcall(function()
				hum:ChangeState(Enum.HumanoidStateType.GettingUp)
			end)
		end
	end

	updateUI()
end

--------------------------------------------------------------------------------
-- Character binding (respawn = reset toggle + restore gravity, like reference)
--------------------------------------------------------------------------------

local function bindCharacter(character)
	if not character then
		return
	end

	if state.enabled then
		-- Reference behavior: on respawn, flag = false and gravity restored.
		state.enabled = false
		Workspace.Gravity = originalGravity
		updateUI()
	end

	state.character = character
	state.humanoid = nil

	local hum = character:WaitForChild("Humanoid", 10)
	if not hum or state.character ~= character then
		return
	end

	state.humanoid = hum
end

--------------------------------------------------------------------------------
-- GUI
--------------------------------------------------------------------------------

local gui = Instance.new("ScreenGui")
gui.Name = "RizzTripHub"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.IgnoreGuiInset = true
gui.Parent = getContainer()

local panel = Instance.new("Frame")
panel.Name = "Panel"
panel.Size = UDim2.fromOffset(280, 206)
panel.Position = UDim2.new(0, 24, 0, 24)
panel.BackgroundColor3 = Color3.fromRGB(17, 17, 23)
panel.BorderSizePixel = 0
panel.Active = true
panel.Parent = gui

local panelCorner = Instance.new("UICorner")
panelCorner.CornerRadius = UDim.new(0, 12)
panelCorner.Parent = panel

local panelStroke = Instance.new("UIStroke")
panelStroke.Color = Color3.fromRGB(80, 80, 110)
panelStroke.Thickness = 1
panelStroke.Transparency = 0.35
panelStroke.Parent = panel

-- Header (drag handle)
local header = Instance.new("Frame")
header.Name = "Header"
header.Size = UDim2.new(1, 0, 0, 40)
header.BackgroundTransparency = 1
header.Parent = panel

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -56, 1, 0)
title.Position = UDim2.new(0, 14, 0, 0)
title.BackgroundTransparency = 1
title.Font = Enum.Font.GothamBold
title.Text = "Rizz Trip Hub"
title.TextSize = 16
title.TextColor3 = Color3.fromRGB(238, 236, 255)
title.TextXAlignment = Enum.TextXAlignment.Left
title.Parent = header

local minimizeButton = Instance.new("TextButton")
minimizeButton.Name = "Minimize"
minimizeButton.Size = UDim2.fromOffset(28, 28)
minimizeButton.Position = UDim2.new(1, -38, 0.5, -14)
minimizeButton.BackgroundColor3 = Color3.fromRGB(38, 38, 52)
minimizeButton.BorderSizePixel = 0
minimizeButton.AutoButtonColor = true
minimizeButton.Font = Enum.Font.GothamBold
minimizeButton.Text = "-"
minimizeButton.TextSize = 18
minimizeButton.TextColor3 = Color3.fromRGB(215, 212, 240)
minimizeButton.Parent = header

local minimizeCorner = Instance.new("UICorner")
minimizeCorner.CornerRadius = UDim.new(0, 8)
minimizeCorner.Parent = minimizeButton

-- Panel dragging (mouse + touch). Ignore drags that start on the minimize button.
local dragging = false
local dragStart = nil
local startPos = nil

header.InputBegan:Connect(function(input)
	if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
		return
	end
	local btnPos = minimizeButton.AbsolutePosition
	local btnSize = minimizeButton.AbsoluteSize
	if input.Position.X >= btnPos.X and input.Position.X <= btnPos.X + btnSize.X
		and input.Position.Y >= btnPos.Y and input.Position.Y <= btnPos.Y + btnSize.Y then
		return
	end
	dragging = true
	dragStart = input.Position
	startPos = panel.Position
	input.Changed:Connect(function()
		if input.UserInputState == Enum.UserInputState.End then
			dragging = false
		end
	end)
end)

UserInputService.InputChanged:Connect(function(input)
	if not dragging or not dragStart then
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
		local delta = input.Position - dragStart
		panel.Position = UDim2.new(
			startPos.X.Scale,
			startPos.X.Offset + delta.X,
			startPos.Y.Scale,
			startPos.Y.Offset + delta.Y
		)
	end
end)

-- Main toggle row (pill switch)
local toggleRow = Instance.new("Frame")
toggleRow.Name = "ZeroGravityToggle"
toggleRow.Size = UDim2.new(1, -28, 0, 40)
toggleRow.Position = UDim2.new(0, 14, 0, 44)
toggleRow.BackgroundColor3 = Color3.fromRGB(28, 28, 38)
toggleRow.BorderSizePixel = 0
toggleRow.Parent = panel

local toggleRowCorner = Instance.new("UICorner")
toggleRowCorner.CornerRadius = UDim.new(0, 8)
toggleRowCorner.Parent = toggleRow

local toggleLabel = Instance.new("TextLabel")
toggleLabel.Size = UDim2.new(1, -62, 1, 0)
toggleLabel.Position = UDim2.new(0, 12, 0, 0)
toggleLabel.BackgroundTransparency = 1
toggleLabel.Font = Enum.Font.GothamMedium
toggleLabel.Text = "Zero-Gravity Ragdoll"
toggleLabel.TextSize = 13
toggleLabel.TextColor3 = Color3.fromRGB(226, 224, 242)
toggleLabel.TextXAlignment = Enum.TextXAlignment.Left
toggleLabel.Parent = toggleRow

local pill = Instance.new("Frame")
pill.Size = UDim2.fromOffset(40, 22)
pill.Position = UDim2.new(1, -50, 0.5, -11)
pill.BackgroundColor3 = Color3.fromRGB(55, 55, 70)
pill.BorderSizePixel = 0
pill.Parent = toggleRow

local pillCorner = Instance.new("UICorner")
pillCorner.CornerRadius = UDim.new(1, 0)
pillCorner.Parent = pill

local knob = Instance.new("Frame")
knob.Size = UDim2.fromOffset(16, 16)
knob.Position = UDim2.new(0, 3, 0.5, -8)
knob.BackgroundColor3 = Color3.fromRGB(200, 200, 215)
knob.BorderSizePixel = 0
knob.Parent = pill

local knobCorner = Instance.new("UICorner")
knobCorner.CornerRadius = UDim.new(1, 0)
knobCorner.Parent = knob

local toggleClick = Instance.new("TextButton")
toggleClick.Size = UDim2.new(1, 0, 1, 0)
toggleClick.BackgroundTransparency = 1
toggleClick.Text = ""
toggleClick.Parent = toggleRow

toggleClick.Activated:Connect(function()
	setEnabled(not state.enabled)
end)

-- Status box
local statusLabel = Instance.new("TextLabel")
statusLabel.Name = "Status"
statusLabel.Size = UDim2.new(1, -28, 0, 50)
statusLabel.Position = UDim2.new(0, 14, 0, 92)
statusLabel.BackgroundColor3 = Color3.fromRGB(24, 24, 34)
statusLabel.BorderSizePixel = 0
statusLabel.Font = Enum.Font.GothamMedium
statusLabel.TextSize = 12
statusLabel.TextWrapped = true
statusLabel.TextXAlignment = Enum.TextXAlignment.Center
statusLabel.TextYAlignment = Enum.TextYAlignment.Center
statusLabel.TextColor3 = Color3.fromRGB(150, 150, 170)
statusLabel.Text = "OFF"
statusLabel.Parent = panel

local statusCorner = Instance.new("UICorner")
statusCorner.CornerRadius = UDim.new(0, 8)
statusCorner.Parent = statusLabel

-- Credit + hint
local hintLabel = Instance.new("TextLabel")
hintLabel.Size = UDim2.new(1, -28, 0, 44)
hintLabel.Position = UDim2.new(0, 14, 0, 150)
hintLabel.BackgroundTransparency = 1
hintLabel.Font = Enum.Font.Gotham
hintLabel.TextSize = 11
hintLabel.TextColor3 = Color3.fromRGB(110, 110, 135)
hintLabel.TextWrapped = true
hintLabel.Text = "Gravity mechanic from @botreal1 on TikTok\nRightShift — show / hide panel"
hintLabel.Parent = panel

updateUI = function()
	if state.enabled then
		pill.BackgroundColor3 = Color3.fromRGB(125, 90, 255)
		knob.Position = UDim2.new(1, -19, 0.5, -8)
		knob.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
		statusLabel.Text = "ON — gravity = 0\nRagdoll forced every 0.1s"
		statusLabel.TextColor3 = Color3.fromRGB(190, 165, 255)
	else
		pill.BackgroundColor3 = Color3.fromRGB(55, 55, 70)
		knob.Position = UDim2.new(0, 3, 0.5, -8)
		knob.BackgroundColor3 = Color3.fromRGB(200, 200, 215)
		statusLabel.Text = "OFF — gravity = " .. tostring(originalGravity)
		statusLabel.TextColor3 = Color3.fromRGB(150, 150, 170)
	end
end

-- Floating reopen button, shown while the panel is minimized
local floatButton = Instance.new("TextButton")
floatButton.Name = "Reopen"
floatButton.Size = UDim2.fromOffset(44, 44)
floatButton.Position = UDim2.new(1, -68, 0, 64)
floatButton.BackgroundColor3 = Color3.fromRGB(125, 90, 255)
floatButton.BorderSizePixel = 0
floatButton.AutoButtonColor = true
floatButton.Font = Enum.Font.GothamBold
floatButton.Text = "RZ"
floatButton.TextSize = 13
floatButton.TextColor3 = Color3.fromRGB(255, 255, 255)
floatButton.Visible = false
floatButton.Parent = gui

local floatCorner = Instance.new("UICorner")
floatCorner.CornerRadius = UDim.new(1, 0)
floatCorner.Parent = floatButton

local panelVisible = true

local function setPanelVisible(visible)
	panelVisible = visible
	panel.Visible = visible
	floatButton.Visible = not visible
end

minimizeButton.Activated:Connect(function()
	setPanelVisible(false)
end)

floatButton.Activated:Connect(function()
	setPanelVisible(true)
end)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.RightShift then
		setPanelVisible(not panelVisible)
	end
end)

--------------------------------------------------------------------------------
-- Start
--------------------------------------------------------------------------------

LocalPlayer.CharacterAdded:Connect(function(character)
	task.wait(0.1)
	bindCharacter(character)
end)

if LocalPlayer.Character then
	task.spawn(bindCharacter, LocalPlayer.Character)
else
	task.spawn(function()
		bindCharacter(LocalPlayer.CharacterAdded:Wait())
	end)
end

updateUI()
