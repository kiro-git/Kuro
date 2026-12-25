--!strict
local Players = game:GetService("Players")
local TextChatService = game:GetService("TextChatService")
local StarterGui = game:GetService("StarterGui")

local localPlayer = Players.LocalPlayer
local knownPlayers: { [number]: true } = {} -- keyed by UserId, not name

local function notify(text: string)
	if TextChatService.ChatVersion == Enum.ChatVersion.TextChatService then
		local channels = TextChatService:FindFirstChild("TextChannels")
		if not channels then
			return
		end

		local general = channels:FindFirstChild("RBXGeneral")
		if general and general:IsA("TextChannel") then
			general:DisplaySystemMessage(text)
			return
		end

		-- Fallback: first usable TextChannel
		for _, channel in channels:GetChildren() do
			if channel:IsA("TextChannel") then
				channel:DisplaySystemMessage(text)
				return
			end
		end
	else
		pcall(function()
			StarterGui:SetCore("ChatMakeSystemMessage", { Text = text })
		end)
	end
end

local function addPlayer(player: Player)
	if knownPlayers[player.UserId] then
		return
	end
	knownPlayers[player.UserId] = true

	if player ~= localPlayer then
		notify(player.Name .. " has joined the Experience.")
	end
end

local function removePlayer(player: Player)
	if not knownPlayers[player.UserId] then
		return
	end
	knownPlayers[player.UserId] = nil

	if player ~= localPlayer then
		notify(player.Name .. " has left the Experience.")
	end
end

-- Seed silently so existing players aren't announced on load
for _, player in Players:GetPlayers() do
	knownPlayers[player.UserId] = true
end

Players.PlayerAdded:Connect(addPlayer)
Players.PlayerRemoving:Connect(removePlayer)