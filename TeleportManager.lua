--!nocheck
--[[
	Teleport Manager (compact reference-GUI rewrite)
	================================================
	One square T logo button is the expand / minimize control and the only
	drag handle. The panel grows right/down from that corner using the
	DraggableGuiReference layout, styles and safe-area clamping.

	Features kept from the original manager:
	  • Saved positions: create, select, search, pin, rename, delete, reset.
	  • Teleport to the selected position or directly from any position row,
	    with optional confirmation and character/root validation.
	  • Settings page: notification sounds, max positions (5–100 step 5),
	    confirmation toggle and local storage status.
	  • Executor file persistence (readfile / writefile / isfile) with
	    corruption backup, read-only safeguards and session fallback.
	  • Custom notification stack (max 3 visible, auto-dismiss, optional chime).
--]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")
local SoundService = game:GetService("SoundService")

local LocalPlayer = Players.LocalPlayer
if not LocalPlayer then
	warn("TeleportManager must be run from a LocalScript on the client.")
	return
end
local playerGui = LocalPlayer:WaitForChild("PlayerGui")

--------------------------------------------------------------------------------
-- 1. Configuration / palette (DraggableGuiReference style)
--------------------------------------------------------------------------------

local CFG = {
	BUTTON_SIZE = 42,
	PANEL_WIDTH = 300,
	PANEL_MAX_HEIGHT = 400,
	HEADER_HEIGHT = 48,
	ROW_HEIGHT = 56,
	ROW_GAP = 4,
	CORNER_RADIUS = 10,
	PANEL_CORNER_RADIUS = 14,
	EXPAND_TIME = 0.30,
	COLLAPSE_TIME = 0.30,
	DRAG_SMOOTH_TIME = 0.12,
	BUTTON_FEEDBACK_TIME = 0.08,
	VIEWPORT_TWEEN_TIME = 0.15,
	DRAG_THRESHOLD = 8,
	INITIAL_POSITION = Vector2.new(24, 24),
	EDGE_PADDING = 8,
	STORAGE_FILE = "TeleportManager.json",
	STORAGE_CORRUPT_BACKUP = "TeleportManager.corrupt.json",
	DATA_VERSION = 1,
	LIMIT_MIN = 5,
	LIMIT_MAX = 100,
	LIMIT_STEP = 5,
	LIMIT_DEFAULT = 25,
	MAX_LOADED_POSITIONS = 200,
	MAX_NAME_LENGTH = 32,
	MAX_COORDINATE = 1e7,
	NOTIFICATION_HEIGHT = 40,
	NOTIFICATION_MAX = 3,
	NOTIFICATION_GAP = 4,
	NOTIFICATION_DEFAULT_TIME = 2.4,
	NOTIFICATION_MAX_WIDTH = 340,
	ROW_BACKGROUND_TRANSPARENCY = 0.955,
	ROW_HOVER_TRANSPARENCY = 0.90,
	ROW_SELECTED_TRANSPARENCY = 0.86,
	STROKE_TRANSPARENCY = 0.84,
	TOGGLE_WIDTH = 46,
	TOGGLE_HEIGHT = 26,
	TOGGLE_KNOB = 20,
	ACTION_WIDTH = 136,
	ACTION_HEIGHT = 58,
	ACTION_GAP = 10,
	ACTION_MARGIN = 8,
	PAGE_TIME = 0.24,
	PAGE_TWEEN_INFO = TweenInfo.new(0.24, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
}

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
	scrim = Color3.fromRGB(0, 0, 0),
	black = Color3.fromRGB(0, 0, 0),
}

CFG.EXPAND_TWEEN_INFO = TweenInfo.new(CFG.EXPAND_TIME, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
CFG.COLLAPSE_TWEEN_INFO = TweenInfo.new(CFG.COLLAPSE_TIME, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
CFG.DRAG_TWEEN_INFO = TweenInfo.new(CFG.DRAG_SMOOTH_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
CFG.VIEWPORT_TWEEN_INFO = TweenInfo.new(CFG.VIEWPORT_TWEEN_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
CFG.BUTTON_FEEDBACK_TWEEN_INFO = TweenInfo.new(CFG.BUTTON_FEEDBACK_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

--------------------------------------------------------------------------------
-- 2. Small helpers
--------------------------------------------------------------------------------

local function new(className, properties, parent)
	local instance = Instance.new(className)
	if properties then
		for property, value in pairs(properties) do
			instance[property] = value
		end
	end
	if parent then
		instance.Parent = parent
	end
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

local function addPadding(parent, top, bottom, left, right)
	return new("UIPadding", {
		PaddingTop = UDim.new(0, top or 0),
		PaddingBottom = UDim.new(0, bottom or 0),
		PaddingLeft = UDim.new(0, left or 0),
		PaddingRight = UDim.new(0, right or 0),
	}, parent)
end

local function cancelTween(slot, key)
	local tween = slot[key]
	if tween then
		slot[key] = nil
		pcall(function()
			tween:Cancel()
		end)
	end
end

local function trackTween(slot, key, instance, info, goals)
	cancelTween(slot, key)
	local tween = TweenService:Create(instance, info, goals)
	slot[key] = tween
	tween.Completed:Connect(function()
		if slot[key] == tween then
			slot[key] = nil
		end
	end)
	tween:Play()
	return tween
end

local function trim(text)
	if type(text) ~= "string" then
		return ""
	end
	return text:match("^%s*(.-)%s*$") or ""
end

local function clamp(value, minimum, maximum)
	if value < minimum then
		return minimum
	elseif value > maximum then
		return maximum
	end
	return value
end

local function roundToStep(value, stepSize)
	return math.floor((value / stepSize) + 0.5) * stepSize
end

local function countCharacters(text)
	local ok, length = pcall(utf8.len, text)
	if ok and type(length) == "number" then
		return length
	end
	return #text
end

local function truncateCharacters(text, maximum)
	if #text <= maximum then
		return text
	end
	local ok, length = pcall(utf8.len, text)
	if ok and type(length) == "number" and length then
		if length <= maximum then
			return text
		end
		local byteOffset = utf8.offset(text, maximum + 1)
		if byteOffset then
			return string.sub(text, 1, byteOffset - 1)
		end
	end
	return string.sub(text, 1, maximum)
end

local function cleanName(raw, maximum)
	if type(raw) ~= "string" then
		return ""
	end
	local cleaned = raw:gsub("[%c]+", " ")
	cleaned = cleaned:gsub("%s+", " ")
	cleaned = trim(cleaned)
	return truncateCharacters(cleaned, maximum or CFG.MAX_NAME_LENGTH)
end

local function isFiniteNumber(value)
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function isStoredCoordinate(value)
	return isFiniteNumber(value) and math.abs(value) <= CFG.MAX_COORDINATE
end

local function nameKey(name)
	return string.lower(trim(tostring(name or "")))
end

local function resolveGuiParent()
	if type(gethui) == "function" then
		local ok, hiddenUi = pcall(gethui)
		if ok and hiddenUi then
			return hiddenUi
		end
	end
	return playerGui
end

local guiParent = resolveGuiParent()

-- Button colour + press-scale feedback shared by the compact controls.
local function styleButton(button, normalColor, hoverColor, pressColor, disablePressScale)
	local state = { colorTween = nil, scaleTween = nil, hovered = false, pressed = false }
	local scale = nil
	if not disablePressScale then
		scale = new("UIScale", { Scale = 1 }, button)
	end
	local function apply(instant)
		local color = normalColor
		if state.pressed then
			color = pressColor or normalColor
		elseif state.hovered then
			color = hoverColor or normalColor
		end
		if instant then
			cancelTween(state, "color")
			button.BackgroundColor3 = color
			if scale then
				cancelTween(state, "scale")
				scale.Scale = state.pressed and 0.94 or 1
			end
		else
			trackTween(state, "color", button,
				TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ BackgroundColor3 = color })
			if scale then
				trackTween(state, "scale", scale,
					TweenInfo.new(state.pressed and 0.08 or 0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
					{ Scale = state.pressed and 0.94 or (state.hovered and 1.025 or 1) })
			end
		end
	end
	button.MouseEnter:Connect(function()
		state.hovered = true
		apply(false)
	end)
	button.MouseLeave:Connect(function()
		state.hovered = false
		apply(false)
	end)
	button.InputBegan:Connect(function(input)
		local inputType = input.UserInputType
		if inputType == Enum.UserInputType.Touch or inputType == Enum.UserInputType.MouseButton1 then
			state.pressed = true
			apply(false)
		end
	end)
	button.InputEnded:Connect(function(input)
		local inputType = input.UserInputType
		if inputType == Enum.UserInputType.Touch or inputType == Enum.UserInputType.MouseButton1 then
			state.pressed = false
			apply(false)
		end
	end)
	button.BackgroundColor3 = normalColor
	state.apply = apply
	return state
end

--------------------------------------------------------------------------------
-- 3. Persistent data model / storage
--------------------------------------------------------------------------------

local positions = {}
local selectedId = nil
local idCounter = 0
local searchQuery = ""
local settings = {
	soundEnabled = false,
	maxPositions = CFG.LIMIT_DEFAULT,
	confirmTeleport = false,
}
local storage = {
	readAvailable = false,
	writeAvailable = false,
	isFileAvailable = false,
	canWrite = false,
	status = "unknown",
	statusText = "Not loaded",
	detail = "",
	lastError = nil,
	lastSavedAt = nil,
}

local function findPosition(id)
	if type(id) ~= "string" then
		return nil, nil
	end
	for index, position in ipairs(positions) do
		if position.id == id then
			return position, index
		end
	end
	return nil, nil
end

local function generateId(seen)
	local id
	repeat
		idCounter = idCounter + 1
		id = string.format("p_%d_%d_%d", os.time(), idCounter, math.random(1000, 9999))
	until (seen and not seen[id]) or ((not seen) and (not findPosition(id)))
	return id
end

local function generateUniqueName()
	local index = #positions + 1
	local base = "Position " .. index
	local candidate = base
	local suffix = 2
	while true do
		local used = false
		local key = nameKey(candidate)
		for _, position in ipairs(positions) do
			if nameKey(position.name) == key then
				used = true
				break
			end
		end
		if not used then
			break
		end
		candidate = base .. " (" .. suffix .. ")"
		suffix = suffix + 1
	end
	return truncateCharacters(candidate, CFG.MAX_NAME_LENGTH)
end

local function makeUniqueName(base, usedKeys)
	local candidate = truncateCharacters(base, CFG.MAX_NAME_LENGTH)
	if not usedKeys[nameKey(candidate)] then
		return candidate
	end
	local suffixNumber = 2
	while true do
		local suffix = string.format(" (%d)", suffixNumber)
		local room = math.max(1, CFG.MAX_NAME_LENGTH - countCharacters(suffix))
		candidate = truncateCharacters(base, room) .. suffix
		if not usedKeys[nameKey(candidate)] then
			return candidate
		end
		suffixNumber = suffixNumber + 1
	end
end

local function nameExists(candidate, ignoreId)
	local key = nameKey(candidate)
	if key == "" then
		return false
	end
	for _, position in ipairs(positions) do
		if position.id ~= ignoreId and nameKey(position.name) == key then
			return true
		end
	end
	return false
end

local function buildOrderedList()
	local ordered = {}
	for _, position in ipairs(positions) do
		if position.pinned then
			ordered[#ordered + 1] = { position = position, number = #ordered + 1 }
		end
	end
	for _, position in ipairs(positions) do
		if not position.pinned then
			ordered[#ordered + 1] = { position = position, number = #ordered + 1 }
		end
	end
	return ordered
end

local function getPositionNumber(id)
	for _, item in ipairs(buildOrderedList()) do
		if item.position.id == id then
			return item.number
		end
	end
	return nil
end

local function getSelectedPosition()
	if not selectedId then
		return nil, nil
	end
	return findPosition(selectedId)
end

local function detectStorageCapabilities()
	storage.readAvailable = type(readfile) == "function"
	storage.writeAvailable = type(writefile) == "function"
	storage.isFileAvailable = type(isfile) == "function"
end

local function looksLikeMissingFile(message)
	if type(message) ~= "string" then
		return false
	end
	local lowered = string.lower(message)
	return string.find(lowered, "no such file", 1, true) ~= nil
		or string.find(lowered, "not found", 1, true) ~= nil
		or string.find(lowered, "does not exist", 1, true) ~= nil
		or string.find(lowered, "doesn't exist", 1, true) ~= nil
		or string.find(lowered, "enoent", 1, true) ~= nil
end

local function setStorageStatus(status, text, detail)
	storage.status = status
	storage.statusText = text
	storage.detail = detail or ""
end

local function tryWriteFile(path, content)
	local ok, result = pcall(writefile, path, content)
	if not ok then
		return false, tostring(result)
	end
	if result == false then
		return false, "writefile returned false"
	end
	return true, nil
end

local function encodeSettings()
	return {
		soundEnabled = settings.soundEnabled == true,
		maxPositions = settings.maxPositions,
		confirmTeleport = settings.confirmTeleport == true,
	}
end

local function decodeSettings(raw)
	local result = {
		soundEnabled = false,
		maxPositions = CFG.LIMIT_DEFAULT,
		confirmTeleport = false,
	}
	if type(raw) ~= "table" then
		return result
	end
	result.soundEnabled = raw.soundEnabled == true
	result.confirmTeleport = raw.confirmTeleport == true
	local rawLimit = tonumber(raw.maxPositions)
	if isFiniteNumber(rawLimit) then
		result.maxPositions = clamp(roundToStep(rawLimit, CFG.LIMIT_STEP), CFG.LIMIT_MIN, CFG.LIMIT_MAX)
	end
	return result
end

local function applyLoadedSettings(raw)
	local decoded = decodeSettings(raw)
	settings.soundEnabled = decoded.soundEnabled
	settings.maxPositions = decoded.maxPositions
	settings.confirmTeleport = decoded.confirmTeleport
end

local function setDefaultData()
	positions = {}
	selectedId = nil
	settings.soundEnabled = false
	settings.maxPositions = CFG.LIMIT_DEFAULT
	settings.confirmTeleport = false
end

-- Corrupt or unreadable data is never overwritten without a backup:
-- either the original is copied to TeleportManager.corrupt.json first, or
-- the session stays read-only so the user's file is preserved.
local function handleBrokenContent(content, reason)
	local backupOk = false
	if storage.writeAvailable then
		backupOk = tryWriteFile(CFG.STORAGE_CORRUPT_BACKUP, content)
	end
	if backupOk then
		storage.canWrite = storage.writeAvailable
		setStorageStatus(
			"recovered",
			"Recovered from invalid data",
			reason .. " The original file was backed up to " .. CFG.STORAGE_CORRUPT_BACKUP .. "."
		)
	else
		storage.canWrite = false
		setStorageStatus(
			"recovery_blocked",
			"Saved data needs attention",
			reason .. " The original file was left untouched to prevent data loss."
		)
	end
end

local function loadPersistedData()
	setDefaultData()
	detectStorageCapabilities()
	storage.canWrite = false
	storage.lastError = nil

	if not storage.readAvailable then
		if storage.writeAvailable then
			setStorageStatus(
				"read_unavailable",
				"Read API unavailable",
				"readfile is missing, so existing data cannot be loaded safely."
			)
		else
			setStorageStatus(
				"unavailable",
				"No file storage API",
				"This executor does not provide readfile/writefile."
			)
		end
		return
	end

	local exists = nil
	if storage.isFileAvailable then
		local isFileOk, isFileResult = pcall(isfile, CFG.STORAGE_FILE)
		if isFileOk then
			exists = isFileResult == true
		end
	end

	if exists == false then
		storage.canWrite = storage.writeAvailable
		if storage.canWrite then
			setStorageStatus("new", "Local file ready", CFG.STORAGE_FILE .. " will be created on the first change.")
		else
			setStorageStatus("read_only", "Write API unavailable", "Positions can be loaded but changes last for this session only.")
		end
		return
	end

	local readOk, content = pcall(readfile, CFG.STORAGE_FILE)
	if not readOk then
		local errorText = tostring(content)
		if exists == nil and looksLikeMissingFile(errorText) then
			storage.canWrite = storage.writeAvailable
			if storage.canWrite then
				setStorageStatus("new", "Local file ready", CFG.STORAGE_FILE .. " will be created on the first change.")
			else
				setStorageStatus("read_only", "Write API unavailable", "Positions can be loaded but changes last for this session only.")
			end
		else
			storage.lastError = errorText
			setStorageStatus(
				"read_error",
				"Could not read saved data",
				"The existing file was left untouched. Changes last for this session only."
			)
		end
		return
	end

	if type(content) ~= "string" then
		setStorageStatus(
			"read_error",
			"Could not read saved data",
			"The existing file was left untouched. Changes last for this session only."
		)
		return
	end

	if trim(content) == "" then
		handleBrokenContent(content, "The saved file was empty.")
		return
	end

	local decodeOk, decoded = pcall(function()
		return HttpService:JSONDecode(content)
	end)
	if not decodeOk or type(decoded) ~= "table" then
		handleBrokenContent(content, "The saved file is not valid JSON.")
		return
	end

	local decodedVersion = tonumber(decoded.version)
	if decoded.version ~= nil and decodedVersion and decodedVersion > CFG.DATA_VERSION then
		storage.canWrite = false
		setStorageStatus(
			"version_unsupported",
			"Newer data format",
			"This file was written by a newer version and was left untouched."
		)
		return
	end

	if type(decoded.positions) ~= "table" then
		handleBrokenContent(content, "The saved file has an unsupported structure.")
		return
	end
	if next(decoded.positions) ~= nil and #decoded.positions == 0 then
		handleBrokenContent(content, "The saved file has an unsupported structure.")
		return
	end

	local loaded = {}
	local seenIds = {}
	local usedNames = {}
	local skippedEntries = 0

	for rawIndex, raw in ipairs(decoded.positions) do
		if #loaded >= CFG.MAX_LOADED_POSITIONS then
			skippedEntries = skippedEntries + 1
		elseif type(raw) ~= "table" then
			skippedEntries = skippedEntries + 1
		else
			local source = raw.coordinates
			if type(source) ~= "table" then
				source = raw
			end
			local x = tonumber(source.x)
			local y = tonumber(source.y)
			local z = tonumber(source.z)
			if not (isStoredCoordinate(x) and isStoredCoordinate(y) and isStoredCoordinate(z)) then
				skippedEntries = skippedEntries + 1
			else
				local id = type(raw.id) == "string" and trim(raw.id) or ""
				if id == "" or seenIds[id] then
					id = generateId(seenIds)
				end
				seenIds[id] = true

				local name = cleanName(raw.name, CFG.MAX_NAME_LENGTH)
				if name == "" then
					name = "Position " .. rawIndex
				end
				if usedNames[nameKey(name)] then
					name = makeUniqueName(name, usedNames)
				end
				usedNames[nameKey(name)] = true

				local createdAt = tonumber(raw.createdAt)
				if not isFiniteNumber(createdAt) then
					createdAt = os.time()
				end

				loaded[#loaded + 1] = {
					id = id,
					name = name,
					pinned = raw.pinned == true,
					coordinates = { x = x, y = y, z = z },
					createdAt = createdAt,
				}
			end
		end
	end

	if #decoded.positions > 0 and #loaded == 0 then
		positions = {}
		handleBrokenContent(content, "No usable saved positions were found in the file.")
		return
	end

	positions = loaded
	applyLoadedSettings(decoded.settings)

	if type(decoded.selectedId) == "string" and findPosition(decoded.selectedId) then
		selectedId = decoded.selectedId
	else
		selectedId = nil
	end

	if skippedEntries > 0 then
		local backupOk = false
		if storage.writeAvailable then
			backupOk = tryWriteFile(CFG.STORAGE_CORRUPT_BACKUP, content)
		end
		if backupOk then
			storage.canWrite = storage.writeAvailable
			setStorageStatus(
				"partial",
				"Some entries were skipped",
				string.format("%d invalid entr%s ignored. Original file backed up to %s.", skippedEntries, skippedEntries == 1 and "y was" or "ies were", CFG.STORAGE_CORRUPT_BACKUP)
			)
		else
			storage.canWrite = false
			setStorageStatus(
				"partial_locked",
				"Some entries were skipped",
				"Invalid entries were ignored and the original file was left untouched."
			)
		end
		return
	end

	storage.canWrite = storage.writeAvailable
	if storage.canWrite then
		setStorageStatus("ok", "Local file", CFG.STORAGE_FILE .. " in the executor workspace.")
	else
		setStorageStatus("read_only", "Write API unavailable", "Positions can be loaded but changes last for this session only.")
	end
end

local function persistData()
	if type(writefile) ~= "function" then
		storage.lastError = "writefile is unavailable"
		return false, "writefile is unavailable"
	end
	if not storage.canWrite then
		return false, storage.detail ~= "" and storage.detail or "Storage is read-only."
	end

	local payloadPositions = {}
	for _, position in ipairs(positions) do
		payloadPositions[#payloadPositions + 1] = {
			id = position.id,
			name = position.name,
			pinned = position.pinned == true,
			coordinates = {
				x = position.coordinates.x,
				y = position.coordinates.y,
				z = position.coordinates.z,
			},
			createdAt = position.createdAt,
		}
	end

	local payload = {
		version = CFG.DATA_VERSION,
		selectedId = selectedId,
		positions = payloadPositions,
		settings = encodeSettings(),
	}

	local encodeOk, encoded = pcall(function()
		return HttpService:JSONEncode(payload)
	end)
	if not encodeOk or type(encoded) ~= "string" then
		storage.lastError = "JSONEncode failed: " .. tostring(encoded)
		return false, "Could not encode saved data."
	end

	local writeOk, writeError = tryWriteFile(CFG.STORAGE_FILE, encoded)
	if not writeOk then
		storage.lastError = tostring(writeError)
		return false, "writefile failed: " .. tostring(writeError)
	end

	storage.lastSavedAt = os.time()
	return true
end

local function buildStorageSummary()
	local status = storage.status
	if storage.canWrite and (status == "ok" or status == "new") then
		return "Saving locally to TeleportManager.json in the executor workspace. Not synced across devices or accounts."
	end
	if storage.canWrite and (status == "recovered" or status == "partial") then
		local detail = storage.detail ~= "" and (storage.detail .. " ") or ""
		return detail .. "New changes are saved to TeleportManager.json only."
	end
	if status == "unavailable" then
		return "readfile/writefile are unavailable here. Positions last for this session only and never sync across devices or accounts."
	end
	if status == "read_unavailable" then
		return "readfile is unavailable, so existing positions cannot be loaded. Changes last for this session only."
	end
	if status == "read_only" then
		return "writefile is unavailable, so loaded positions can be viewed but changes last for this session only. Nothing syncs across devices or accounts."
	end
	local detail = storage.detail ~= "" and (storage.detail .. " ") or ""
	return detail .. "Changes last for this session only; nothing is synced across devices or accounts."
end

local function startupStorageNotice()
	local status = storage.status
	if status == "unavailable" then
		return "warning", "Storage Unavailable", "Positions last for this session only. Open Settings for details."
	elseif status == "read_only" then
		return "warning", "Storage Is Read-Only", "Changes last for this session only. Open Settings for details."
	elseif status == "read_unavailable" then
		return "warning", "Storage Read Unavailable", "Existing data cannot load; changes last for this session only."
	elseif status == "read_error" then
		return "error", "Saved Data Could Not Be Read", "The file was left untouched. Changes last for this session only."
	elseif status == "recovered" then
		return "warning", "Invalid Data Was Reset", "The bad file was backed up first. Open Settings for details."
	elseif status == "partial" then
		return "warning", "Some Positions Were Skipped", "Invalid entries were ignored. Open Settings for details."
	elseif status == "recovery_blocked" or status == "partial_locked" then
		return "error", "Saved Data Needs Attention", "The original file was left untouched. Open Settings for details."
	elseif status == "version_unsupported" then
		return "warning", "Data From a Newer Version", "The original file was left untouched. Open Settings for details."
	end
	return nil
end


--------------------------------------------------------------------------------
-- 4. Custom notification stack + optional chime
--------------------------------------------------------------------------------

local notificationsGui = new("ScreenGui", {
	Name = "TeleportManagerNotifications",
	ResetOnSpawn = false,
	ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets,
	DisplayOrder = 1045,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	Enabled = true,
}, guiParent)

local notifyRoot = new("Frame", {
	Name = "NotificationStack",
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 8),
	Size = UDim2.new(1, -24, 0, 0),
	AutomaticSize = Enum.AutomaticSize.Y,
	Active = false,
	ClipsDescendants = false,
}, notificationsGui)

new("UIListLayout", {
	Name = "StackLayout",
	FillDirection = Enum.FillDirection.Vertical,
	HorizontalAlignment = Enum.HorizontalAlignment.Center,
	VerticalAlignment = Enum.VerticalAlignment.Top,
	SortOrder = Enum.SortOrder.LayoutOrder,
	Padding = UDim.new(0, CFG.NOTIFICATION_GAP),
}, notifyRoot)

local NOTIFICATION_STYLES = {
	success = { glyph = "✓", titleColor = C.text, descColor = C.muted, speed = 1.06 },
	info = { glyph = "i", titleColor = C.text, descColor = C.muted, speed = 1.0 },
	warning = { glyph = "!", titleColor = C.text, descColor = C.warning, speed = 0.94 },
	error = { glyph = "×", titleColor = C.danger, descColor = C.text, speed = 0.86 },
}

local activeNotifications = {}
local notificationSequence = 0
local lastSoundAt = -1

local notificationSound = nil
do
	local soundOk, sound = pcall(function()
		return new("Sound", {
			Name = "TeleportManagerNotificationChime",
			SoundId = "rbxasset://sounds/electronicpingshort.wav",
			Volume = 0.16,
			Looped = false,
			PlaybackSpeed = 1,
		}, SoundService)
	end)
	if soundOk then
		notificationSound = sound
	end
end

local function playNotificationSound(kind, force)
	if not force and not settings.soundEnabled then
		return
	end
	if not notificationSound then
		return
	end
	local now = os.clock()
	if not force and (now - lastSoundAt) < 0.12 then
		return
	end
	local style = NOTIFICATION_STYLES[kind] or NOTIFICATION_STYLES.info
	lastSoundAt = now
	pcall(function()
		notificationSound.PlaybackSpeed = style.speed or 1
		notificationSound.TimePosition = 0
		notificationSound:Play()
	end)
end

local function removeNotificationEntry(entry)
	for index = #activeNotifications, 1, -1 do
		if activeNotifications[index] == entry then
			table.remove(activeNotifications, index)
		end
	end
	local holder = entry and entry.holder
	if holder and holder.Parent then
		holder:Destroy()
	end
end

local function dismissNotification(entry, instant)
	if not entry or entry.dismissed then
		return
	end
	entry.dismissed = true

	local holder = entry.holder
	local card = entry.card
	if instant or not holder or not holder.Parent or not card or not card.Parent then
		removeNotificationEntry(entry)
		return
	end

	cancelTween(entry, "out")
	local outTween = TweenService:Create(
		card,
		TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
		{ GroupTransparency = 1, Position = UDim2.new(0.5, 0, 0, -10) }
	)
	entry.out = outTween
	outTween:Play()

	task.delay(0.17, function()
		if entry.holder then
			removeNotificationEntry(entry)
		end
	end)
end

local function notify(kind, title, description, duration)
	local style = NOTIFICATION_STYLES[kind] or NOTIFICATION_STYLES.info

	-- Strict three-entry limit, including entries still fading out.
	while true do
		for index = #activeNotifications, 1, -1 do
			local existing = activeNotifications[index]
			if not existing.holder or not existing.holder.Parent then
				table.remove(activeNotifications, index)
			end
		end
		if #activeNotifications < CFG.NOTIFICATION_MAX then
			break
		end
		local oldest = activeNotifications[1]
		if oldest.dismissed then
			removeNotificationEntry(oldest)
		else
			dismissNotification(oldest, true)
		end
	end

	notificationSequence = notificationSequence + 1

	local holder = new("Frame", {
		Name = "Notification",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, CFG.NOTIFICATION_HEIGHT),
		LayoutOrder = notificationSequence,
		Active = false,
		ClipsDescendants = false,
	}, notifyRoot)

	local card = new("CanvasGroup", {
		Name = "Card",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, -8),
		Size = UDim2.new(1, -12, 0, CFG.NOTIFICATION_HEIGHT),
		GroupTransparency = 1,
		Active = false,
	}, holder)
	new("UISizeConstraint", {
		MaxSize = Vector2.new(CFG.NOTIFICATION_MAX_WIDTH, CFG.NOTIFICATION_HEIGHT),
	}, card)

	new("TextLabel", {
		Name = "Title",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(2, 0),
		Size = UDim2.new(1, -4, 0, 19),
		Text = string.format("%s  %s", style.glyph, tostring(title or "")),
		Font = Enum.Font.GothamBold,
		TextSize = 14,
		TextColor3 = style.titleColor,
		TextStrokeColor3 = C.black,
		TextStrokeTransparency = 0.12,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Center,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Active = false,
		ZIndex = 2,
	}, card)

	new("TextLabel", {
		Name = "Description",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(2, 18),
		Size = UDim2.new(1, -4, 0, 18),
		Text = tostring(description or ""),
		Font = Enum.Font.Gotham,
		TextSize = 11,
		TextColor3 = style.descColor,
		TextStrokeColor3 = C.black,
		TextStrokeTransparency = 0.16,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Center,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Active = false,
		ZIndex = 2,
	}, card)

	local entry = {
		holder = holder,
		card = card,
		kind = kind,
		dismissed = false,
	}
	activeNotifications[#activeNotifications + 1] = entry

	local enterTween = TweenService:Create(
		card,
		TweenInfo.new(0.24, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
		{ GroupTransparency = 0, Position = UDim2.new(0.5, 0, 0, 0) }
	)
	entry.inTween = enterTween
	enterTween:Play()
	enterTween.Completed:Connect(function()
		if entry.inTween == enterTween then
			entry.inTween = nil
		end
	end)

	playNotificationSound(kind)

	local displayTime = duration
	if type(displayTime) ~= "number" or displayTime < 0.6 then
		displayTime = CFG.NOTIFICATION_DEFAULT_TIME
	end
	task.delay(displayTime, function()
		dismissNotification(entry, false)
	end)

	return entry
end

--------------------------------------------------------------------------------
-- 5. Main reference GUI: one logo button, expandable panel, two pages
--------------------------------------------------------------------------------

local mainGui = new("ScreenGui", {
	Name = "TeleportManagerMain",
	ResetOnSpawn = false,
	ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets,
	DisplayOrder = 1030,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	Enabled = true,
}, guiParent)

local window = new("Frame", {
	Name = "Window",
	Position = UDim2.fromOffset(CFG.INITIAL_POSITION.X, CFG.INITIAL_POSITION.Y),
	Size = UDim2.fromOffset(CFG.PANEL_WIDTH, CFG.PANEL_MAX_HEIGHT),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Active = false,
	ClipsDescendants = false,
	ZIndex = 1,
}, mainGui)

local panel = new("Frame", {
	Name = "Panel",
	Position = UDim2.fromOffset(0, 0),
	Size = UDim2.fromOffset(CFG.BUTTON_SIZE, CFG.BUTTON_SIZE),
	BackgroundColor3 = C.panel,
	BackgroundTransparency = 0,
	BorderSizePixel = 0,
	ClipsDescendants = true,
	Active = true,
	Visible = false,
	ZIndex = 1,
}, window)
addCorner(panel, CFG.PANEL_CORNER_RADIUS)
addStroke(panel, C.stroke, CFG.STROKE_TRANSPARENCY, 1)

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

-- Header ---------------------------------------------------------------------
new("TextLabel", {
	Name = "Heading",
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(CFG.BUTTON_SIZE + 12, 7),
	Size = UDim2.new(1, -(CFG.BUTTON_SIZE + 66), 0, 16),
	Text = "TELEPORT MANAGER",
	Font = Enum.Font.GothamBold,
	TextSize = 12,
	TextColor3 = C.text,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextYAlignment = Enum.TextYAlignment.Center,
	Active = false,
	ZIndex = 3,
}, content)

local subheading = new("TextLabel", {
	Name = "Subheading",
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(CFG.BUTTON_SIZE + 12, 23),
	Size = UDim2.new(1, -(CFG.BUTTON_SIZE + 66), 0, 14),
	Text = "No saved positions · limit 25",
	Font = Enum.Font.Gotham,
	TextSize = 10,
	TextColor3 = C.muted,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextYAlignment = Enum.TextYAlignment.Center,
	TextTruncate = Enum.TextTruncate.AtEnd,
	Active = false,
	ZIndex = 3,
}, content)

local pageButton = new("TextButton", {
	Name = "PageButton",
	AutoButtonColor = false,
	Active = true,
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -8, 0, 9),
	Size = UDim2.fromOffset(42, 28),
	BackgroundColor3 = C.button,
	BorderSizePixel = 0,
	Text = "SET",
	Font = Enum.Font.GothamBold,
	TextSize = 9,
	TextColor3 = C.text,
	TextXAlignment = Enum.TextXAlignment.Center,
	TextYAlignment = Enum.TextYAlignment.Center,
	ZIndex = 4,
}, content)
addCorner(pageButton, 9)
addStroke(pageButton, C.stroke, CFG.STROKE_TRANSPARENCY, 1)
styleButton(pageButton, C.button, C.buttonPressed, C.badge)

-- Positions page -------------------------------------------------------------
local positionsPage = new("Frame", {
	Name = "PositionsPage",
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Position = UDim2.fromOffset(0, CFG.HEADER_HEIGHT),
	Size = UDim2.new(1, 0, 1, -CFG.HEADER_HEIGHT),
	Active = false,
	ZIndex = 3,
}, content)

local teleportSelectedButton = new("TextButton", {
	Name = "TeleportSelectedButton",
	AutoButtonColor = false,
	Active = true,
	Position = UDim2.fromOffset(8, 4),
	Size = UDim2.new(1, -16, 0, 34),
	BackgroundColor3 = C.accent,
	BorderSizePixel = 0,
	Text = "→ Teleport",
	Font = Enum.Font.GothamBold,
	TextSize = 10,
	TextColor3 = C.panel,
	TextXAlignment = Enum.TextXAlignment.Center,
	TextYAlignment = Enum.TextYAlignment.Center,
	TextTruncate = Enum.TextTruncate.AtEnd,
	ZIndex = 4,
}, positionsPage)
addCorner(teleportSelectedButton, 10)
addStroke(teleportSelectedButton, C.stroke, 0.7, 1)
styleButton(teleportSelectedButton, C.accent, C.accentBright, C.accent)

local searchBox = new("Frame", {
	Name = "SearchBox",
	BackgroundColor3 = C.button,
	BorderSizePixel = 0,
	Position = UDim2.fromOffset(8, 44),
	Size = UDim2.new(1, -16, 0, 32),
	Active = true,
	ZIndex = 4,
	Visible = false,
}, positionsPage)
addCorner(searchBox, 10)
addStroke(searchBox, C.stroke, 0.9, 1)

local searchInput = new("TextBox", {
	Name = "SearchInput",
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Position = UDim2.fromOffset(10, 0),
	Size = UDim2.new(1, -40, 1, 0),
	Text = "",
	PlaceholderText = "Search saved positions...",
	PlaceholderColor3 = C.muted,
	TextColor3 = C.text,
	Font = Enum.Font.Gotham,
	TextSize = 11,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextYAlignment = Enum.TextYAlignment.Center,
	ClearTextOnFocus = false,
	TextEditable = true,
	Active = true,
	ZIndex = 5,
}, searchBox)

local searchClearButton = new("TextButton", {
	Name = "ClearSearch",
	AutoButtonColor = false,
	Active = true,
	AnchorPoint = Vector2.new(1, 0.5),
	Position = UDim2.new(1, -3, 0.5, 0),
	Size = UDim2.fromOffset(26, 26),
	BackgroundColor3 = C.buttonPressed,
	BorderSizePixel = 0,
	Text = "×",
	Font = Enum.Font.GothamBold,
	TextSize = 15,
	TextColor3 = C.muted,
	TextXAlignment = Enum.TextXAlignment.Center,
	TextYAlignment = Enum.TextYAlignment.Center,
	ZIndex = 5,
	Visible = false,
}, searchBox)
addCorner(searchClearButton, 8)
styleButton(searchClearButton, C.buttonPressed, C.badge, C.badge)

local listArea = new("Frame", {
	Name = "ListArea",
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Position = UDim2.fromOffset(4, 80),
	Size = UDim2.new(1, -8, 1, -88),
	Active = false,
	ClipsDescendants = true,
	ZIndex = 3,
}, positionsPage)

local managerHint = new("TextLabel", {
	Name = "Hint",
	BackgroundTransparency = 1,
	AnchorPoint = Vector2.new(0, 1),
	Position = UDim2.new(0, 8, 1, -4),
	Size = UDim2.new(1, -16, 0, 16),
	Text = "Tap Set Position to begin",
	Font = Enum.Font.Gotham,
	TextSize = 9,
	TextColor3 = C.muted,
	TextXAlignment = Enum.TextXAlignment.Center,
	TextYAlignment = Enum.TextYAlignment.Center,
	TextTruncate = Enum.TextTruncate.AtEnd,
	Active = false,
	ZIndex = 4,
}, positionsPage)

local positionScroll = new("ScrollingFrame", {
	Name = "PositionList",
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Position = UDim2.fromOffset(0, 0),
	Size = UDim2.fromScale(1, 1),
	CanvasSize = UDim2.fromOffset(0, 0),
	ScrollingDirection = Enum.ScrollingDirection.Y,
	ScrollingEnabled = true,
	ScrollBarThickness = 3,
	ScrollBarImageColor3 = C.stroke,
	ScrollBarImageTransparency = 0.5,
	ElasticBehavior = Enum.ElasticBehavior.Never,
	ClipsDescendants = true,
	Active = true,
	ZIndex = 3,
}, listArea)
addPadding(positionScroll, 2, 10, 4, 4)

new("UIListLayout", {
	Name = "Layout",
	FillDirection = Enum.FillDirection.Vertical,
	HorizontalAlignment = Enum.HorizontalAlignment.Center,
	SortOrder = Enum.SortOrder.LayoutOrder,
	Padding = UDim.new(0, CFG.ROW_GAP),
}, positionScroll)

local emptyState = new("Frame", {
	Name = "EmptyState",
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Position = UDim2.fromOffset(0, 0),
	Size = UDim2.fromScale(1, 1),
	Active = false,
	Visible = false,
	ZIndex = 4,
}, listArea)

local emptyGlyph = new("TextLabel", {
	Name = "EmptyGlyph",
	BackgroundTransparency = 1,
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.new(0.5, 0, 0.5, -44),
	Size = UDim2.fromOffset(48, 34),
	Text = "◎",
	Font = Enum.Font.GothamBold,
	TextSize = 23,
	TextColor3 = C.accent,
	TextXAlignment = Enum.TextXAlignment.Center,
	TextYAlignment = Enum.TextYAlignment.Center,
	Active = false,
	ZIndex = 5,
}, emptyState)

local emptyTitle = new("TextLabel", {
	Name = "EmptyTitle",
	BackgroundTransparency = 1,
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.new(0.5, 0, 0.5, -8),
	Size = UDim2.new(1, -32, 0, 20),
	Text = "No saved positions yet",
	Font = Enum.Font.GothamBold,
	TextSize = 13,
	TextColor3 = C.text,
	TextXAlignment = Enum.TextXAlignment.Center,
	TextYAlignment = Enum.TextYAlignment.Center,
	TextTruncate = Enum.TextTruncate.AtEnd,
	Active = false,
	ZIndex = 5,
}, emptyState)

local emptyDescription = new("TextLabel", {
	Name = "EmptyDescription",
	BackgroundTransparency = 1,
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.new(0.5, 0, 0.5, 22),
	Size = UDim2.new(1, -40, 0, 36),
	Text = "Tap Set Position on the main bar to save where you stand.",
	Font = Enum.Font.Gotham,
	TextSize = 11,
	TextColor3 = C.muted,
	TextXAlignment = Enum.TextXAlignment.Center,
	TextYAlignment = Enum.TextYAlignment.Center,
	TextWrapped = true,
	Active = false,
	ZIndex = 5,
}, emptyState)

-- Settings page --------------------------------------------------------------
local settingsPage = new("Frame", {
	Name = "SettingsPage",
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Position = UDim2.fromOffset(0, CFG.HEADER_HEIGHT),
	Size = UDim2.new(1, 0, 1, -CFG.HEADER_HEIGHT),
	Active = false,
	Visible = false,
	ZIndex = 3,
}, content)

local settingsScroll = new("ScrollingFrame", {
	Name = "SettingsScroll",
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Position = UDim2.fromOffset(0, 0),
	Size = UDim2.fromScale(1, 1),
	CanvasSize = UDim2.fromOffset(0, 320),
	ScrollingDirection = Enum.ScrollingDirection.Y,
	ScrollingEnabled = true,
	ScrollBarThickness = 3,
	ScrollBarImageColor3 = C.stroke,
	ScrollBarImageTransparency = 0.5,
	ElasticBehavior = Enum.ElasticBehavior.Never,
	ClipsDescendants = true,
	Active = true,
	ZIndex = 3,
}, settingsPage)
addPadding(settingsScroll, 4, 10, 8, 8)

new("UIListLayout", {
	Name = "Layout",
	FillDirection = Enum.FillDirection.Vertical,
	HorizontalAlignment = Enum.HorizontalAlignment.Center,
	SortOrder = Enum.SortOrder.LayoutOrder,
	Padding = UDim.new(0, 4),
}, settingsScroll)

-- The single square logo button: expand / minimize + only drag handle.
local mainButton = new("TextButton", {
	Name = "MainButton",
	AutoButtonColor = false,
	Active = true,
	Position = UDim2.fromOffset(0, 0),
	Size = UDim2.fromOffset(CFG.BUTTON_SIZE, CFG.BUTTON_SIZE),
	BackgroundColor3 = C.button,
	BorderSizePixel = 0,
	Text = "T",
	Font = Enum.Font.GothamBlack,
	TextSize = 22,
	TextColor3 = C.icon,
	TextXAlignment = Enum.TextXAlignment.Center,
	TextYAlignment = Enum.TextYAlignment.Center,
	ZIndex = 3,
}, window)
addCorner(mainButton, CFG.CORNER_RADIUS)
addStroke(mainButton, C.stroke, CFG.STROKE_TRANSPARENCY, 1)

--------------------------------------------------------------------------------
-- 6. Settings page controls
--------------------------------------------------------------------------------

local function createSettingRow(order, height, titleText, descriptionText, reserved)
	reserved = reserved or 0
	local row = new("Frame", {
		Name = "SettingRow_" .. tostring(order),
		BackgroundColor3 = C.button,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, height),
		LayoutOrder = order,
		Active = false,
		ZIndex = 3,
	}, settingsScroll)
	addCorner(row, 10)
	addStroke(row, C.stroke, 0.9, 1)

	local title = new("TextLabel", {
		Name = "Title",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(10, 6),
		Size = UDim2.new(1, -(10 + reserved + 8), 0, 16),
		Text = titleText,
		Font = Enum.Font.GothamBold,
		TextSize = 11,
		TextColor3 = C.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Active = false,
		ZIndex = 4,
	}, row)

	local description = new("TextLabel", {
		Name = "Description",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(10, 23),
		Size = UDim2.new(1, -(10 + reserved + 8), 0, 15),
		Text = descriptionText or "",
		Font = Enum.Font.Gotham,
		TextSize = 9,
		TextColor3 = C.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Active = false,
		ZIndex = 4,
	}, row)

	return row, title, description
end

local function createToggle(parent, anchorPosition)
	local hit = new("TextButton", {
		Name = "Toggle",
		AutoButtonColor = false,
		Active = true,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = anchorPosition,
		Size = UDim2.fromOffset(52, 38),
		Text = "",
		ZIndex = 5,
	}, parent)

	local track = new("Frame", {
		Name = "Switch",
		BackgroundColor3 = C.buttonPressed,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.fromOffset(CFG.TOGGLE_WIDTH, CFG.TOGGLE_HEIGHT),
		Active = false,
		ZIndex = 4,
	}, hit)
	addCorner(track, 13)
	local trackStroke = addStroke(track, C.stroke, 0.82, 1)

	local knob = new("Frame", {
		Name = "Knob",
		BackgroundColor3 = C.text,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromOffset(3, 0),
		Size = UDim2.fromOffset(CFG.TOGGLE_KNOB, CFG.TOGGLE_KNOB),
		Active = false,
		ZIndex = 5,
	}, track)
	addCorner(knob, 10)

	local toggle = {
		value = false,
		anim = {},
		hit = hit,
		track = track,
		knob = knob,
		onChanged = nil,
	}

	function toggle:set(value, instant)
		value = value == true
		self.value = value
		local backgroundColor = value and C.accent or C.buttonPressed
		local knobColor = value and C.panel or C.text
		local knobX = value and (CFG.TOGGLE_WIDTH - CFG.TOGGLE_KNOB - 3) or 3
		if instant then
			cancelTween(self.anim, "track")
			cancelTween(self.anim, "knob")
			track.BackgroundColor3 = backgroundColor
			trackStroke.Transparency = value and 0.35 or 0.82
			knob.BackgroundColor3 = knobColor
			knob.Position = UDim2.fromOffset(knobX, 0)
		else
			trackTween(self.anim, "track", track,
				TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ BackgroundColor3 = backgroundColor })
			trackTween(self.anim, "knob", knob,
				TweenInfo.new(0.17, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ Position = UDim2.fromOffset(knobX, 0), BackgroundColor3 = knobColor })
			trackStroke.Transparency = value and 0.35 or 0.82
		end
	end

	hit.Activated:Connect(function()
		toggle:set(not toggle.value, false)
		if toggle.onChanged then
			toggle.onChanged(toggle.value)
		end
	end)

	toggle:set(false, true)
	return toggle
end

local soundToggle = createToggle(createSettingRow(1, 48, "Notification Sounds", "Play a subtle chime on alerts.", 60), UDim2.new(1, -10, 0.5, 0))
local confirmToggle = createToggle(createSettingRow(2, 48, "Confirm Before Teleport", "Ask before teleporting to a saved position.", 60), UDim2.new(1, -10, 0.5, 0))

local maxRow, _, maxDescription = createSettingRow(3, 52, "Max Saved Positions", "5 to 100 · step 5", 100)

local maxMinus = new("TextButton", {
	Name = "DecreaseLimit",
	AutoButtonColor = false,
	Active = true,
	AnchorPoint = Vector2.new(1, 0.5),
	Position = UDim2.new(1, -76, 0.5, 0),
	Size = UDim2.fromOffset(26, 26),
	BackgroundColor3 = C.buttonPressed,
	BorderSizePixel = 0,
	Text = "−",
	Font = Enum.Font.GothamBold,
	TextSize = 16,
	TextColor3 = C.text,
	TextXAlignment = Enum.TextXAlignment.Center,
	TextYAlignment = Enum.TextYAlignment.Center,
	ZIndex = 5,
}, maxRow)
addCorner(maxMinus, 8)
addStroke(maxMinus, C.stroke, 0.9, 1)
styleButton(maxMinus, C.buttonPressed, C.badge, C.buttonPressed)

local maxValueLabel = new("TextLabel", {
	Name = "LimitValue",
	BackgroundTransparency = 1,
	AnchorPoint = Vector2.new(1, 0.5),
	Position = UDim2.new(1, -40, 0.5, 0),
	Size = UDim2.fromOffset(32, 26),
	Text = tostring(CFG.LIMIT_DEFAULT),
	Font = Enum.Font.GothamBold,
	TextSize = 12,
	TextColor3 = C.text,
	TextXAlignment = Enum.TextXAlignment.Center,
	TextYAlignment = Enum.TextYAlignment.Center,
	Active = false,
	ZIndex = 5,
}, maxRow)

local maxPlus = new("TextButton", {
	Name = "IncreaseLimit",
	AutoButtonColor = false,
	Active = true,
	AnchorPoint = Vector2.new(1, 0.5),
	Position = UDim2.new(1, -10, 0.5, 0),
	Size = UDim2.fromOffset(26, 26),
	BackgroundColor3 = C.buttonPressed,
	BorderSizePixel = 0,
	Text = "+",
	Font = Enum.Font.GothamBold,
	TextSize = 16,
	TextColor3 = C.text,
	TextXAlignment = Enum.TextXAlignment.Center,
	TextYAlignment = Enum.TextYAlignment.Center,
	ZIndex = 5,
}, maxRow)
addCorner(maxPlus, 8)
addStroke(maxPlus, C.stroke, 0.9, 1)
styleButton(maxPlus, C.buttonPressed, C.badge, C.buttonPressed)

local _, _, storageDescription = createSettingRow(4, 74, "Local Storage", "", 0)
storageDescription.Position = UDim2.fromOffset(10, 23)
storageDescription.Size = UDim2.new(1, -20, 0, 44)
storageDescription.TextSize = 9
storageDescription.TextWrapped = true
storageDescription.TextYAlignment = Enum.TextYAlignment.Top
storageDescription.TextTruncate = Enum.TextTruncate.None

local resetRow, _, resetDescription = createSettingRow(5, 48, "Reset Saved Positions", "Delete every saved position.", 64)

local resetButton = new("TextButton", {
	Name = "ResetPositions",
	AutoButtonColor = false,
	Active = true,
	AnchorPoint = Vector2.new(1, 0.5),
	Position = UDim2.new(1, -10, 0.5, 0),
	Size = UDim2.fromOffset(54, 28),
	BackgroundColor3 = C.dangerBg,
	BorderSizePixel = 0,
	Text = "Reset",
	Font = Enum.Font.GothamBold,
	TextSize = 10,
	TextColor3 = C.danger,
	TextXAlignment = Enum.TextXAlignment.Center,
	TextYAlignment = Enum.TextYAlignment.Center,
	ZIndex = 5,
}, resetRow)
addCorner(resetButton, 9)
addStroke(resetButton, C.danger, 0.6, 1)
styleButton(resetButton, C.dangerBg, C.dangerHover, C.dangerBg)

settingsScroll.CanvasSize = UDim2.fromOffset(0, 300)

--------------------------------------------------------------------------------
-- 7. Dialog GUI: confirmation + rename
--------------------------------------------------------------------------------

local dialogsGui = new("ScreenGui", {
	Name = "TeleportManagerDialogs",
	ResetOnSpawn = false,
	ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets,
	DisplayOrder = 1040,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	Enabled = true,
}, guiParent)

local function createDialogShell(name, maxWidth, height, radius)
	local overlay = new("Frame", {
		Name = name,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.fromScale(1, 1),
		Visible = false,
		Active = false,
		ZIndex = 2,
	}, dialogsGui)

	local scrim = new("TextButton", {
		Name = "Scrim",
		AutoButtonColor = false,
		Active = true,
		BackgroundColor3 = C.scrim,
		BackgroundTransparency = 0.46,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.fromScale(1, 1),
		Text = "",
		ZIndex = 1,
	}, overlay)

	local root = new("CanvasGroup", {
		Name = name .. "Card",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(maxWidth, height),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		GroupTransparency = 1,
		ClipsDescendants = false,
		Active = true,
		ZIndex = 2,
	}, overlay)
	local scaleObject = new("UIScale", { Scale = 1 }, root)

	local shadow = new("Frame", {
		Name = "Shadow",
		BackgroundColor3 = C.black,
		BackgroundTransparency = 0.58,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 7),
		Size = UDim2.new(1, 0, 1, 0),
		Active = false,
		ZIndex = 1,
	}, root)
	addCorner(shadow, radius + 2)

	local surface = new("Frame", {
		Name = "Surface",
		BackgroundColor3 = C.panel,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.fromScale(1, 1),
		Active = true,
		ClipsDescendants = true,
		ZIndex = 2,
	}, root)
	addCorner(surface, radius)
	addStroke(surface, C.stroke, CFG.STROKE_TRANSPARENCY, 1)

	return {
		name = name,
		overlay = overlay,
		scrim = scrim,
		root = root,
		scale = scaleObject,
		surface = surface,
		anim = {},
		token = 0,
		maxWidth = maxWidth,
		height = height,
	}
end

-- Confirmation dialog --------------------------------------------------------
local confirmDialog = createDialogShell("ConfirmDialog", 360, 190, 16)

local confirmTitle = new("TextLabel", {
	Name = "Title",
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(16, 14),
	Size = UDim2.new(1, -32, 0, 22),
	Text = "Confirm",
	Font = Enum.Font.GothamBold,
	TextSize = 14,
	TextColor3 = C.text,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextYAlignment = Enum.TextYAlignment.Center,
	TextTruncate = Enum.TextTruncate.AtEnd,
	Active = false,
	ZIndex = 4,
}, confirmDialog.surface)

local confirmMessage = new("TextLabel", {
	Name = "Message",
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(16, 40),
	Size = UDim2.new(1, -32, 0, 58),
	Text = "",
	Font = Enum.Font.Gotham,
	TextSize = 11,
	TextColor3 = C.muted,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextYAlignment = Enum.TextYAlignment.Top,
	TextWrapped = true,
	Active = false,
	ZIndex = 4,
}, confirmDialog.surface)

local confirmCancelButton = new("TextButton", {
	Name = "Cancel",
	AutoButtonColor = false,
	Active = true,
	AnchorPoint = Vector2.new(1, 1),
	Position = UDim2.new(1, -120, 1, -14),
	Size = UDim2.fromOffset(92, 34),
	BackgroundColor3 = C.button,
	BorderSizePixel = 0,
	Text = "Cancel",
	Font = Enum.Font.GothamBold,
	TextSize = 11,
	TextColor3 = C.text,
	TextXAlignment = Enum.TextXAlignment.Center,
	TextYAlignment = Enum.TextYAlignment.Center,
	ZIndex = 4,
}, confirmDialog.surface)
addCorner(confirmCancelButton, 10)
addStroke(confirmCancelButton, C.stroke, CFG.STROKE_TRANSPARENCY, 1)
styleButton(confirmCancelButton, C.button, C.buttonPressed, C.badge)

local confirmOkButton = new("TextButton", {
	Name = "Confirm",
	AutoButtonColor = false,
	Active = true,
	AnchorPoint = Vector2.new(1, 1),
	Position = UDim2.new(1, -16, 1, -14),
	Size = UDim2.fromOffset(96, 34),
	BackgroundColor3 = C.accent,
	BorderSizePixel = 0,
	Text = "Confirm",
	Font = Enum.Font.GothamBold,
	TextSize = 11,
	TextColor3 = C.panel,
	TextXAlignment = Enum.TextXAlignment.Center,
	TextYAlignment = Enum.TextYAlignment.Center,
	ZIndex = 4,
}, confirmDialog.surface)
addCorner(confirmOkButton, 10)
addStroke(confirmOkButton, C.stroke, 0.7, 1)
styleButton(confirmOkButton, C.accent, C.accentBright, C.accent)

-- Rename dialog --------------------------------------------------------------
local renameDialog = createDialogShell("RenameDialog", 360, 198, 16)

new("TextLabel", {
	Name = "Title",
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(16, 13),
	Size = UDim2.new(1, -32, 0, 20),
	Text = "Rename Position",
	Font = Enum.Font.GothamBold,
	TextSize = 14,
	TextColor3 = C.text,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextYAlignment = Enum.TextYAlignment.Center,
	Active = false,
	ZIndex = 4,
}, renameDialog.surface)

local renameCaption = new("TextLabel", {
	Name = "Caption",
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(16, 35),
	Size = UDim2.new(1, -32, 0, 14),
	Text = "",
	Font = Enum.Font.Gotham,
	TextSize = 9,
	TextColor3 = C.muted,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextYAlignment = Enum.TextYAlignment.Center,
	TextTruncate = Enum.TextTruncate.AtEnd,
	Active = false,
	ZIndex = 4,
}, renameDialog.surface)

local renameInputFrame = new("Frame", {
	Name = "NameField",
	BackgroundColor3 = C.button,
	BorderSizePixel = 0,
	Position = UDim2.fromOffset(16, 55),
	Size = UDim2.new(1, -32, 0, 38),
	Active = true,
	ZIndex = 4,
}, renameDialog.surface)
addCorner(renameInputFrame, 10)
local renameInputStroke = addStroke(renameInputFrame, C.stroke, 0.82, 1)

local renameInput = new("TextBox", {
	Name = "NameInput",
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Position = UDim2.fromOffset(10, 0),
	Size = UDim2.new(1, -20, 1, 0),
	Text = "",
	PlaceholderText = "Position name",
	PlaceholderColor3 = C.muted,
	TextColor3 = C.text,
	Font = Enum.Font.Gotham,
	TextSize = 12,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextYAlignment = Enum.TextYAlignment.Center,
	ClearTextOnFocus = false,
	TextEditable = true,
	Active = true,
	ZIndex = 5,
}, renameInputFrame)

local renameError = new("TextLabel", {
	Name = "Error",
	BackgroundTransparency = 1,
	Position = UDim2.fromOffset(16, 98),
	Size = UDim2.new(1, -82, 0, 14),
	Text = "",
	Font = Enum.Font.Gotham,
	TextSize = 9,
	TextColor3 = C.danger,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextYAlignment = Enum.TextYAlignment.Center,
	TextTruncate = Enum.TextTruncate.AtEnd,
	Active = false,
	ZIndex = 4,
}, renameDialog.surface)

local renameCounter = new("TextLabel", {
	Name = "Counter",
	BackgroundTransparency = 1,
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -16, 0, 98),
	Size = UDim2.fromOffset(64, 14),
	Text = "0/" .. tostring(CFG.MAX_NAME_LENGTH),
	Font = Enum.Font.Gotham,
	TextSize = 9,
	TextColor3 = C.muted,
	TextXAlignment = Enum.TextXAlignment.Right,
	TextYAlignment = Enum.TextYAlignment.Center,
	Active = false,
	ZIndex = 4,
}, renameDialog.surface)

local renameCancelButton = new("TextButton", {
	Name = "CancelRename",
	AutoButtonColor = false,
	Active = true,
	AnchorPoint = Vector2.new(1, 1),
	Position = UDim2.new(1, -116, 1, -14),
	Size = UDim2.fromOffset(88, 34),
	BackgroundColor3 = C.button,
	BorderSizePixel = 0,
	Text = "Cancel",
	Font = Enum.Font.GothamBold,
	TextSize = 11,
	TextColor3 = C.text,
	TextXAlignment = Enum.TextXAlignment.Center,
	TextYAlignment = Enum.TextYAlignment.Center,
	ZIndex = 4,
}, renameDialog.surface)
addCorner(renameCancelButton, 10)
addStroke(renameCancelButton, C.stroke, CFG.STROKE_TRANSPARENCY, 1)
styleButton(renameCancelButton, C.button, C.buttonPressed, C.badge)

local renameSaveButton = new("TextButton", {
	Name = "SaveRename",
	AutoButtonColor = false,
	Active = true,
	AnchorPoint = Vector2.new(1, 1),
	Position = UDim2.new(1, -16, 1, -14),
	Size = UDim2.fromOffset(94, 34),
	BackgroundColor3 = C.accent,
	BorderSizePixel = 0,
	Text = "Rename",
	Font = Enum.Font.GothamBold,
	TextSize = 11,
	TextColor3 = C.panel,
	TextXAlignment = Enum.TextXAlignment.Center,
	TextYAlignment = Enum.TextYAlignment.Center,
	ZIndex = 4,
}, renameDialog.surface)
addCorner(renameSaveButton, 10)
addStroke(renameSaveButton, C.stroke, 0.7, 1)
styleButton(renameSaveButton, C.accent, C.accentBright, C.accent)

--------------------------------------------------------------------------------
-- 8. Safe-area sizing, expand / collapse, drag + tap input
--------------------------------------------------------------------------------

local isExpanded = false
local currentPage = "positions"
local anchorPosition = Vector2.new(CFG.INITIAL_POSITION.X, CFG.INITIAL_POSITION.Y)

local activeInput = nil
local activeInputType = nil
local pressStartPosition = Vector2.new(0, 0)
local pressStartAnchorPosition = Vector2.new(0, 0)
local isDragging = false

local panelSizeTween = nil
local contentTween = nil
local positionTween = nil
local buttonColorTween = nil

local function getSafeAreaSize(gui)
	local area = gui and gui.AbsoluteSize
	if area and area.X > 0 and area.Y > 0 then
		return area
	end
	local camera = workspace.CurrentCamera
	return (camera and camera.ViewportSize) or Vector2.new(1280, 720)
end

local floatingActions = nil

local function clampFloatingAction(tile)
	local safeArea = getSafeAreaSize(mainGui)
	local margin = CFG.ACTION_MARGIN
	local maxX = math.max(margin, safeArea.X - CFG.ACTION_WIDTH - margin)
	local maxY = math.max(margin, safeArea.Y - CFG.ACTION_HEIGHT - margin)
	tile.x = math.clamp(tile.x, margin, maxX)
	tile.y = math.clamp(tile.y, margin, maxY)
	tile.widget.Position = UDim2.fromOffset(tile.x, tile.y)
end

local function layoutFloatingActions(initial)
	if not floatingActions then
		return
	end
	local safeArea = getSafeAreaSize(mainGui)
	local margin = CFG.ACTION_MARGIN
	local maxX = math.max(margin, safeArea.X - CFG.ACTION_WIDTH - margin)
	local maxY = math.max(margin, safeArea.Y - CFG.ACTION_HEIGHT - margin)
	if initial then
		floatingActions.set.x = maxX
		floatingActions.set.y = maxY
		floatingActions.teleport.x = maxX
		floatingActions.teleport.y = math.max(margin, maxY - CFG.ACTION_HEIGHT - CFG.ACTION_GAP)
	end
	clampFloatingAction(floatingActions.set)
	clampFloatingAction(floatingActions.teleport)
end

local function getExpandedSize()
	local safeArea = getSafeAreaSize(mainGui)
	local available = safeArea - Vector2.new(CFG.EDGE_PADDING * 2, CFG.EDGE_PADDING * 2)
	return Vector2.new(
		math.max(CFG.BUTTON_SIZE, math.min(CFG.PANEL_WIDTH, available.X)),
		math.max(CFG.BUTTON_SIZE, math.min(CFG.PANEL_MAX_HEIGHT, available.Y))
	)
end

local function getFootprint(expandedState)
	if expandedState then
		return getExpandedSize()
	end
	return Vector2.new(CFG.BUTTON_SIZE, CFG.BUTTON_SIZE)
end

local function clampAnchorPosition(position, expandedState)
	local footprint = getFootprint(expandedState)
	local safeArea = getSafeAreaSize(mainGui)
	local maxX = math.max(CFG.EDGE_PADDING, safeArea.X - footprint.X - CFG.EDGE_PADDING)
	local maxY = math.max(CFG.EDGE_PADDING, safeArea.Y - footprint.Y - CFG.EDGE_PADDING)
	return Vector2.new(
		math.clamp(position.X, CFG.EDGE_PADDING, maxX),
		math.clamp(position.Y, CFG.EDGE_PADDING, maxY)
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
	local tween = TweenService:Create(mainButton, CFG.BUTTON_FEEDBACK_TWEEN_INFO, {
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

	local duration = shouldExpand and CFG.EXPAND_TIME or CFG.COLLAPSE_TIME
	local tweenInfo = shouldExpand and CFG.EXPAND_TWEEN_INFO or CFG.COLLAPSE_TWEEN_INFO
	local expandedSize = getExpandedSize()
	window.Size = UDim2.fromOffset(expandedSize.X, expandedSize.Y)
	local targetSize = shouldExpand and expandedSize or Vector2.new(CFG.BUTTON_SIZE, CFG.BUTTON_SIZE)

	local goalPosition = clampAnchorPosition(anchorPosition, isExpanded)
	if (goalPosition - anchorPosition).Magnitude > 0.01 then
		tweenWindowPosition(goalPosition, tweenInfo)
	else
		anchorPosition = clampAnchorPosition(anchorPosition, isExpanded)
	end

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

local function isPressInputType(inputType)
	return inputType == Enum.UserInputType.MouseButton1
		or inputType == Enum.UserInputType.Touch
end

local function inputPositionToVector2(input)
	local position = input.Position
	return Vector2.new(position.X, position.Y)
end

local function beginPress(input)
	if activeInput ~= nil then
		return
	end
	if not isPressInputType(input.UserInputType) then
		return
	end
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
		if input.UserInputType ~= Enum.UserInputType.Touch or input ~= activeInput then
			return
		end
		pointerPosition = inputPositionToVector2(input)
	else
		return
	end

	local totalDelta = pointerPosition - pressStartPosition
	if not isDragging then
		if totalDelta.Magnitude < CFG.DRAG_THRESHOLD then
			return
		end
		isDragging = true
	end

	local desiredPosition = clampAnchorPosition(pressStartAnchorPosition + totalDelta, isExpanded)
	tweenWindowPosition(desiredPosition, CFG.DRAG_TWEEN_INFO)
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
		local settledPosition = clampAnchorPosition(anchorPosition, isExpanded)
		tweenWindowPosition(settledPosition, CFG.DRAG_TWEEN_INFO)
	else
		setExpanded(not isExpanded)
	end
end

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
		tweenWindowPosition(settledPosition, CFG.DRAG_TWEEN_INFO)
	end
end

local function showDialogShell(shell)
	shell.token = shell.token + 1
	if not shell.overlay.Visible then
		shell.overlay.Visible = true
		shell.scrim.BackgroundTransparency = 0.82
		shell.root.GroupTransparency = 1
		shell.scale.Scale = 0.92
	end
	cancelTween(shell.anim, "scrim")
	cancelTween(shell.anim, "fade")
	cancelTween(shell.anim, "scale")
	trackTween(shell.anim, "scrim", shell.scrim,
		TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ BackgroundTransparency = 0.46 })
	trackTween(shell.anim, "fade", shell.root,
		TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ GroupTransparency = 0 })
	trackTween(shell.anim, "scale", shell.scale,
		TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
		{ Scale = 1 })
end

local function hideDialogShell(shell)
	if not shell.overlay.Visible then
		return
	end
	shell.token = shell.token + 1
	local token = shell.token
	cancelTween(shell.anim, "scrim")
	cancelTween(shell.anim, "fade")
	cancelTween(shell.anim, "scale")
	local info = TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	trackTween(shell.anim, "scrim", shell.scrim, info, { BackgroundTransparency = 1 })
	trackTween(shell.anim, "fade", shell.root, info, { GroupTransparency = 1 })
	trackTween(shell.anim, "scale", shell.scale, info, { Scale = 0.96 })
	task.delay(0.15, function()
		if shell.token ~= token then
			return
		end
		shell.overlay.Visible = false
		shell.scrim.BackgroundTransparency = 1
		shell.root.GroupTransparency = 1
		shell.scale.Scale = 0.92
	end)
end

local function layoutDialogs()
	local safe = getSafeAreaSize(dialogsGui)
	local width = math.max(160, math.min(360, safe.X - 32))

	confirmDialog.root.Size = UDim2.fromOffset(width, confirmDialog.height)
	confirmDialog.root.Position = UDim2.fromOffset(safe.X * 0.5, safe.Y * 0.5)

	renameDialog.root.Size = UDim2.fromOffset(width, renameDialog.height)
	local renameTop = 60
	if renameTop + renameDialog.height > safe.Y - 8 then
		renameTop = math.max(8, safe.Y - renameDialog.height - 8)
	end
	renameDialog.root.Position = UDim2.fromOffset(safe.X * 0.5, renameTop + renameDialog.height * 0.5)
end

local cameraConnection = nil

local function bindCameraViewport()
	if cameraConnection then
		cameraConnection:Disconnect()
		cameraConnection = nil
	end
	local camera = workspace.CurrentCamera
	if camera then
		cameraConnection = camera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
			local function refresh()
				local expanded = getExpandedSize()
				window.Size = UDim2.fromOffset(expanded.X, expanded.Y)
				if isExpanded and panel.Visible then
					if panelSizeTween then
						panelSizeTween:Cancel()
						panelSizeTween = nil
					end
					panel.Size = UDim2.fromOffset(expanded.X, expanded.Y)
				end
				local goal = clampAnchorPosition(anchorPosition, isExpanded)
				if (goal - anchorPosition).Magnitude > 0.01 and activeInput == nil then
					tweenWindowPosition(goal, CFG.VIEWPORT_TWEEN_INFO)
				end
				layoutFloatingActions(false)
				layoutDialogs()
			end
			refresh()
		end)
	end
end

local function handleViewportChange()
	if activeInput ~= nil then
		return
	end
	local expanded = getExpandedSize()
	window.Size = UDim2.fromOffset(expanded.X, expanded.Y)
	if isExpanded and panel.Visible then
		if panelSizeTween then
			panelSizeTween:Cancel()
			panelSizeTween = nil
		end
		panel.Size = UDim2.fromOffset(expanded.X, expanded.Y)
	end
	local goal = clampAnchorPosition(anchorPosition, isExpanded)
	if (goal - anchorPosition).Magnitude > 0.01 then
		tweenWindowPosition(goal, CFG.VIEWPORT_TWEEN_INFO)
	end
	layoutFloatingActions(false)
	layoutDialogs()
end

mainButton.InputBegan:Connect(beginPress)
UserInputService.InputChanged:Connect(handleInputChanged)
UserInputService.InputEnded:Connect(finishPress)
UserInputService.WindowFocusReleased:Connect(cancelInteraction)
mainGui:GetPropertyChangedSignal("AbsoluteSize"):Connect(handleViewportChange)
dialogsGui:GetPropertyChangedSignal("AbsoluteSize"):Connect(handleViewportChange)
workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
	bindCameraViewport()
	handleViewportChange()
end)

--------------------------------------------------------------------------------
-- 9. Header, settings UI, pages and position list rendering
--------------------------------------------------------------------------------

local rowWidgets = {}
local entryStates = {}
local renderToken = 0
local suppressSearchRender = false

local setPositionFromCharacter
local requestTeleportSelected
local requestResetAll

--------------------------------------------------------------------------------
-- 8b. Separate floating Set Position / Teleport action buttons
--------------------------------------------------------------------------------

local function createFloatingAction(name, buttonName, glyph, labelText, hintText, normalColor, hoverColor, pressColor, foreground, accentColor, strokeTransparency)
	local widget = new("CanvasGroup", {
		Name = name .. "Tile",
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.fromOffset(CFG.ACTION_WIDTH, CFG.ACTION_HEIGHT),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Active = false,
		ZIndex = 20,
	}, mainGui)

	new("Frame", {
		Name = "Shadow",
		BackgroundColor3 = C.black,
		BackgroundTransparency = 0.58,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, 3),
		Size = UDim2.new(1, 0, 1, 0),
		Active = false,
		ZIndex = 21,
	}, widget)

	local surface = new("TextButton", {
		Name = buttonName,
		AutoButtonColor = false,
		Active = true,
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.new(1, 0, 1, 0),
		BackgroundColor3 = normalColor,
		BorderSizePixel = 0,
		Text = "",
		ZIndex = 22,
	}, widget)
	addCorner(surface, 16)
	local outline = addStroke(surface, C.stroke, strokeTransparency, 1)
	new("UIGradient", {
		Name = "SurfaceGradient",
		Color = ColorSequence.new(normalColor:Lerp(Color3.fromRGB(255, 255, 255), 0.12), normalColor),
		Rotation = 35,
	}, surface)

	new("Frame", {
		Name = "AccentRail",
		BackgroundColor3 = accentColor,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(0, 11),
		Size = UDim2.new(0, 3, 1, -22),
		ZIndex = 23,
	}, surface)

	local iconBadge = new("Frame", {
		Name = "IconBadge",
		BackgroundColor3 = accentColor,
		BackgroundTransparency = 0.77,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(10, 10),
		Size = UDim2.fromOffset(38, 38),
		ZIndex = 23,
	}, surface)
	addCorner(iconBadge, 12)
	addStroke(iconBadge, accentColor, 0.62, 1)

	new("TextLabel", {
		Name = "Icon",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(10, 10),
		Size = UDim2.fromOffset(38, 38),
		Text = glyph,
		Font = Enum.Font.GothamBold,
		TextSize = 21,
		TextColor3 = accentColor,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Center,
		Active = false,
		ZIndex = 24,
	}, surface)

	new("TextLabel", {
		Name = "Label",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(57, 10),
		Size = UDim2.new(1, -65, 0, 20),
		Text = labelText,
		Font = Enum.Font.GothamBold,
		TextSize = 12,
		TextColor3 = foreground,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Active = false,
		ZIndex = 24,
	}, surface)
	new("TextLabel", {
		Name = "Hint",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(57, 30),
		Size = UDim2.new(1, -65, 0, 15),
		Text = hintText,
		Font = Enum.Font.GothamMedium,
		TextSize = 9,
		TextColor3 = C.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Active = false,
		ZIndex = 24,
	}, surface)

	local wrapperScale = new("UIScale", { Scale = 1 }, widget)
	local tile = {
		widget = widget,
		button = surface,
		style = styleButton(surface, normalColor, hoverColor, pressColor, true),
		outline = outline,
		accentColor = accentColor,
		x = 0,
		y = 0,
		suppressUntil = 0,
		action = nil,
		dragging = false,
	}
	function tile.setScale(target, duration, style, direction)
		cancelTween(tile, "uiScale")
		trackTween(tile, "uiScale", wrapperScale,
			TweenInfo.new(duration or 0.12, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out),
			{ Scale = target })
	end
	function tile.restScale()
		return tile.style.hovered and 1.04 or 1
	end
	function tile.pulse()
		tile.setScale(0.9, 0.06, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		task.delay(0.07, function()
			if tile.dragging then
				return
			end
			tile.setScale(1.06, 0.12, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
			task.delay(0.13, function()
				if not tile.dragging then
					tile.setScale(tile.restScale(), 0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
				end
			end)
		end)
	end
	surface.MouseEnter:Connect(function()
		if not tile.dragging then
			tile.setScale(1.04, 0.14, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
			trackTween(tile, "outline", outline, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Transparency = 0.38 })
		end
	end)
	surface.MouseLeave:Connect(function()
		if not tile.dragging then
			tile.setScale(1, 0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
			trackTween(tile, "outline", outline, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Transparency = strokeTransparency })
		end
	end)
	return tile
end

floatingActions = {
	set = createFloatingAction(
		"SetPosition", "SetPositionButton", "+", "Set Position", "Save this spot",
		C.button, C.buttonPressed, C.badge, C.text, C.accentBright, CFG.STROKE_TRANSPARENCY
	),
	teleport = createFloatingAction(
		"Teleport", "FloatingTeleportButton", "↗", "Teleport", "Go to selected",
		C.button, C.buttonPressed, C.badge, C.text, C.accent, 0.25
	),
}
floatingActions.set.action = function()
	if setPositionFromCharacter then
		setPositionFromCharacter()
	end
end
floatingActions.teleport.action = function()
	if requestTeleportSelected then
		requestTeleportSelected()
	end
end

local tileDrag = nil

local function tileDragMatchesRelease(drag, input)
	if drag.inputType == Enum.UserInputType.MouseButton1 then
		return input.UserInputType == Enum.UserInputType.MouseButton1
	end
	return input.UserInputType == Enum.UserInputType.Touch and input == drag.input
end

local function beginTilePress(tile, input)
	if tileDrag ~= nil or activeInput ~= nil then
		return
	end
	if not isPressInputType(input.UserInputType) then
		return
	end
	tileDrag = {
		tile = tile,
		input = input,
		inputType = input.UserInputType,
		startPointer = inputPositionToVector2(input),
		startX = tile.x,
		startY = tile.y,
		moved = false,
	}
	tile.dragging = false
	tile.style.pressed = true
	tile.style.apply(false)
	tile.setScale(0.93, 0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
end

local function updateTilePress(input)
	if tileDrag == nil then
		return
	end
	local drag = tileDrag
	local pointer
	if drag.inputType == Enum.UserInputType.MouseButton1 then
		if input.UserInputType ~= Enum.UserInputType.MouseMovement then
			return
		end
		pointer = inputPositionToVector2(input)
	elseif drag.inputType == Enum.UserInputType.Touch then
		if input.UserInputType ~= Enum.UserInputType.Touch or input ~= drag.input then
			return
		end
		pointer = inputPositionToVector2(input)
	else
		return
	end

	local delta = pointer - drag.startPointer
	if not drag.moved then
		if delta.Magnitude < CFG.DRAG_THRESHOLD then
			return
		end
		drag.moved = true
		drag.tile.dragging = true
		drag.tile.setScale(1.05, 0.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	end
	local tile = drag.tile
	tile.x = drag.startX + delta.X
	tile.y = drag.startY + delta.Y
	clampFloatingAction(tile)
end

local function finishTilePress(input, cancelled)
	if tileDrag == nil then
		return
	end
	local drag = tileDrag
	if not cancelled and not tileDragMatchesRelease(drag, input) then
		return
	end
	tileDrag = nil
	local tile = drag.tile
	tile.dragging = false
	tile.style.pressed = false
	tile.style.apply(false)
	clampFloatingAction(tile)
	tile.setScale(tile.restScale(), 0.16, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	if cancelled then
		return
	end
	tile.suppressUntil = os.clock() + 0.25
	if not drag.moved and tile.action then
		tile.pulse()
		tile.action()
	end
end

for _, tile in ipairs({ floatingActions.set, floatingActions.teleport }) do
	tile.button.InputBegan:Connect(function(input)
		beginTilePress(tile, input)
	end)
	tile.button.Activated:Connect(function()
		if activeInput ~= nil or tileDrag ~= nil then
			return
		end
		if os.clock() < tile.suppressUntil then
			return
		end
		if tile.action then
			tile.pulse()
			tile.action()
		end
	end)
end
UserInputService.InputChanged:Connect(updateTilePress)
UserInputService.InputEnded:Connect(function(input)
	finishTilePress(input, false)
end)
UserInputService.WindowFocusReleased:Connect(function()
	finishTilePress(nil, true)
end)

local function updateHeader()
	local count = #positions
	local limit = settings.maxPositions
	local pinnedCount = 0
	for _, position in ipairs(positions) do
		if position.pinned then
			pinnedCount = pinnedCount + 1
		end
	end
	local text
	if count == 0 then
		text = string.format("No saved positions · limit %d", limit)
	else
		text = string.format("%d of %d saved", count, limit)
		if pinnedCount > 0 then
			text = text .. string.format(" · %d pinned", pinnedCount)
		end
		if count > limit then
			text = text .. " · over limit"
		end
	end
	subheading.Text = text
end

local function updateListLayout()
	local hasPositions = #positions > 0
	searchBox.Visible = hasPositions
	if not hasPositions then
		searchClearButton.Visible = false
		listArea.Position = UDim2.fromOffset(4, 44)
		listArea.Size = UDim2.new(1, -8, 1, -76)
	else
		listArea.Position = UDim2.fromOffset(4, 80)
		listArea.Size = UDim2.new(1, -8, 1, -110)
	end
end

local function updateSettingsUI()
	if soundToggle then
		soundToggle:set(settings.soundEnabled == true, true)
	end
	if confirmToggle then
		confirmToggle:set(settings.confirmTeleport == true, true)
	end
	if maxValueLabel then
		maxValueLabel.Text = tostring(settings.maxPositions)
	end
	if maxDescription then
		if #positions > settings.maxPositions then
			maxDescription.Text = string.format("%d saved · limit %d (existing kept)", #positions, settings.maxPositions)
		else
			maxDescription.Text = string.format("%d saved · limit %d", #positions, settings.maxPositions)
		end
	end
	if maxMinus and maxPlus then
		maxMinus.TextColor3 = settings.maxPositions <= CFG.LIMIT_MIN and C.muted or C.text
		maxPlus.TextColor3 = settings.maxPositions >= CFG.LIMIT_MAX and C.muted or C.text
	end

	local hasPositions = #positions > 0
	if resetButton then
		resetButton.Active = hasPositions
		resetButton.TextColor3 = hasPositions and C.danger or C.muted
		resetButton.BackgroundColor3 = hasPositions and C.dangerBg or C.button
		resetButton.BackgroundTransparency = hasPositions and 0 or 0.4
	end
	if resetRow and resetDescription then
		resetRow.Active = false
		if hasPositions then
			resetDescription.Text = string.format("Permanently delete all %d saved position%s.", #positions, #positions == 1 and "" or "s")
		else
			resetDescription.Text = "No saved positions to reset."
		end
	end
	if storageDescription then
		storageDescription.Text = buildStorageSummary()
	end
	updateHeader()
end

local function addRowHighlight(row)
	local selected = false
	local hovered = false
	local anim = {}
	local function apply(instant)
		local color, transparency
		if selected then
			color = C.accent
			transparency = hovered and 0.78 or CFG.ROW_SELECTED_TRANSPARENCY
		else
			color = C.row
			transparency = hovered and CFG.ROW_HOVER_TRANSPARENCY or CFG.ROW_BACKGROUND_TRANSPARENCY
		end
		if instant then
			cancelTween(anim, "highlight")
			row.BackgroundColor3 = color
			row.BackgroundTransparency = transparency
		else
			trackTween(anim, "highlight", row,
				TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ BackgroundColor3 = color, BackgroundTransparency = transparency })
		end
	end
	row.MouseEnter:Connect(function()
		hovered = true
		apply(false)
	end)
	row.MouseLeave:Connect(function()
		hovered = false
		apply(false)
	end)
	return function(isSelected, instant)
		selected = isSelected == true
		apply(instant)
	end
end

local selectPositionById
local togglePinForPosition
local requestTeleportForPosition
local openRenameDialogFor
local openDeleteDialogFor

local function makeRowActionButton(parent, name, glyph, fontSize, column, rowIndex, textColor)
	local x = column == 1 and -38 or -6
	local y = rowIndex == 1 and 6 or 30
	local button = new("TextButton", {
		Name = name,
		AutoButtonColor = false,
		Active = true,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, x, 0, y),
		Size = UDim2.fromOffset(28, 22),
		BackgroundColor3 = C.button,
		BorderSizePixel = 0,
		Text = glyph,
		Font = Enum.Font.GothamBold,
		TextSize = fontSize,
		TextColor3 = textColor or C.text,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Center,
		ZIndex = 5,
	}, parent)
	addCorner(button, 8)
	addStroke(button, C.stroke, 0.9, 1)
	styleButton(button, C.button, C.buttonPressed, C.badge)
	return button
end

local function createPositionRow(item)
	local position = item.position
	local number = item.number
	local positionId = position.id

	local row = new("TextButton", {
		Name = "PositionRow",
		AutoButtonColor = false,
		Active = true,
		BackgroundColor3 = C.row,
		BackgroundTransparency = CFG.ROW_BACKGROUND_TRANSPARENCY,
		BorderSizePixel = 0,
		Size = UDim2.new(1, -8, 0, CFG.ROW_HEIGHT),
		LayoutOrder = number,
		Text = "",
		ClipsDescendants = false,
		ZIndex = 3,
	}, positionScroll)
	addCorner(row, 10)
	addStroke(row, C.stroke, 0.9, 1)

	local setRowSelected = addRowHighlight(row)

	local radio = new("Frame", {
		Name = "Selection",
		BackgroundColor3 = C.accent,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(10, 16),
		Size = UDim2.fromOffset(24, 24),
		Active = false,
		ZIndex = 4,
	}, row)
	addCorner(radio, 12)
	local radioStroke = addStroke(radio, C.stroke, 0.5, 1)

	local check = new("TextLabel", {
		Name = "Check",
		BackgroundTransparency = 1,
		Position = UDim2.fromScale(0, 0),
		Size = UDim2.fromScale(1, 1),
		Text = "✓",
		Font = Enum.Font.GothamBold,
		TextSize = 12,
		TextColor3 = C.panel,
		TextTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Center,
		Active = false,
		ZIndex = 5,
	}, radio)

	new("TextLabel", {
		Name = "PositionName",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(42, 7),
		Size = UDim2.new(1, -120, 0, 18),
		Text = position.name,
		Font = Enum.Font.GothamBold,
		TextSize = 12,
		TextColor3 = C.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Active = false,
		ZIndex = 4,
	}, row)

	new("TextLabel", {
		Name = "Coordinates",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(42, 26),
		Size = UDim2.new(1, -120, 0, 16),
		Text = string.format("X %.1f  Y %.1f  Z %.1f", position.coordinates.x, position.coordinates.y, position.coordinates.z),
		Font = Enum.Font.Gotham,
		TextSize = 9,
		TextColor3 = C.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Active = false,
		ZIndex = 4,
	}, row)

	local pinButton = makeRowActionButton(row, "Pin", position.pinned and "★" or "☆", 13, 1, 1, position.pinned and C.accent or C.muted)
	local teleportButton = makeRowActionButton(row, "Teleport", "→", 14, 2, 1, C.accent)
	local renameButton = makeRowActionButton(row, "Rename", "Aa", 10, 1, 2)
	local deleteButton = makeRowActionButton(row, "Delete", "×", 15, 2, 2, C.danger)

	local function applySelection(selected, instant)
		selected = selected == true
		setRowSelected(selected, instant)
		if selected then
			radio.BackgroundTransparency = 0
			radioStroke.Transparency = 1
			check.TextTransparency = 0
		else
			radio.BackgroundTransparency = 1
			radioStroke.Transparency = 0.5
			check.TextTransparency = 1
		end
	end

	row.Activated:Connect(function()
		selectPositionById(positionId)
	end)
	pinButton.Activated:Connect(function()
		togglePinForPosition(positionId)
	end)
	teleportButton.Activated:Connect(function()
		requestTeleportForPosition(positionId)
	end)
	renameButton.Activated:Connect(function()
		local current = findPosition(positionId)
		if current then
			openRenameDialogFor(current)
		else
			notify("error", "Invalid Position!", "That saved position no longer exists.", 2.4)
		end
	end)
	deleteButton.Activated:Connect(function()
		local current = findPosition(positionId)
		if current then
			openDeleteDialogFor(current)
		else
			notify("error", "Invalid Position!", "That saved position no longer exists.", 2.4)
		end
	end)

	applySelection(selectedId == positionId, true)
	entryStates[positionId] = { setSelected = applySelection, row = row }
	rowWidgets[#rowWidgets + 1] = row
	return row
end

local function updateManagerHint(matchCount)
	if #positions == 0 then
		managerHint.Text = "Tap Set Position to begin"
	elseif searchQuery ~= "" then
		if matchCount == nil then
			local query = nameKey(searchQuery)
			matchCount = 0
			for _, position in ipairs(positions) do
				if string.find(nameKey(position.name), query, 1, true) then
					matchCount = matchCount + 1
				end
			end
		end
		managerHint.Text = string.format("%d match%s", matchCount, matchCount == 1 and "" or "es")
	else
		local selectedPosition = getSelectedPosition()
		local selectedNumber = selectedPosition and getPositionNumber(selectedPosition.id)
		if selectedNumber then
			managerHint.Text = string.format("Selected · No. %d", selectedNumber)
		else
			managerHint.Text = "Tap a row to select"
		end
	end
end

local function renderPositions(mode)
	renderToken = renderToken + 1
	local token = renderToken

	local previousCanvasY = 0
	if mode == "preserve" then
		local ok, currentY = pcall(function()
			return positionScroll.CanvasPosition.Y
		end)
		if ok and type(currentY) == "number" then
			previousCanvasY = currentY
		end
	end

	for _, widget in ipairs(rowWidgets) do
		if widget and widget.Parent then
			widget:Destroy()
		end
	end
	rowWidgets = {}
	entryStates = {}

	updateListLayout()
	updateHeader()

	local ordered = buildOrderedList()
	local filtered = {}
	local query = nameKey(searchQuery)
	for _, item in ipairs(ordered) do
		if query == "" or string.find(nameKey(item.position.name), query, 1, true) then
			filtered[#filtered + 1] = item
		end
	end

	local hasAny = #positions > 0
	local hasMatches = #filtered > 0
	positionScroll.Visible = hasMatches
	emptyState.Visible = not hasMatches

	if not hasMatches then
		if not hasAny then
			emptyGlyph.Text = "◎"
			emptyGlyph.TextSize = 23
			emptyTitle.Text = "No saved positions yet"
			emptyDescription.Text = "Tap Set Position above to save where you stand."
		else
			emptyGlyph.Text = "?"
			emptyGlyph.TextSize = 20
			emptyTitle.Text = "No matches found"
			emptyDescription.Text = string.format('Nothing matches "%s". Try another name.', truncateCharacters(searchQuery, 22))
		end
	end

	for _, item in ipairs(filtered) do
		createPositionRow(item)
	end

	for positionId, state in pairs(entryStates) do
		state.setSelected(positionId == selectedId, true)
	end

	local entryCount = #filtered
	updateManagerHint(entryCount)
	local contentHeight = 0
	if entryCount > 0 then
		contentHeight = entryCount * CFG.ROW_HEIGHT + (entryCount - 1) * CFG.ROW_GAP + 12
	end
	positionScroll.CanvasSize = UDim2.fromOffset(0, contentHeight)

	task.defer(function()
		if token ~= renderToken or not positionScroll.Parent then
			return
		end
		local viewportHeight = positionScroll.AbsoluteSize.Y
		local maximumScroll = math.max(0, contentHeight - viewportHeight)
		local targetY = previousCanvasY
		if mode == "top" then
			targetY = 0
		elseif mode == "bottom" then
			targetY = maximumScroll
		else
			targetY = clamp(previousCanvasY, 0, maximumScroll)
		end
		positionScroll.CanvasPosition = Vector2.new(0, targetY)
	end)
end

selectPositionById = function(positionId)
	local position, index = findPosition(positionId)
	if not position or not index then
		return
	end
	if selectedId == positionId then
		return
	end
	selectedId = positionId
	for id, state in pairs(entryStates) do
		state.setSelected(id == selectedId, false)
	end
	updateManagerHint(nil)
	persistData()
	local number = getPositionNumber(positionId) or index
	notify("info", "Position Selected!", string.format("No. %d · %s", number, position.name), 2.1)
end

togglePinForPosition = function(positionId)
	local position, index = findPosition(positionId)
	if not position or not index then
		return
	end
	position.pinned = not position.pinned
	local saved = persistData()

	updateSettingsUI()
	renderPositions("preserve")

	local newNumber = getPositionNumber(positionId) or index
	if saved then
		local title = position.pinned and "Position Pinned!" or "Position Unpinned!"
		local tail = position.pinned and "moved to the top." or "moved below pinned positions."
		notify("success", title, string.format("No. %d · %s — %s", newNumber, position.name, tail), 2.4)
	else
		notify("error", "Failed to Save Position!", "The pin change is kept for this session only.", 2.8)
	end
end

--------------------------------------------------------------------------------
-- 10. Settings callbacks, page switching and search
--------------------------------------------------------------------------------

local function changeMaxPositions(delta)
	local newLimit = clamp(settings.maxPositions + delta, CFG.LIMIT_MIN, CFG.LIMIT_MAX)
	if newLimit == settings.maxPositions then
		return
	end
	settings.maxPositions = newLimit
	updateSettingsUI()
	local ok = persistData()
	if not ok then
		notify("error", "Failed to Save Settings!", "The new limit is active for this session only.", 2.8)
	end
end

soundToggle.onChanged = function(value)
	settings.soundEnabled = value
	updateSettingsUI()
	local ok = persistData()
	if value then
		playNotificationSound("info", true)
	end
	if not ok then
		notify("error", "Failed to Save Settings!", "The sound preference is active for this session only.", 2.8)
	end
end

confirmToggle.onChanged = function(value)
	settings.confirmTeleport = value
	updateSettingsUI()
	local ok = persistData()
	if not ok then
		notify("error", "Failed to Save Settings!", "The teleport confirmation setting is active for this session only.", 2.8)
	end
end

maxMinus.Activated:Connect(function()
	changeMaxPositions(-CFG.LIMIT_STEP)
end)
maxPlus.Activated:Connect(function()
	changeMaxPositions(CFG.LIMIT_STEP)
end)

searchInput:GetPropertyChangedSignal("Text"):Connect(function()
	if suppressSearchRender then
		return
	end
	searchQuery = trim(searchInput.Text or "")
	searchClearButton.Visible = #searchQuery > 0
	renderPositions("top")
end)

searchClearButton.Activated:Connect(function()
	if suppressSearchRender then
		return
	end
	suppressSearchRender = true
	searchInput.Text = ""
	suppressSearchRender = false
	searchQuery = ""
	searchClearButton.Visible = false
	renderPositions("top")
end)

local function showPage(page)
	currentPage = page
	local showPositions = page == "positions"
	pageButton.Text = showPositions and "SET" or "BACK"
	if showPositions then
		renderPositions("preserve")
	else
		pcall(function()
			searchInput:ReleaseFocus()
		end)
		updateSettingsUI()
	end

	local width = math.max(120, content.AbsoluteSize.X)
	local headerY = CFG.HEADER_HEIGHT
	local token = (CFG.pageToken or 0) + 1
	CFG.pageToken = token
	local tweens = CFG.pageTweens or {}
	CFG.pageTweens = tweens
	for key, tween in pairs(tweens) do
		pcall(function()
			tween:Cancel()
		end)
		tweens[key] = nil
	end

	local outgoing = showPositions and settingsPage or positionsPage
	local incoming = showPositions and positionsPage or settingsPage
	local outgoingTarget = showPositions and width or -width
	local incomingStart = showPositions and -width or width

	positionsPage.Visible = true
	settingsPage.Visible = true
	outgoing.Position = UDim2.fromOffset(0, headerY)
	incoming.Position = UDim2.fromOffset(incomingStart, headerY)

	local outgoingTween = TweenService:Create(
		outgoing,
		CFG.PAGE_TWEEN_INFO,
		{ Position = UDim2.fromOffset(outgoingTarget, headerY) }
	)
	local incomingTween = TweenService:Create(
		incoming,
		CFG.PAGE_TWEEN_INFO,
		{ Position = UDim2.fromOffset(0, headerY) }
	)
	tweens.outgoing = outgoingTween
	tweens.incoming = incomingTween

	outgoingTween.Completed:Connect(function(playbackState)
		if token ~= CFG.pageToken then
			return
		end
		if playbackState == Enum.PlaybackState.Completed then
			outgoing.Visible = false
			outgoing.Position = UDim2.fromOffset(0, headerY)
		end
	end)
	incomingTween.Completed:Connect(function(playbackState)
		if token ~= CFG.pageToken then
			return
		end
		if playbackState == Enum.PlaybackState.Completed then
			incoming.Position = UDim2.fromOffset(0, headerY)
		end
	end)
	outgoingTween:Play()
	incomingTween:Play()
end

pageButton.Activated:Connect(function()
	if activeInput then
		return
	end
	if currentPage == "positions" then
		showPage("settings")
	else
		showPage("positions")
	end
end)

teleportSelectedButton.Activated:Connect(function()
	if activeInput then
		return
	end
	requestTeleportSelected()
end)

resetButton.Activated:Connect(function()
	if not resetButton.Active then
		return
	end
	if requestResetAll then
		requestResetAll()
	end
end)

--------------------------------------------------------------------------------
-- 11. Dialogs: confirm + rename
--------------------------------------------------------------------------------

local activeConfirm = nil
local activeRename = nil

local function openConfirmDialog(config)
	config = config or {}
	activeConfirm = { onConfirm = config.onConfirm }
	confirmTitle.Text = tostring(config.title or "Confirm")
	confirmMessage.Text = tostring(config.message or "Are you sure?")
	confirmOkButton.Text = tostring(config.confirmText or "Confirm")
	confirmCancelButton.Text = tostring(config.cancelText or "Cancel")
	layoutDialogs()
	showDialogShell(confirmDialog)
end

local function cancelConfirmDialog()
	activeConfirm = nil
	hideDialogShell(confirmDialog)
end

confirmDialog.scrim.Activated:Connect(function()
	if activeConfirm then
		cancelConfirmDialog()
	end
end)
confirmCancelButton.Activated:Connect(function()
	if activeConfirm then
		cancelConfirmDialog()
	end
end)
confirmOkButton.Activated:Connect(function()
	if not activeConfirm then
		return
	end
	local action = activeConfirm.onConfirm
	activeConfirm = nil
	hideDialogShell(confirmDialog)
	if action then
		local ok, err = xpcall(action, debug.traceback)
		if not ok then
			warn("[TeleportManager] Confirm action failed: " .. tostring(err))
			notify("error", "Teleport Failed!", "The requested action could not be completed.", 2.6)
		end
	end
end)

local function setRenameError(message)
	renameError.Text = message or ""
	renameInputStroke.Transparency = (message and #message > 0) and 0.35 or 0.82
end

local function releaseRenameFocus()
	pcall(function()
		renameInput:ReleaseFocus()
	end)
end

local function cancelRenameDialog()
	activeRename = nil
	releaseRenameFocus()
	hideDialogShell(renameDialog)
end

openRenameDialogFor = function(position)
	if not position then
		return
	end
	local current, index = findPosition(position.id)
	if not current or not index then
		notify("error", "Invalid Position!", "That saved position no longer exists.", 2.4)
		return
	end

	activeRename = { id = current.id }
	local number = getPositionNumber(current.id) or index
	renameCaption.Text = string.format("No. %d · %s", number, current.name)
	renameInput.Text = current.name
	renameCounter.Text = string.format("%d/%d", countCharacters(current.name), CFG.MAX_NAME_LENGTH)
	setRenameError("")

	layoutDialogs()
	showDialogShell(renameDialog)

	task.defer(function()
		if not activeRename or activeRename.id ~= current.id or not renameDialog.overlay.Visible then
			return
		end
		pcall(function()
			renameInput:CaptureFocus()
			renameInput.CursorPosition = #renameInput.Text + 1
		end)
	end)
end

local function submitRename()
	if not activeRename then
		return
	end

	local current = findPosition(activeRename.id)
	if not current then
		activeRename = nil
		releaseRenameFocus()
		hideDialogShell(renameDialog)
		notify("error", "Invalid Position!", "That saved position no longer exists.", 2.4)
		return
	end

	local raw = trim(renameInput.Text or "")
	if raw == "" then
		setRenameError("Enter a position name.")
		return
	end
	if countCharacters(raw) > CFG.MAX_NAME_LENGTH then
		setRenameError(string.format("Use at most %d characters.", CFG.MAX_NAME_LENGTH))
		return
	end

	local cleaned = cleanName(raw, CFG.MAX_NAME_LENGTH)
	if cleaned == "" then
		setRenameError("Enter a position name.")
		return
	end
	if nameExists(cleaned, current.id) then
		setRenameError("That name is already in use.")
		notify("warning", "Position Already Exists!", "Choose a different name.", 2.2)
		return
	end

	local positionId = current.id
	if cleaned == current.name then
		activeRename = nil
		releaseRenameFocus()
		hideDialogShell(renameDialog)
		return
	end

	current.name = cleaned
	local saved = persistData()

	activeRename = nil
	releaseRenameFocus()
	hideDialogShell(renameDialog)

	updateSettingsUI()
	renderPositions("preserve")

	if saved then
		notify("success", "Position Renamed!", string.format("No. %d · %s", getPositionNumber(positionId) or 1, cleaned), 2.4)
	else
		notify("error", "Failed to Save Position!", "The new name is kept for this session only.", 2.8)
	end
end

renameInput:GetPropertyChangedSignal("Text"):Connect(function()
	if not activeRename then
		return
	end
	local text = renameInput.Text or ""
	renameCounter.Text = string.format("%d/%d", countCharacters(text), CFG.MAX_NAME_LENGTH)
	if renameError.Text ~= "" then
		setRenameError("")
	end
end)

renameInput.FocusLost:Connect(function(enterPressed)
	if enterPressed then
		submitRename()
	end
end)

renameDialog.scrim.Activated:Connect(function()
	if activeRename then
		cancelRenameDialog()
	end
end)
renameCancelButton.Activated:Connect(function()
	if activeRename then
		cancelRenameDialog()
	end
end)
renameSaveButton.Activated:Connect(function()
	submitRename()
end)

--------------------------------------------------------------------------------
-- 12. Save position, teleport, delete and reset actions
--------------------------------------------------------------------------------

local function getTeleportRoot()
	local character = LocalPlayer.Character
	if not character or not character.Parent then
		return nil, nil, "Character Not Found!", "Wait for your character to spawn, then try again."
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.Health <= 0 then
		return nil, humanoid, "Character Not Found!", "Your character is respawning. Try again in a moment."
	end

	local root = character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		local primaryPart = character.PrimaryPart
		if primaryPart and primaryPart:IsA("BasePart") then
			root = primaryPart
		else
			return nil, humanoid, "Teleport Failed!", "Your character's root part is unavailable right now."
		end
	end

	return root, humanoid, nil, nil
end

local function performTeleport(position, number)
	if not position or type(position.coordinates) ~= "table" then
		notify("error", "Invalid Position!", "This saved position has invalid coordinates.", 2.8)
		return false
	end

	local x = position.coordinates.x
	local y = position.coordinates.y
	local z = position.coordinates.z
	if not (isStoredCoordinate(x) and isStoredCoordinate(y) and isStoredCoordinate(z)) then
		notify("error", "Invalid Position!", "This saved position has invalid coordinates. Replace or delete it.", 2.8)
		return false
	end

	local root, _, errorTitle, errorDescription = getTeleportRoot()
	if not root then
		notify("error", errorTitle or "Character Not Found!", errorDescription or "Wait for your character to spawn, then try again.", 2.7)
		return false
	end

	local target = Vector3.new(x, y, z)
	notify("info", "Teleporting...", string.format("To No. %d · %s", number, position.name), 1.3)

	local didTeleport, failure = pcall(function()
		local character = LocalPlayer.Character
		if not character or not character.Parent then
			error("character no longer available")
		end

		local activeHumanoid = character:FindFirstChildOfClass("Humanoid")
		if activeHumanoid and activeHumanoid.Health <= 0 then
			error("character is respawning")
		end

		local freshRoot = character:FindFirstChild("HumanoidRootPart")
		if not freshRoot or not freshRoot:IsA("BasePart") then
			local primaryPart = character.PrimaryPart
			if primaryPart and primaryPart:IsA("BasePart") then
				freshRoot = primaryPart
			else
				error("root part unavailable")
			end
		end

		if activeHumanoid and activeHumanoid.Sit then
			pcall(function()
				activeHumanoid.Sit = false
			end)
		end

		local currentCFrame = freshRoot.CFrame
		local rotation = currentCFrame - currentCFrame.Position

		pcall(function()
			freshRoot.AssemblyLinearVelocity = Vector3.zero
			freshRoot.AssemblyAngularVelocity = Vector3.zero
		end)

		freshRoot.CFrame = CFrame.new(x, y, z) * rotation
	end)

	if not didTeleport then
		warn("[TeleportManager] Teleport failed: " .. tostring(failure))
		notify("error", "Teleport Failed!", "The teleport could not be completed. Please try again.", 2.8)
		return false
	end

	notify("success", "Teleport Successful!", string.format("No. %d · %s", number, position.name), 2.5)
	return true
end

local function executeTeleportForId(positionId, closeOnSuccess)
	local position, index = findPosition(positionId)
	if not position or not index then
		notify("error", "Invalid Position!", "That saved position no longer exists.", 2.6)
		return
	end
	local number = getPositionNumber(positionId) or index
	if performTeleport(position, number) then
		if closeOnSuccess then
			setExpanded(false)
		end
	end
end

local function teleportConfirmationFor(positionId, closeOnSuccess)
	local position, index = findPosition(positionId)
	if not position or not index then
		notify("error", "Invalid Position!", "That saved position no longer exists.", 2.6)
		return
	end
	if not settings.confirmTeleport then
		executeTeleportForId(positionId, closeOnSuccess)
		return
	end

	local number = getPositionNumber(positionId) or index
	openConfirmDialog({
		title = "Teleport Now?",
		message = string.format("Teleport to No. %d · %s?", number, position.name),
		confirmText = "Teleport",
		cancelText = "Cancel",
		onConfirm = function()
			executeTeleportForId(positionId, closeOnSuccess)
		end,
	})
end

requestTeleportForPosition = function(positionId)
	teleportConfirmationFor(positionId, true)
end

requestTeleportSelected = function()
	local position, index = getSelectedPosition()
	if not position or not index then
		if selectedId ~= nil then
			selectedId = nil
			persistData()
		end
		notify("warning", "No Position Selected!", "Tap a saved position in the list first.", 2.7)
		return
	end
	teleportConfirmationFor(position.id, true)
end

setPositionFromCharacter = function()
	if #positions >= settings.maxPositions then
		notify(
			"warning",
			"Maximum Positions Reached!",
			string.format("Limit is %d. Delete a position or raise the limit in Settings.", settings.maxPositions),
			2.8
		)
		return
	end

	local root, _, errorTitle, errorDescription = getTeleportRoot()
	if not root then
		notify("error", errorTitle or "Character Not Found!", errorDescription or "Wait for your character to spawn, then try again.", 2.7)
		return
	end

	local currentPosition = root.Position
	local x, y, z = currentPosition.X, currentPosition.Y, currentPosition.Z
	if not (isStoredCoordinate(x) and isStoredCoordinate(y) and isStoredCoordinate(z)) then
		notify("error", "Invalid Position!", "Your current coordinates are outside the supported range.", 2.7)
		return
	end

	local id = generateId()
	local newPosition = {
		id = id,
		name = generateUniqueName(),
		pinned = false,
		coordinates = { x = x, y = y, z = z },
		createdAt = os.time(),
	}
	positions[#positions + 1] = newPosition
	selectedId = id

	local number = getPositionNumber(id) or #positions
	local saved = persistData()

	updateSettingsUI()
	renderPositions("bottom")

	if saved then
		notify("success", "Position Saved!", string.format("No. %d · %s saved and selected.", number, newPosition.name), 2.6)
	else
		notify("error", "Failed to Save Position!", "Saved for this session only; local file storage is unavailable.", 3.0)
	end
end

openDeleteDialogFor = function(position)
	if not position then
		return
	end
	local current, index = findPosition(position.id)
	if not current or not index then
		notify("error", "Invalid Position!", "That saved position no longer exists.", 2.4)
		return
	end

	local positionId = current.id
	local number = getPositionNumber(positionId) or index
	openConfirmDialog({
		title = "Delete Position?",
		message = string.format("No. %d · %s will be permanently removed. This cannot be undone.", number, current.name),
		confirmText = "Delete",
		cancelText = "Cancel",
		onConfirm = function()
			local target, targetIndex = findPosition(positionId)
			if not target or not targetIndex then
				notify("error", "Invalid Position!", "That position was already removed.", 2.4)
				return
			end
			local oldName = target.name
			local oldNumber = getPositionNumber(positionId) or targetIndex
			table.remove(positions, targetIndex)
			if selectedId == positionId then
				selectedId = nil
			end
			local saved = persistData()
			updateSettingsUI()
			renderPositions("preserve")
			if saved then
				notify("success", "Position Deleted!", string.format("No. %d · %s removed.", oldNumber, oldName), 2.4)
			else
				notify("error", "Failed to Save Position!", "Deleted for this session only; local file storage was not updated.", 3.0)
			end
		end,
	})
end

requestResetAll = function()
	if #positions == 0 then
		notify("info", "Nothing to Reset", "There are no saved positions to remove.", 2.0)
		return
	end
	local total = #positions
	openConfirmDialog({
		title = "Reset Saved Positions?",
		message = string.format("Permanently delete all %d saved position%s and clear the current selection? This cannot be undone.", total, total == 1 and "" or "s"),
		confirmText = "Reset All",
		cancelText = "Cancel",
		onConfirm = function()
			local removedCount = #positions
			positions = {}
			selectedId = nil
			local saved = persistData()
			updateSettingsUI()
			renderPositions("top")
			if saved then
				notify("success", "Positions Reset!", string.format("All %d saved position%s removed.", removedCount, removedCount == 1 and "" or "s"), 2.6)
			else
				notify("error", "Failed to Save Position!", "All positions were cleared for this session only; local file storage was not updated.", 3.0)
			end
		end,
	})
end

--------------------------------------------------------------------------------
-- 13. Startup
--------------------------------------------------------------------------------

anchorPosition = clampAnchorPosition(CFG.INITIAL_POSITION, false)
window.Position = UDim2.fromOffset(anchorPosition.X, anchorPosition.Y)
layoutFloatingActions(true)
refreshPanelSize(false)
layoutDialogs()
updateSettingsUI()
updateListLayout()
renderPositions("top")
bindCameraViewport()

notify("info", "Loading Saved Positions...", "Reading local teleport data.", 1.7)
loadPersistedData()

updateSettingsUI()
updateListLayout()
renderPositions("top")
layoutDialogs()

local noticeKind, noticeTitle, noticeDescription = startupStorageNotice()
if noticeKind then
	notify(noticeKind, noticeTitle, noticeDescription, 3.0)
end

print(string.format(
	"[TeleportManager] Ready - %d saved position%s, storage: %s",
	#positions,
	#positions == 1 and "" or "s",
	storage.statusText or storage.status
))
