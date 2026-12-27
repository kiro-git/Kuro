--!nocheck
--[[
	Kuro Merged — Rayfield Gen2
	Merged from:
	  - KiroWUi.lua         (WindUI)
	  - Rayfield Kuro.lua   (Rayfield Gen1)
	  - KuroWindui.lua      (WindUI)
	Original author: Kiro (github.com/kiro-git/Kuro)

	One window, all features. Loader: https://sirius.menu/gen2
	Tabs: Server | Local Player | Players | Camera | Utilities | Scripts | Gui | Grow a Garden

	Changelog vs previous merge
	  + Removed the Kuro startup loading screen for instant UI loading.
	  + Removed the WalkSpeed lock toggle; WalkSpeed is automatically kept at 50
	    and restored after respawns or whenever the game resets it.
	  + JumpPower lock defaults off and only applies when enabled; fresh flags
	    prevent old saved lock states from affecting movement.
	  + Goto is now unlocked without a password.
	  + Added "Instant Prompt" toggle in Utilities to set ProximityPrompt HoldDuration to 0.
	  + Floating position buttons: toggle shows two draggable square buttons (SAVE / TP),
	    second toggle locks them in place so they cannot be dragged.
	  + Outline rewritten from scratch (it was hardcoded, not a loadstring):
	    - Toggle "Outline Players"    + Color picker "Outline Color"
	    - Toggle "Inside Outline"     + Color picker "Inside Color"
	  + Separated character features into dedicated "Local Player" and "Players" tabs.
--]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local TeleportService = game:GetService("TeleportService")
local MarketplaceService = game:GetService("MarketplaceService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Lighting = game:GetService("Lighting")
local TweenService = game:GetService("TweenService")

local LocalPlayer = Players.LocalPlayer
local playerGui = LocalPlayer:WaitForChild("PlayerGui")
playerGui.ScreenOrientation = Enum.ScreenOrientation.LandscapeSensor

local GrowGame = 126884695634066

-- Hour-based greeting (from KuroWindui)
local hour = tonumber(os.date("%H"))
local Greeting = "Hello"
if hour >= 6 and hour < 12 then
	Greeting = "Ohayou gozaimasu, ojou-sama"
elseif hour >= 12 and hour < 18 then
	Greeting = "☀️Konnichiwa, ojou-sama☀️"
elseif hour >= 18 and hour < 22 then
	Greeting = "Konbanwa, ojou-sama"
else
	Greeting = "Oyasumi nasai, ojou-sama"
end

--------------------------------------------------------------------------------
-- Rayfield Gen2 Window
--------------------------------------------------------------------------------

local Rayfield = loadstring(game:HttpGet("https://sirius.menu/gen2"))()

local window = Rayfield:CreateWindow({
	name = "Kuro",
	subtitle = Greeting,
	sidebarLayout = true,
	configuration = {
		autoSave = true,
		autoLoad = true,
		fileName = "KuroMerged",
		customFolder = "Kuro",
	},
})

local function Notify(title, context, duration)
	window:Notify({ title = title, content = context, duration = duration })
end

--------------------------------------------------------------------------------
-- Shared helpers
--------------------------------------------------------------------------------

local function getPlr(name)
	local found = {}
	local searchLower = string.lower(name)
	for _, plr in ipairs(Players:GetPlayers()) do
		local userLower = string.lower(plr.Name)
		local displayLower = plr.DisplayName and string.lower(plr.DisplayName)
		if string.find(userLower, searchLower, 1, true)
			or (displayLower and string.find(displayLower, searchLower, 1, true)) then
			table.insert(found, plr)
		end
	end
	return found
end

--------------------------------------------------------------------------------
-- Tab 1: Server
--------------------------------------------------------------------------------

local ServerTab = window:CreateTab({ name = "Server" })

local JID = nil

ServerTab:CreateInput({
	name = "Join Jobid",
	value = "",
	placeholder = "Input Jobid...",
	flag = "JoinJobId",
	callback = function(JobId)
		JID = JobId
	end,
})

ServerTab:CreateButton({
	name = "Join Id",
	callback = function()
		if not JID or JID == "" then
			warn("No JobId | Input JobId first")
			return
		end
		TeleportService:TeleportToPlaceInstance(game.PlaceId, JID, LocalPlayer)
	end,
})

local LTT = ServerTab:CreateText({ name = "Local Time", text = "--:--:--" })
local UTT = ServerTab:CreateText({ name = "Utc Time", text = "World Time" })
local PlayerCount = ServerTab:CreateText({ name = "Players", text = "Players in the server" })
local CJobId = ServerTab:CreateText({ name = "Current JobId", text = "--" })

local CopyJob = ServerTab:CreateButton({
	name = "Copy JobId",
	callback = function()
		if setclipboard then
			setclipboard(game.JobId)
			Notify("Copied JobId", tostring(game.JobId), 2)
			CopyJob:SetName("Copied")
			task.wait(1)
			CopyJob:SetName("Copy JobId")
		else
			Notify("Error", "Cannot copy", 2)
			warn("setclipboard not supported")
		end
	end,
})

task.spawn(function()
	while task.wait(0.5) do
		if window.unloaded then break end
		LTT:SetTitle("Local Time | " .. os.date("%I:%M:%S %p"))
		UTT:SetTitle("Utc Time | " .. os.date("!%I:%M:%S %p"))
	end
end)

local function updatePlayerCount()
	PlayerCount:SetTitle("Players in server | " .. #Players:GetPlayers())
end
Players.PlayerAdded:Connect(updatePlayerCount)
Players.PlayerRemoving:Connect(updatePlayerCount)
updatePlayerCount()

task.spawn(function()
	while task.wait(1) do
		if window.unloaded then break end
		CJobId:SetTitle("Current JobId | " .. tostring(game.JobId))
	end
end)

--------------------------------------------------------------------------------
-- Tab 2: Local Player (Your Character)
--------------------------------------------------------------------------------

local LocalPlayerTab = window:CreateTab({ name = "Local Player" })

-- Position trackers
local PosLabel = LocalPlayerTab:CreateText({ text = "Position: --, --, --" })
local SavedStatus = LocalPlayerTab:CreateText({ text = "No position saved yet." })
local lastPos = nil

task.spawn(function()
	while task.wait(0.1) do
		if window.unloaded then break end
		local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		if hrp then
			PosLabel:Set(string.format("Position: %.2f, %.2f, %.2f", hrp.Position.X, hrp.Position.Y, hrp.Position.Z))
		else
			PosLabel:Set("Position: --, --, --")
		end
	end
end)

LocalPlayerTab:CreateButton({
	name = "Set Position",
	callback = function()
		local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		if hrp then
			lastPos = hrp.CFrame
			SavedStatus:Set(string.format("Saved Position: X=%.2f, Y=%.2f, Z=%.2f",
				lastPos.Position.X, lastPos.Position.Y, lastPos.Position.Z))
		else
			SavedStatus:Set("Could not find HumanoidRootPart.")
		end
	end,
})

LocalPlayerTab:CreateButton({
	name = "Teleport to Saved Position",
	callback = function()
		if not lastPos then
			SavedStatus:Set("No position saved yet.")
			return
		end
		local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		if hrp then
			hrp.CFrame = lastPos + Vector3.new(0, 1, 0)
			SavedStatus:Set(string.format("Teleported to: X=%.2f, Y=%.2f, Z=%.2f",
				lastPos.Position.X, lastPos.Position.Y, lastPos.Position.Z))
		else
			SavedStatus:Set("Could not find HumanoidRootPart.")
		end
	end,
})

LocalPlayerTab:CreateButton({
	name = "Copy Position",
	callback = function()
		local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		if hrp and setclipboard then
			setclipboard(tostring(hrp.CFrame))
			print("Copied", tostring(hrp.CFrame))
		end
	end,
})

-- Gravity Slider
LocalPlayerTab:CreateSlider({
	name = "Gravity",
	range = { 0, 300 },
	increment = 5,
	value = workspace.Gravity,
	flag = "GravitySlider",
	callback = function(value)
		workspace.Gravity = value
	end,
})

--------------------------------------------------------------------------------
-- Named Waypoints System (Local Player)
--------------------------------------------------------------------------------
local savedWaypoints = {}
local selectedWaypointName = ""
local waypointNameInput = ""

local waypointDropdown = LocalPlayerTab:CreateDropdown({
	name = "Saved Waypoints",
	options = { "No Waypoints Saved" },
	currentOption = "No Waypoints Saved",
	flag = "SavedWaypointsDropdown",
	callback = function(option)
		selectedWaypointName = option
	end,
})

LocalPlayerTab:CreateInput({
	name = "Waypoint Name",
	value = "",
	placeholder = "Enter waypoint name...",
	flag = "WaypointNameInput",
	callback = function(text)
		waypointNameInput = text
	end,
})

LocalPlayerTab:CreateButton({
	name = "Save Waypoint",
	callback = function()
		if not waypointNameInput or waypointNameInput == "" then
			Notify("Waypoint", "Enter a name for the waypoint first", 2)
			return
		end
		local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		if not hrp then
			Notify("Waypoint", "HumanoidRootPart not found", 2)
			return
		end
		savedWaypoints[waypointNameInput] = hrp.CFrame
		local options = {}
		for name, _ in pairs(savedWaypoints) do
			table.insert(options, name)
		end
		waypointDropdown:Refresh(options)
		Notify("Waypoint Saved", "Saved waypoint: " .. waypointNameInput, 2)
	end,
})

LocalPlayerTab:CreateButton({
	name = "Teleport to Waypoint",
	callback = function()
		if not selectedWaypointName or selectedWaypointName == "" or selectedWaypointName == "No Waypoints Saved" or not savedWaypoints[selectedWaypointName] then
			Notify("Waypoint", "Select a valid saved waypoint", 2)
			return
		end
		local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		if hrp then
			hrp.CFrame = savedWaypoints[selectedWaypointName] + Vector3.new(0, 2, 0)
			Notify("Teleported", "Teleported to " .. selectedWaypointName, 2)
		end
	end,
})

--------------------------------------------------------------------------------
-- Floating position buttons
--------------------------------------------------------------------------------
local floatingEnabled = false
local floatingLocked = false
local floatingGui = nil
local saveBtn = nil
local teleportBtn = nil

local draggingButton = nil
local draggingMoved = false
local dragStart = nil
local startPos = nil
local dragAction = nil

local function saveCurrentPosition()
	local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
	if hrp then
		lastPos = hrp.CFrame
		SavedStatus:Set(string.format("Saved Position: X=%.2f, Y=%.2f, Z=%.2f",
			lastPos.Position.X, lastPos.Position.Y, lastPos.Position.Z))
		Notify("Position Saved", "Current position stored", 1.5)
	else
		Notify("Save Failed", "Could not find HumanoidRootPart", 1.5)
	end
end

local function teleportToLastPosition()
	if not lastPos then
		SavedStatus:Set("No position saved yet.")
		Notify("No Position", "No position saved yet", 1.5)
		return
	end
	local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
	if hrp then
		hrp.CFrame = lastPos + Vector3.new(0, 1, 0)
		SavedStatus:Set(string.format("Teleported to: X=%.2f, Y=%.2f, Z=%.2f",
			lastPos.Position.X, lastPos.Position.Y, lastPos.Position.Z))
		Notify("Teleported", "Teleported to saved position", 1.5)
	else
		Notify("Teleport Failed", "Could not find HumanoidRootPart", 1.5)
	end
end

local function makeDraggable(button, action)
	button.InputBegan:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.MouseButton1
			and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		if floatingLocked then
			action()
			return
		end
		draggingButton = button
		draggingMoved = false
		dragStart = input.Position
		startPos = button.Position
		dragAction = action
	end)
end

UserInputService.InputChanged:Connect(function(input)
	if not draggingButton then return end
	if floatingLocked then
		draggingButton = nil
		dragAction = nil
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseMovement
		or input.UserInputType == Enum.UserInputType.Touch then
		local delta = input.Position - dragStart
		if math.abs(delta.X) > 4 or math.abs(delta.Y) > 4 then
			draggingMoved = true
		end
		draggingButton.Position = UDim2.new(
			startPos.X.Scale, startPos.X.Offset + delta.X,
			startPos.Y.Scale, startPos.Y.Offset + delta.Y
		)
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if not draggingButton then return end
	if input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch then
		local action = dragAction
		local moved = draggingMoved
		draggingButton = nil
		draggingMoved = false
		dragAction = nil
		if not moved and action then
			action()
		end
	end
end)

local function makeSquareButton(name, text, position)
	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.Size = UDim2.new(0, 55, 0, 55)
	btn.Position = position
	btn.BackgroundColor3 = Color3.fromRGB(45, 45, 60)
	btn.BackgroundTransparency = 0.15
	btn.Text = text
	btn.TextColor3 = Color3.fromRGB(255, 255, 255)
	btn.TextSize = 14
	btn.Font = Enum.Font.GothamBold
	btn.AutoButtonColor = false
	btn.Parent = floatingGui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = btn
	return btn
end

local function createFloatingButtons()
	if floatingGui then return end
	floatingGui = Instance.new("ScreenGui")
	floatingGui.Name = "KuroFloatingButtons"
	floatingGui.ResetOnSpawn = false
	floatingGui.IgnoreGuiInset = true
	floatingGui.DisplayOrder = 999
	floatingGui.Parent = playerGui

	saveBtn = makeSquareButton("SavePosition", "SAVE", UDim2.new(0.5, -120, 0.7, 0))
	teleportBtn = makeSquareButton("TeleportPosition", "TP", UDim2.new(0.5, 65, 0.7, 0))

	makeDraggable(saveBtn, saveCurrentPosition)
	makeDraggable(teleportBtn, teleportToLastPosition)
end

local function destroyFloatingButtons()
	if floatingGui then
		floatingGui:Destroy()
		floatingGui = nil
		saveBtn = nil
		teleportBtn = nil
		draggingButton = nil
		dragAction = nil
		draggingMoved = false
	end
end

LocalPlayerTab:CreateToggle({
	name = "Floating Position Buttons",
	value = false,
	flag = "FloatingButtons",
	callback = function(state)
		floatingEnabled = state
		if state then
			createFloatingButtons()
		else
			destroyFloatingButtons()
		end
	end,
})

LocalPlayerTab:CreateToggle({
	name = "Lock Floating Buttons",
	value = false,
	flag = "FloatingButtonsLocked",
	callback = function(state)
		floatingLocked = state
		if state then
			Notify("Floating Buttons", "Locked in place", 1.5)
		else
			Notify("Floating Buttons", "Unlocked (draggable)", 1.5)
		end
	end,
})

-- WalkSpeed / JumpPower (automatic WalkSpeed, opt-in JumpPower lock)
local function getLocalHumanoid()
	local char = LocalPlayer.Character
	return char and char:FindFirstChildOfClass("Humanoid")
end

local initialHumanoid = getLocalHumanoid()
local currentWalkSpeed = 50
local currentJumpPower = initialHumanoid and math.clamp(initialHumanoid.JumpPower, 0, 150) or 50
local lockJumpPower = false

if initialHumanoid then
	initialHumanoid.WalkSpeed = currentWalkSpeed
end

local WalkS = LocalPlayerTab:CreateSlider({
	name = "WalkSpeed",
	range = { 0, 100 },
	increment = 1,
	value = currentWalkSpeed,
	flag = "WalkSpeedV3",
	callback = function(value)
		currentWalkSpeed = value
		local humanoid = getLocalHumanoid()
		if humanoid then
			humanoid.WalkSpeed = value
		end
	end,
})

local JumpP = LocalPlayerTab:CreateSlider({
	name = "Jumppower",
	range = { 0, 150 },
	increment = 1,
	value = currentJumpPower,
	flag = "JumpPowerV2",
	callback = function(value)
		currentJumpPower = value
		local humanoid = getLocalHumanoid()
		if humanoid then
			humanoid.JumpPower = value
		end
	end,
})

LocalPlayerTab:CreateToggle({
	name = "Lock Jumppower",
	value = false,
	flag = "LockJumpPowerV2",
	callback = function(state)
		lockJumpPower = state
		if state then
			local humanoid = getLocalHumanoid()
			if humanoid then
				humanoid.JumpPower = currentJumpPower
			end
		end
	end,
})

RunService.Heartbeat:Connect(function()
	local humanoid = getLocalHumanoid()
	if not humanoid then return end

	if humanoid.WalkSpeed ~= currentWalkSpeed then
		humanoid.WalkSpeed = currentWalkSpeed
	end
	if lockJumpPower and humanoid.JumpPower ~= currentJumpPower then
		humanoid.JumpPower = currentJumpPower
	end
end)

LocalPlayer.CharacterAdded:Connect(function()
	task.wait(0.1)
	local humanoid = getLocalHumanoid()
	if humanoid then
		humanoid.WalkSpeed = currentWalkSpeed
		if lockJumpPower then
			humanoid.JumpPower = currentJumpPower
		end
	end
end)

LocalPlayerTab:CreateButton({
	name = "Reset Speed",
	callback = function()
		WalkS:Set(16)
	end,
})

LocalPlayerTab:CreateButton({
	name = "Reset Jump",
	callback = function()
		JumpP:Set(50)
	end,
})

--------------------------------------------------------------------------------
-- Native Smooth Fly System (Local Player)
--------------------------------------------------------------------------------
local flyEnabled = false
local flySpeed = 50
local flyGui = nil
local flyConnection = nil
local flyInputs = { Forward = 0, Backward = 0, Left = 0, Right = 0, Up = 0, Down = 0 }
local currentFlyVelocity = Vector3.new()

local function createFlyGui()
	if flyGui then return end
	flyGui = Instance.new("ScreenGui")
	flyGui.Name = "KuroFlyGui"
	flyGui.ResetOnSpawn = false
	flyGui.IgnoreGuiInset = true
	flyGui.DisplayOrder = 998
	flyGui.Parent = playerGui

	local frame = Instance.new("Frame")
	frame.Size = UDim2.new(0, 200, 0, 140)
	frame.Position = UDim2.new(0.05, 0, 0.4, 0)
	frame.BackgroundColor3 = Color3.fromRGB(20, 20, 30)
	frame.BackgroundTransparency = 0.3
	frame.Active = true
	frame.Draggable = true
	frame.Parent = flyGui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = frame

	local title = Instance.new("TextLabel")
	title.Size = UDim2.new(1, 0, 0, 30)
	title.BackgroundTransparency = 1
	title.Text = "Kuro Fly Controls"
	title.TextColor3 = Color3.fromRGB(255, 255, 255)
	title.TextSize = 14
	title.Font = Enum.Font.GothamBold
	title.Parent = frame

	local function makeFlyButton(name, text, pos, inputKey, val)
		local btn = Instance.new("TextButton")
		btn.Name = name
		btn.Size = UDim2.new(0, 55, 0, 35)
		btn.Position = pos
		btn.BackgroundColor3 = Color3.fromRGB(45, 45, 65)
		btn.Text = text
		btn.TextColor3 = Color3.fromRGB(255, 255, 255)
		btn.TextSize = 13
		btn.Font = Enum.Font.GothamBold
		btn.Parent = frame
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, 6)
		c.Parent = btn

		btn.MouseButton1Down:Connect(function() flyInputs[inputKey] = val end)
		btn.MouseButton1Up:Connect(function() flyInputs[inputKey] = 0 end)
		btn.TouchStarted:Connect(function() flyInputs[inputKey] = val end)
		btn.TouchEnded:Connect(function() flyInputs[inputKey] = 0 end)
		return btn
	end

	makeFlyButton("UpBtn", "UP", UDim2.new(0, 10, 0, 40), "Up", 1)
	makeFlyButton("DownBtn", "DOWN", UDim2.new(0, 10, 0, 85), "Down", -1)
	makeFlyButton("FwdBtn", "FWD", UDim2.new(0, 70, 0, 40), "Forward", 1)
	makeFlyButton("BackBtn", "REV", UDim2.new(0, 70, 0, 85), "Backward", 1)
	makeFlyButton("LeftBtn", "LFT", UDim2.new(0, 130, 0, 40), "Left", 1)
	makeFlyButton("RightBtn", "RGT", UDim2.new(0, 130, 0, 85), "Right", 1)
end

local function destroyFlyGui()
	if flyGui then
		flyGui:Destroy()
		flyGui = nil
	end
end

LocalPlayerTab:CreateToggle({
	name = "Native Fly",
	value = false,
	flag = "NativeFlyToggle",
	callback = function(state)
		flyEnabled = state
		if state then
			createFlyGui()
			local cam = workspace.CurrentCamera
			flyConnection = RunService.RenderStepped:Connect(function(dt)
				local char = LocalPlayer.Character
				if not char then return end
				local hrp = char:FindFirstChild("HumanoidRootPart")
				local hum = char:FindFirstChildOfClass("Humanoid")
				if not hrp or not hum then return end

				hum.PlatformStand = true

				local moveDir = Vector3.new()
				if UserInputService:IsKeyDown(Enum.KeyCode.W) or UserInputService:IsKeyDown(Enum.KeyCode.Up) then moveDir = moveDir + cam.CFrame.LookVector end
				if UserInputService:IsKeyDown(Enum.KeyCode.S) or UserInputService:IsKeyDown(Enum.KeyCode.Down) then moveDir = moveDir - cam.CFrame.LookVector end
				if UserInputService:IsKeyDown(Enum.KeyCode.A) or UserInputService:IsKeyDown(Enum.KeyCode.Left) then moveDir = moveDir - cam.CFrame.RightVector end
				if UserInputService:IsKeyDown(Enum.KeyCode.D) or UserInputService:IsKeyDown(Enum.KeyCode.Right) then moveDir = moveDir + cam.CFrame.RightVector end
				if UserInputService:IsKeyDown(Enum.KeyCode.Space) then moveDir = moveDir + Vector3.new(0, 1, 0) end
				if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then moveDir = moveDir - Vector3.new(0, 1, 0) end

				if flyInputs.Forward > 0 then moveDir = moveDir + cam.CFrame.LookVector end
				if flyInputs.Backward > 0 then moveDir = moveDir - cam.CFrame.LookVector end
				if flyInputs.Right > 0 then moveDir = moveDir + cam.CFrame.RightVector end
				if flyInputs.Left > 0 then moveDir = moveDir - cam.CFrame.RightVector end
				if flyInputs.Up > 0 then moveDir = moveDir + Vector3.new(0, 1, 0) end
				if flyInputs.Down < 0 then moveDir = moveDir - Vector3.new(0, 1, 0) end

				local targetVelocity = moveDir * flySpeed
				currentFlyVelocity = currentFlyVelocity:Lerp(targetVelocity, math.clamp(dt * 12, 0, 1))

				if moveDir.Magnitude > 0 then
					hrp.Velocity = currentFlyVelocity
					hrp.CFrame = CFrame.new(hrp.Position, hrp.Position + cam.CFrame.LookVector)
				else
					currentFlyVelocity = currentFlyVelocity * 0.8
					hrp.Velocity = currentFlyVelocity
				end
			end)
		else
			if flyConnection then
				flyConnection:Disconnect()
				flyConnection = nil
			end
			destroyFlyGui()
			local char = LocalPlayer.Character
			if char then
				local hum = char:FindFirstChildOfClass("Humanoid")
				if hum then hum.PlatformStand = false end
				local hrp = char:FindFirstChild("HumanoidRootPart")
				if hrp then hrp.Velocity = Vector3.new() end
			end
		end
	end,
})

LocalPlayerTab:CreateSlider({
	name = "Fly Speed",
	range = { 10, 300 },
	increment = 5,
	value = 50,
	flag = "FlySpeedSlider",
	callback = function(val)
		flySpeed = val
	end,
})

-- Noclip (Local Player)
local noclipEnabled = false
local noclipConnection = nil

local function setNoclip(state)
	if state then
		if not noclipConnection then
			noclipConnection = RunService.Stepped:Connect(function()
				local char = LocalPlayer.Character
				if char then
					for _, part in pairs(char:GetDescendants()) do
						if part:IsA("BasePart") then
							part.CanCollide = false
						end
					end
				end
			end)
		end
	else
		if noclipConnection then
			noclipConnection:Disconnect()
			noclipConnection = nil
		end
		local char = LocalPlayer.Character
		if char then
			for _, part in pairs(char:GetDescendants()) do
				if part:IsA("BasePart") then
					part.CanCollide = true
				end
			end
		end
	end
end

LocalPlayerTab:CreateToggle({
	name = "Noclip",
	value = false,
	flag = "NoclipToggle",
	callback = function(state)
		noclipEnabled = state
		setNoclip(noclipEnabled)
	end,
})

LocalPlayer.CharacterAdded:Connect(function()
	if noclipEnabled then
		setNoclip(true)
	end
end)

-- Infinite Jump
local infiniteJumpEnabled = false

LocalPlayerTab:CreateToggle({
	name = "Infinite Jump",
	description = "Enables infinite jumping.",
	value = false,
	flag = "InfiniteJump",
	callback = function(state)
		infiniteJumpEnabled = state
	end,
})

UserInputService.JumpRequest:Connect(function()
	if infiniteJumpEnabled then
		local char = LocalPlayer.Character or LocalPlayer.CharacterAdded:Wait()
		local humanoid = char:FindFirstChildOfClass("Humanoid")
		if humanoid then
			humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
		end
	end
end)

-- Freeze
local isFrozen = false

local function toggleFreeze(value)
	local char = LocalPlayer.Character
	if not char then return end
	isFrozen = value
	for _, part in ipairs(char:GetChildren()) do
		if part:IsA("BasePart") then
			part.Anchored = isFrozen
		end
	end
end

LocalPlayerTab:CreateToggle({
	name = "Freeze",
	value = false,
	flag = "Freeze",
	callback = function(value)
		toggleFreeze(value)
	end,
})

LocalPlayer.CharacterAdded:Connect(function(newChar)
	for _, part in ipairs(newChar:GetChildren()) do
		if part:IsA("BasePart") then
			part.Anchored = isFrozen
		end
	end
end)

-- Sit / Lay / Equip all / Reset
LocalPlayerTab:CreateButton({
	name = "Sit",
	callback = function()
		local char = LocalPlayer.Character or LocalPlayer.CharacterAdded:Wait()
		local humanoid = char:FindFirstChildOfClass("Humanoid")
		if humanoid then
			humanoid.Sit = true
		end
	end,
})

LocalPlayerTab:CreateButton({
	name = "Lay",
	callback = function()
		local char = LocalPlayer.Character or LocalPlayer.CharacterAdded:Wait()
		local humanoid = char:FindFirstChildOfClass("Humanoid")
		if not humanoid then return end
		humanoid.Sit = true
		task.wait(0.1)
		local rootPart = char:FindFirstChild("HumanoidRootPart")
		if rootPart then
			rootPart.CFrame = rootPart.CFrame * CFrame.Angles(math.pi * 0.5, 0, 0)
		end
		local animator = humanoid:FindFirstChildOfClass("Animator")
		if animator then
			for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
				track:Stop()
			end
		end
	end,
})

LocalPlayerTab:CreateButton({
	name = "Equip all",
	callback = function()
		local backpack = LocalPlayer:WaitForChild("Backpack")
		local char = LocalPlayer.Character
		if backpack and char then
			for _, tool in ipairs(backpack:GetChildren()) do
				if tool:IsA("Tool") then
					tool.Parent = char
				end
			end
		end
	end,
})

LocalPlayerTab:CreateButton({
	name = "Reset",
	callback = function()
		local humanoid = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			humanoid:ChangeState(Enum.HumanoidStateType.Dead)
		end
	end,
})

--------------------------------------------------------------------------------
-- Tab 3: Players (Other Players / ESP / Chams / Teleport / Spectate)
--------------------------------------------------------------------------------

local PlayersTab = window:CreateTab({ name = "Players" })

-- Outline Players — rewritten from scratch
local outlineEnabled = false
local fillEnabled = false
local outlineColor = Color3.fromRGB(255, 255, 255)
local fillColor = Color3.fromRGB(255, 255, 255)
local outlineFillAlpha = 0.5

local playerConnections = {}
local playerAddedConnection = nil

local function outlineSystemActive()
	return outlineEnabled or fillEnabled
end

local function applyHighlightSettings(highlight)
	highlight.OutlineColor = outlineColor
	highlight.OutlineTransparency = outlineEnabled and 0 or 1
	highlight.FillColor = fillColor
	highlight.FillTransparency = fillEnabled and outlineFillAlpha or 1
	highlight.Enabled = outlineSystemActive()
end

local function ensureHighlight(player)
	local char = player.Character
	if not char then return end
	local highlight = char:FindFirstChildOfClass("Highlight")
	if not highlight then
		if not outlineSystemActive() then return end
		highlight = Instance.new("Highlight")
		highlight.Name = "KuroOutline"
		highlight.Archivable = true
		highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
		highlight.Parent = char
	end
	applyHighlightSettings(highlight)
end

local function refreshAllHighlights()
	for _, player in pairs(Players:GetPlayers()) do
		ensureHighlight(player)
	end
end

local function removeAllHighlights()
	for _, player in pairs(Players:GetPlayers()) do
		if player.Character then
			local highlight = player.Character:FindFirstChild("KuroOutline")
			if highlight then
				highlight:Destroy()
			end
		end
	end
end

local function connectPlayer(player)
	if not playerConnections[player] then
		playerConnections[player] = player.CharacterAdded:Connect(function()
			if outlineSystemActive() then
				ensureHighlight(player)
			end
		end)
	end
	ensureHighlight(player)
end

local function startOutlineSystem()
	for _, player in pairs(Players:GetPlayers()) do
		connectPlayer(player)
	end
	if not playerAddedConnection then
		playerAddedConnection = Players.PlayerAdded:Connect(connectPlayer)
	end
end

local function stopOutlineSystem()
	if playerAddedConnection then
		playerAddedConnection:Disconnect()
		playerAddedConnection = nil
	end
	for _, connection in pairs(playerConnections) do
		connection:Disconnect()
	end
	table.clear(playerConnections)
	removeAllHighlights()
end

local function handleOutlineChange()
	local active = outlineSystemActive()
	local hasConnections = playerAddedConnection ~= nil
	if active and not hasConnections then
		startOutlineSystem()
	elseif not active and hasConnections then
		stopOutlineSystem()
	elseif active then
		refreshAllHighlights()
	end
end

PlayersTab:CreateToggle({
	name = "Outline Players",
	value = false,
	flag = "OutlinePlayers",
	callback = function(state)
		outlineEnabled = state
		handleOutlineChange()
	end,
})

PlayersTab:CreateColorPicker({
	name = "Outline Color",
	value = outlineColor,
	flag = "OutlineColor",
	callback = function(color)
		outlineColor = color
		if outlineEnabled then
			refreshAllHighlights()
		end
	end,
})

PlayersTab:CreateToggle({
	name = "Inside Outline",
	value = false,
	flag = "FillOutline",
	callback = function(state)
		fillEnabled = state
		handleOutlineChange()
	end,
})

PlayersTab:CreateColorPicker({
	name = "Inside Color",
	value = fillColor,
	flag = "FillColor",
	callback = function(color)
		fillColor = color
		if fillEnabled then
			refreshAllHighlights()
		end
	end,
})

-- Player Chams / Material Modifier System
local chamsEnabled = false
local chamsMaterial = Enum.Material.Neon
local chamsColor = Color3.fromRGB(0, 170, 255)
local chamsConnections = {}

local function applyChamsToCharacter(char)
	for _, part in ipairs(char:GetDescendants()) do
		if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then
			part.Material = chamsMaterial
			part.Color = chamsColor
		end
	end
end

local function setupChamsForPlayer(plr)
	if plr == LocalPlayer then return end
	if chamsConnections[plr] then
		chamsConnections[plr]:Disconnect()
	end
	chamsConnections[plr] = plr.CharacterAdded:Connect(function(char)
		if not chamsEnabled then return end
		task.wait(0.5)
		applyChamsToCharacter(char)
	end)
	if plr.Character and chamsEnabled then
		applyChamsToCharacter(plr.Character)
	end
end

local function toggleChams(state)
	chamsEnabled = state
	if state then
		for _, plr in ipairs(Players:GetPlayers()) do
			setupChamsForPlayer(plr)
		end
	else
		for _, conn in pairs(chamsConnections) do
			conn:Disconnect()
		end
		table.clear(chamsConnections)
	end
end

PlayersTab:CreateToggle({
	name = "Player Chams",
	value = false,
	flag = "PlayerChamsToggle",
	callback = function(state)
		toggleChams(state)
	end,
})

PlayersTab:CreateColorPicker({
	name = "Chams Color",
	value = chamsColor,
	flag = "ChamsColorPicker",
	callback = function(color)
		chamsColor = color
		if chamsEnabled then
			for _, plr in ipairs(Players:GetPlayers()) do
				if plr.Character and plr ~= LocalPlayer then
					applyChamsToCharacter(plr.Character)
				end
			end
		end
	end,
})

-- Player Dropdown Teleport & Spectate System
local selectedTargetPlayer = nil
local spectatingPlayer = false
local camera = workspace.CurrentCamera

local playerDropdownOptions = {}
for _, plr in ipairs(Players:GetPlayers()) do
	if plr ~= LocalPlayer then
		table.insert(playerDropdownOptions, plr.Name)
	end
end
if #playerDropdownOptions == 0 then
	table.insert(playerDropdownOptions, "No Players")
end

local playerDropdown = PlayersTab:CreateDropdown({
	name = "Select Player",
	options = playerDropdownOptions,
	currentOption = playerDropdownOptions[1] or "No Players",
	flag = "SelectedPlayerDropdown",
	callback = function(selected)
		selectedTargetPlayer = selected
	end,
})

local function updatePlayerDropdown()
	local opts = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= LocalPlayer then
			table.insert(opts, plr.Name)
		end
	end
	if #opts == 0 then
		table.insert(opts, "No Players")
	end
	playerDropdown:Refresh(opts)
end

Players.PlayerAdded:Connect(updatePlayerDropdown)
Players.PlayerRemoving:Connect(updatePlayerDropdown)

PlayersTab:CreateButton({
	name = "Teleport to Player",
	callback = function()
		if not selectedTargetPlayer or selectedTargetPlayer == "No Players" then
			Notify("Teleport", "No player selected", 2)
			return
		end
		local targetPlr = Players:FindFirstChild(selectedTargetPlayer)
		if targetPlr and targetPlr.Character and targetPlr.Character:FindFirstChild("HumanoidRootPart") then
			local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
			if hrp then
				hrp.CFrame = targetPlr.Character.HumanoidRootPart.CFrame + Vector3.new(0, 3, 0)
				Notify("Teleported", "Teleported to " .. targetPlr.Name, 2)
			end
		else
			Notify("Teleport Failed", "Target player character not found", 2)
		end
	end,
})

PlayersTab:CreateToggle({
	name = "Spectate Player",
	value = false,
	flag = "SpectatePlayerToggle",
	callback = function(state)
		spectatingPlayer = state
		if state then
			task.spawn(function()
				while spectatingPlayer do
					task.wait(0.1)
					if not selectedTargetPlayer or selectedTargetPlayer == "No Players" then continue end
					local targetPlr = Players:FindFirstChild(selectedTargetPlayer)
					if targetPlr and targetPlr.Character and targetPlr.Character:FindFirstChildOfClass("Humanoid") then
						camera.CameraSubject = targetPlr.Character:FindFirstChildOfClass("Humanoid")
					end
				end
				if LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid") then
					camera.CameraSubject = LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
				end
			end)
		else
			if LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid") then
				camera.CameraSubject = LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
			end
		end
	end,
})

-- Goto
PlayersTab:CreateInput({
	name = "Goto",
	value = "",
	placeholder = "Enter Name",
	flag = "goto",
	forgetState = true,
	callback = function(inputValue)
		local targets = getPlr(inputValue)
		if #targets == 0 then
			Notify("Player " .. inputValue, "NOT FOUND", 2.5)
			return
		end
		local target = targets[1]
		local targetChar = target.Character or target.CharacterAdded:Wait()
		local targetRoot = targetChar:FindFirstChild("HumanoidRootPart")
		local myChar = LocalPlayer.Character or LocalPlayer.CharacterAdded:Wait()
		local myRoot = myChar:FindFirstChild("HumanoidRootPart")
		if targetRoot and myRoot then
			myRoot.CFrame = targetRoot.CFrame + Vector3.new(0, 5, 0)
			Notify("Teleported to " .. target.Name, "SUCCESS", 2.5)
		else
			Notify("Teleport Failed", "Could not find target or your character parts.", 2.5)
		end
	end,
})

--------------------------------------------------------------------------------
-- Tab 4: Camera
--------------------------------------------------------------------------------

local CamTab = window:CreateTab({ name = "Camera" })

CamTab:CreateToggle({
	name = "Cam Noclip",
	value = false,
	flag = "CamNoclip",
	callback = function(state)
		if state then
			LocalPlayer.DevCameraOcclusionMode = Enum.DevCameraOcclusionMode.Invisicam
		else
			LocalPlayer.DevCameraOcclusionMode = Enum.DevCameraOcclusionMode.Zoom
		end
	end,
})

CamTab:CreateButton({
	name = "Cam NoClip",
	callback = function()
		local SetConstant = (debug and debug.setconstant) or setconstant
		local GetConstants = (debug and debug.getconstants) or getconstants
		local HasAdvancedAccess = (getgc and SetConstant and GetConstants)
		if HasAdvancedAccess then
			local PlayerModule = LocalPlayer:FindFirstChild("PlayerScripts")
				and LocalPlayer.PlayerScripts:FindFirstChild("PlayerModule")
			local Popper = PlayerModule
				and PlayerModule:FindFirstChild("CameraModule")
				and PlayerModule.CameraModule:FindFirstChild("ZoomController")
				and PlayerModule.CameraModule.ZoomController:FindFirstChild("Popper")
			if Popper then
				for _, v in pairs(getgc()) do
					if type(v) == "function" and getfenv(v).script == Popper then
						for i2, v2 in pairs(GetConstants(v)) do
							if tonumber(v2) == 0.25 then
								SetConstant(v, i2, 0)
							elseif tonumber(v2) == 0 then
								SetConstant(v, i2, 0.25)
							end
						end
					end
				end
			end
		else
			LocalPlayer.DevCameraOcclusionMode = Enum.DevCameraOcclusionMode.Zoom
		end
	end,
})

CamTab:CreateButton({
	name = "First Person",
	callback = function()
		LocalPlayer.CameraMode = Enum.CameraMode.LockFirstPerson
	end,
})

CamTab:CreateButton({
	name = "Normal Zoom",
	callback = function()
		LocalPlayer.CameraMaxZoomDistance = 128
		LocalPlayer.CameraMode = Enum.CameraMode.Classic
	end,
})

CamTab:CreateButton({
	name = "Inf Zoom",
	callback = function()
		LocalPlayer.CameraMaxZoomDistance = math.huge
		LocalPlayer.CameraMode = Enum.CameraMode.Classic
	end,
})

--------------------------------------------------------------------------------
-- Tab 5: Utilities
--------------------------------------------------------------------------------

local UtilTab = window:CreateTab({ name = "Utilities" })

local fullbrightEnabled = false
local lightingOriginals = {
	Brightness = Lighting.Brightness,
	ClockTime = Lighting.ClockTime,
	GlobalShadows = Lighting.GlobalShadows,
	OutdoorAmbient = Lighting.OutdoorAmbient,
	FogEnd = Lighting.FogEnd,
}

UtilTab:CreateToggle({
	name = "Fullbright",
	value = false,
	flag = "FullbrightToggle",
	callback = function(state)
		fullbrightEnabled = state
		if state then
			lightingOriginals.Brightness = Lighting.Brightness
			lightingOriginals.ClockTime = Lighting.ClockTime
			lightingOriginals.GlobalShadows = Lighting.GlobalShadows
			lightingOriginals.OutdoorAmbient = Lighting.OutdoorAmbient
			lightingOriginals.FogEnd = Lighting.FogEnd

			Lighting.Brightness = 2
			Lighting.ClockTime = 14
			Lighting.GlobalShadows = false
			Lighting.OutdoorAmbient = Color3.fromRGB(255, 255, 255)
			Lighting.FogEnd = 100000
		else
			Lighting.Brightness = lightingOriginals.Brightness
			Lighting.ClockTime = lightingOriginals.ClockTime
			Lighting.GlobalShadows = lightingOriginals.GlobalShadows
			Lighting.OutdoorAmbient = lightingOriginals.OutdoorAmbient
			Lighting.FogEnd = lightingOriginals.FogEnd
		end
	end,
})

UtilTab:CreateToggle({
	name = "Night",
	value = false,
	flag = "Night",
	callback = function(On)
		if On then
			local tweenInfo = TweenInfo.new(1.5, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut)
			TweenService:Create(Lighting, tweenInfo, { ClockTime = 0 }):Play()
		else
			local tweenInfo = TweenInfo.new(1, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut)
			TweenService:Create(Lighting, tweenInfo, { ClockTime = 6.2 }):Play()
		end
	end,
})

UtilTab:CreateSlider({
	name = "Time",
	range = { 1, 24 },
	increment = 0.1,
	suffix = "hrs",
	value = 12,
	flag = "time",
	callback = function(v)
		Lighting.ClockTime = v
	end,
})

UtilTab:CreateSlider({
	name = "Quality",
	range = { 1, 10 },
	increment = 1,
	value = 5,
	flag = "Quality",
	callback = function(value)
		local lvl = math.clamp(math.floor(value), 1, 10)
		settings().Rendering.QualityLevel = lvl
	end,
})

local disablePromptConnection = nil

local function disablePrompts()
	for _, obj in ipairs(game:GetDescendants()) do
		if obj:IsA("ProximityPrompt") then
			obj.Enabled = false
		end
	end
	disablePromptConnection = game.DescendantAdded:Connect(function(child)
		if child:IsA("ProximityPrompt") then
			child.Enabled = false
		end
	end)
end

local function enablePrompts()
	for _, obj in ipairs(game:GetDescendants()) do
		if obj:IsA("ProximityPrompt") then
			obj.Enabled = true
		end
	end
	if disablePromptConnection then
		disablePromptConnection:Disconnect()
		disablePromptConnection = nil
	end
end

UtilTab:CreateToggle({
	name = "Disable interact",
	value = false,
	flag = "interact2",
	callback = function(toggled)
		if toggled then
			disablePrompts()
		else
			enablePrompts()
		end
	end,
})

local instantPromptEnabled = false
local instantPromptConnection = nil
local originalPromptHoldDurations = {}

local function makePromptInstant(prompt)
	if originalPromptHoldDurations[prompt] == nil then
		originalPromptHoldDurations[prompt] = prompt.HoldDuration
	end
	prompt.HoldDuration = 0
end

local function setInstantPrompt(state)
	instantPromptEnabled = state
	if state then
		for _, obj in ipairs(workspace:GetDescendants()) do
			if obj:IsA("ProximityPrompt") then
				makePromptInstant(obj)
			end
		end
		if not instantPromptConnection then
			instantPromptConnection = workspace.DescendantAdded:Connect(function(child)
				if instantPromptEnabled and child:IsA("ProximityPrompt") then
					makePromptInstant(child)
				end
			end)
		end
	else
		if instantPromptConnection then
			instantPromptConnection:Disconnect()
			instantPromptConnection = nil
		end
		for prompt, originalDuration in pairs(originalPromptHoldDurations) do
			if prompt.Parent ~= nil then
				prompt.HoldDuration = originalDuration
			end
		end
		table.clear(originalPromptHoldDurations)
	end
end

UtilTab:CreateToggle({
	name = "Instant Prompt",
	value = false,
	flag = "InstantPrompt",
	callback = function(state)
		setInstantPrompt(state)
	end,
})

UtilTab:CreateButton({
	name = "Fly gui",
	callback = function()
		task.spawn(function()
			loadstring(game:HttpGetAsync("https://raw.githubusercontent.com/kiro-git/Kuro/main/fly%20gui.lua"))()
		end)
	end,
})

UtilTab:CreateButton({
	name = "Jork",
	callback = function()
		task.spawn(function()
			loadstring(game:HttpGetAsync("https://raw.githubusercontent.com/kiro-git/Kuro/main/Jork.lua"))()
		end)
	end,
})

UtilTab:CreateButton({
	name = "Rejoin",
	callback = function()
		local placeId = game.PlaceId
		local jobId = game.JobId
		local success, result = pcall(function()
			return TeleportService:TeleportAsync(placeId, { LocalPlayer }, { jobId = jobId })
		end)
		if not success then
			Notify("Rejoin failed: ", "Failed to rejoin " .. tostring(result), 2.5)
		end
	end,
})

UtilTab:CreateButton({
	name = "Leave Game",
	callback = function()
		window:Popup({
			title = "Leave?",
			content = "Don't leave Daddy ugh!",
			options = {
				{ text = "Cancel", style = "neutral" },
				{
					text = "Continue",
					style = "danger",
					callback = function()
						game:Shutdown()
					end,
				},
			},
		})
	end,
})

--------------------------------------------------------------------------------
-- Tab 6: Scripts
--------------------------------------------------------------------------------

local ScriptsTab = window:CreateTab({ name = "Scripts" })

local function confirmExecute(question, onYes)
	window:Popup({
		title = "EXECUTE",
		content = question,
		options = {
			{ text = "No", style = "neutral" },
			{
				text = "Yes",
				style = "primary",
				callback = function()
					task.spawn(onYes)
				end,
			},
		},
	})
end

ScriptsTab:CreateButton({
	name = "Nameless Admin",
	callback = function()
		confirmExecute("Nameless-Admin?", function()
			loadstring(game:HttpGetAsync("https://raw.githubusercontent.com/ltseverydayyou/Nameless-Admin/main/NA%20testing.lua"))()
		end)
	end,
})

ScriptsTab:CreateButton({
	name = "Native",
	callback = function()
		confirmExecute("Native?", function()
			(loadstring or load)(game:HttpGet("https://getnative.cc/script/loader"))()
		end)
	end,
})

ScriptsTab:CreateButton({
	name = "No-lag",
	callback = function()
		confirmExecute("No-lag?", function()
			loadstring(game:HttpGet("https://rawscripts.net/raw/Grow-a-Garden-NoLag-Hub-no-key-38699"))()
		end)
	end,
})

ScriptsTab:CreateButton({
	name = "SpeedX",
	callback = function()
		confirmExecute("SpeedX?", function()
			loadstring(game:HttpGet("https://raw.githubusercontent.com/AhmadV99/Speed-Hub-X/main/Speed%20Hub%20X.lua", true))()
		end)
	end,
})

--------------------------------------------------------------------------------
-- Tab 7: Gui
--------------------------------------------------------------------------------

local GuiTab = window:CreateTab({ name = "Gui" })

GuiTab:CreateButton({
	name = "⌨️keyboard",
	callback = function()
		task.spawn(function()
			loadstring(game:HttpGetAsync("https://raw.githubusercontent.com/kiro-git/Kuro/main/Keyboard.lua"))()
		end)
	end,
})

GuiTab:CreateButton({
	name = "Notepad",
	callback = function()
		task.spawn(function()
			loadstring(game:HttpGetAsync("https://raw.githubusercontent.com/kiro-git/Kuro/main/notepad.lua"))()
		end)
	end,
})

GuiTab:CreateButton({
	name = "Universal Viewer",
	callback = function()
		task.spawn(function()
			loadstring(game:HttpGetAsync("https://raw.githubusercontent.com/kiro-git/Kuro/main/Universe%20Viewer.lua"))()
		end)
	end,
})

GuiTab:CreateButton({
	name = "Simple Spy",
	callback = function()
		task.spawn(function()
			loadstring(game:HttpGetAsync("https://raw.githubusercontent.com/kiro-git/Kuro/main/SimpleSpy.lua"))()
		end)
	end,
})

GuiTab:CreateButton({
	name = "️Dex v3",
	callback = function()
		task.spawn(function()
			loadstring(game:HttpGetAsync("https://raw.githubusercontent.com/kiro-git/Kuro/main/DexMobile.lua"))()
		end)
	end,
})

GuiTab:CreateButton({
	name = "ShiftLock",
	callback = function()
		task.spawn(function()
			loadstring(game:HttpGetAsync("https://raw.githubusercontent.com/kiro-git/Kuro/main/ShiftLock.lua"))()
		end)
	end,
})

GuiTab:CreateButton({
	name = "⚠️SICRET SCREPT⚠️",
	callback = function()
		local function Lol(Secret)
			if Secret == "YUH UH" then
				for i = 5, 1, -1 do
					StarterGui:SetCore("SendNotification", { Title = tostring(i), Text = "⚠️⚠️⚠️", Duration = 1 })
					task.wait(1)
				end
				StarterGui:SetCore("SendNotification", {
					Title = "It's a prank",
					Text = "Nothing happened, but why did you pick YUH UH?",
					Duration = 3,
				})
				task.wait(120)
				Players.LocalPlayer:Kick("Permanent Ban (Reason: Hacking)")
				task.wait(1.5)
				while true do end
			elseif Secret == "NAH UH" then
				task.wait(60)
				game:Shutdown()
			end
		end

		window:Popup({
			title = "DUDE WHY DID YOU CLICK IT?",
			content = "⚠️still wanna continue?⚠️",
			options = {
				{
					text = "NAH UH",
					style = "neutral",
					callback = function()
						task.spawn(Lol, "NAH UH")
					end,
				},
				{
					text = "YUH UH",
					style = "danger",
					callback = function()
						task.spawn(Lol, "YUH UH")
					end,
				},
			},
		})
	end,
})

--------------------------------------------------------------------------------
-- Tab 8: Grow a Garden (conditional)
--------------------------------------------------------------------------------

if game.PlaceId == GrowGame then
	local autoBuyEggs = false
	local autoBuySeeds = false
	local autoBuyGears = false
	local GrowText = ""

	local GrowShopTab = window:CreateTab({ name = "Grow Shop" })
	local GrowGuiTab = window:CreateTab({ name = "Grow Gui" })
	local GrowOtherTab = window:CreateTab({ name = "Grow Other" })

	GrowShopTab:CreateToggle({
		name = "Buy Eggs(Best)",
		value = true,
		flag = "BuyEggs",
		callback = function(state)
			autoBuyEggs = state
			task.spawn(function()
				while autoBuyEggs do
					for _, name in ipairs({ "Bug Egg", "Paradise Egg", "Mythical Egg", "Rare Summer Egg" }) do
						ReplicatedStorage.GameEvents.BuyPetEgg:FireServer(name)
					end
					task.wait(0.1)
				end
			end)
		end,
	})

	GrowShopTab:CreateToggle({
		name = "Buy Seeds(Best)",
		value = true,
		flag = "BuySeeds",
		callback = function(state)
			autoBuySeeds = state
			task.spawn(function()
				while autoBuySeeds do
					for _, name in ipairs({
						"Carrot", "Blueberry", "Strawberry", "Tomato", "Corn", "Watermelon", "Pumpkin",
						"Apple", "Bamboo", "Coconut", "Cactus", "Dragon Fruit", "Mango", "Grape",
						"Mushroom", "Pepper", "Cacao", "Ember Lily", "Sugar Apple", "Beanstalk",
						"Burning bud", "Giant Pinecone",
					}) do
						ReplicatedStorage.GameEvents.BuySeedStock:FireServer(name)
					end
					task.wait(0.1)
				end
			end)
		end,
	})

	GrowShopTab:CreateToggle({
		name = "Buy Gears(Best)",
		value = true,
		flag = "BuyGears",
		callback = function(state)
			autoBuyGears = state
			task.spawn(function()
				while autoBuyGears do
					for _, name in ipairs({
						"Watering Can", "Basic Sprinkler", "Advanced Sprinkler", "Godly Sprinkler",
						"Lightning Rod", "Master Sprinkler", "Levelup Lollipop", "Tanning Mirror",
						"Medium Toy", "Medium Treat",
					}) do
						ReplicatedStorage.GameEvents.BuyGearStock:FireServer(name)
					end
					task.wait(0.1)
				end
			end)
		end,
	})

	GrowGuiTab:CreateToggle({
		name = "Seed Shop",
		value = false,
		flag = "SeedShop",
		callback = function(state)
			local shop = playerGui:FindFirstChild("Seed_Shop")
			if shop then
				shop.Enabled = state
				shop.IgnoreGuiInset = state
			end
		end,
	})

	GrowGuiTab:CreateToggle({
		name = "Gear Shop",
		value = false,
		flag = "GearShop",
		callback = function(state)
			local shop = playerGui:FindFirstChild("Gear_Shop")
			if shop then
				shop.Enabled = state
				shop.IgnoreGuiInset = state
			end
		end,
	})

	GrowGuiTab:CreateToggle({
		name = "Cosmetics Shop",
		value = false,
		flag = "CosmeticShop",
		callback = function(state)
			local shop = playerGui:FindFirstChild("CosmeticShop_UI")
			if shop then
				shop.Enabled = state
				shop.IgnoreGuiInset = state
			end
		end,
	})

	GrowOtherTab:CreateInput({
		name = "Grow a garden notif",
		description = "Just for fun",
		value = "",
		placeholder = "Input what you want to say",
		flag = "GrowText",
		callback = function(Text)
			GrowText = Text
		end,
	})

	local RS = game:GetService("ReplicatedStorage")
	local notification = RS:WaitForChild("GameEvents"):WaitForChild("Notification")

	local function fireGrowNotif()
		if GrowText == "" or GrowText == nil then return end
		local connection
		connection = notification.OnClientEvent:Connect(function(...)
			connection:Disconnect()
		end)
		for _, v in pairs(getconnections(notification.OnClientEvent)) do
			v.Function(GrowText)
		end
	end

	GrowOtherTab:CreateButton({
		name = "Notify",
		callback = function()
			fireGrowNotif()
		end,
	})

	local autoRepeatNotify = false
	local repeatThread = nil

	GrowOtherTab:CreateToggle({
		name = "Repeat Notify",
		value = false,
		flag = "RepeatNotify",
		callback = function(state)
			autoRepeatNotify = state
			if state then
				if not repeatThread then
					repeatThread = task.spawn(function()
						while autoRepeatNotify do
							task.wait(0.5)
							fireGrowNotif()
						end
						repeatThread = nil
					end)
				end
			end
		end,
	})

	local function getTool()
		local char = LocalPlayer.Character
		if char then
			local tool = char:FindFirstChildOfClass("Tool")
			if tool then return tool end
		end
		local backpack = LocalPlayer:FindFirstChild("Backpack")
		if backpack then
			return backpack:FindFirstChildOfClass("Tool")
		end
		return nil
	end

	local function firePlantEvent()
		local tool = getTool()
		if not tool then return false end
		if not tool:GetAttribute("Seed") then return false end
		local game_events = ReplicatedStorage:WaitForChild("GameEvents", 5)
		if not game_events then return false end
		local plant_re = game_events:WaitForChild("Plant_RE", 5)
		if not plant_re then return false end
		local char = LocalPlayer.Character
		if not char then return false end
		plant_re:FireServer(char:GetPivot().Position, tool:GetAttribute("Seed"))
		return true
	end

	local function stopAutoPlant()
		isAutoPlanting = false
		if autoPlantConnection then
			autoPlantConnection:Disconnect()
			autoPlantConnection = nil
		end
		if autoPlantToggle and autoPlantToggle.Set then
			pcall(function()
				autoPlantToggle:Set(false, true)
			end)
		end
	end

	local isAutoPlanting = false
	local autoPlantConnection = nil
	local autoPlantToggle = nil

	autoPlantToggle = GrowOtherTab:CreateToggle({
		name = "Auto Plant",
		value = false,
		flag = "AutoPlant",
		callback = function(state)
			isAutoPlanting = state
			if isAutoPlanting then
				if autoPlantConnection then
					autoPlantConnection:Disconnect()
				end
				autoPlantConnection = RunService.Heartbeat:Connect(function()
					local char = LocalPlayer.Character
					local humanoid = char and char:FindFirstChildOfClass("Humanoid")
					if not (isAutoPlanting and humanoid and humanoid.Health > 0) then
						stopAutoPlant()
						return
					end
					local tool = getTool()
					if tool and tool:GetAttribute("Seed") then
						if not firePlantEvent() then
							stopAutoPlant()
						end
					else
						stopAutoPlant()
					end
				end)
			else
				if autoPlantConnection then
					autoPlantConnection:Disconnect()
					autoPlantConnection = nil
				end
			end
		end,
	})
end
