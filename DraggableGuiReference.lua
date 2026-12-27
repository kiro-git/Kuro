--[[
    DRAGGABLE + EXPANDABLE GUI REFERENCE
    ====================================
    A compact, reusable Roblox GUI reference built around one square button.

      • The button is BOTH the expand button and the minimize button.
      • The same button is the ONLY drag handle.
      • Pressing / tapping the button toggles the panel.
      • Pressing and moving at least DRAG_THRESHOLD pixels drags the whole GUI.
      • The panel grows from the button's top-left corner toward the right
        and the bottom, with the button staying pinned on top of that corner.

    WHERE TO PUT IT
    ---------------
    Put this code in a LocalScript under StarterPlayerScripts (recommended)
    or StarterGui. It does not need any external assets or modules.

    HOW IT WORKS (short version)
    ----------------------------
    1. button.InputBegan is the only place a press is accepted. That event
       only fires when the press actually starts inside the button, so a
       finger sliding over the button from elsewhere can never grab it.
    2. UserInputService.InputChanged streams mouse / touch movement for the
       accepted press. After DRAG_THRESHOLD pixels of movement the press
       becomes a drag; before that it is still a potential click.
    3. UserInputService.InputEnded closes the interaction:
         - never crossed the threshold  -> toggle expand / collapse
         - crossed the threshold        -> settle the drag, never toggle
    4. Drag movement uses short TweenService tweens (DRAG_SMOOTH_TIME), so
       the window follows the pointer smoothly instead of snapping.
    5. Expand / collapse tween the panel's Size from buttonSize to
       expandedSize while its top-left corner (and the button) stays put.
--]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
if not player then
    warn("DraggableGuiReference must be run from a LocalScript on the client.")
    return
end

local playerGui = player:WaitForChild("PlayerGui")

-- ============================================================================
-- 1. CONFIGURATION  (change these values to reuse the reference)
-- ============================================================================

-- Main button -----------------------------------------------------------------
local BUTTON_SIZE = 42                  -- width and height of the square button (px)

-- Expanded GUI dimensions -----------------------------------------------------
local EXPANDED_WIDTH = 250              -- full panel width when expanded (px)
local EXPANDED_HEIGHT = 180             -- full panel height when expanded (px)

-- Corner radius ---------------------------------------------------------------
local CORNER_RADIUS = 10                -- main button corner radius (px)
local PANEL_CORNER_RADIUS = 14          -- expanded panel corner radius (px)

-- Animation speed (seconds) ---------------------------------------------------
local EXPAND_TIME = 0.30                -- expand duration
local COLLAPSE_TIME = 0.30              -- collapse duration
local DRAG_SMOOTH_TIME = 0.12           -- smoothing time for each drag movement tween
local BUTTON_FEEDBACK_TIME = 0.08       -- button press colour fade
local VIEWPORT_TWEEN_TIME = 0.15        -- re-clamp animation after a screen resize

-- Drag / layout tuning --------------------------------------------------------
local DRAG_THRESHOLD = 8                -- pixels of movement before press becomes drag
local INITIAL_POSITION = Vector2.new(24, 24) -- desired button top-left, inside the safe area (px)
local EDGE_PADDING = 8                  -- gap kept between the GUI and the safe-area edges (px)

-- Colours ---------------------------------------------------------------------
local COLOR_PANEL = Color3.fromRGB(22, 22, 30)
local COLOR_BUTTON = Color3.fromRGB(34, 35, 47)
local COLOR_BUTTON_PRESSED = Color3.fromRGB(50, 51, 70)
local COLOR_ICON = Color3.fromRGB(245, 246, 252)
local COLOR_TEXT = Color3.fromRGB(243, 244, 250)
local COLOR_MUTED = Color3.fromRGB(148, 151, 171)
local COLOR_ACCENT = Color3.fromRGB(196, 181, 253)
local COLOR_BADGE = Color3.fromRGB(42, 43, 62)
local COLOR_STROKE = Color3.fromRGB(255, 255, 255)
local COLOR_ROW = Color3.fromRGB(255, 255, 255)

local STROKE_TRANSPARENCY = 0.84
local ROW_BACKGROUND_TRANSPARENCY = 0.955

local SCREEN_GUI_NAME = "DraggableGuiReference"

-- Static placeholder content shown inside the expanded panel (edit freely).
local MENU_ITEMS = {
    { title = "Home", badge = "H" },
    { title = "Builds", badge = "B" },
    { title = "Favorites", badge = "F" },
    { title = "Settings", badge = "S" },
}

-- Tween presets derived from the configuration above.
local EXPAND_TWEEN_INFO = TweenInfo.new(EXPAND_TIME, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
local COLLAPSE_TWEEN_INFO = TweenInfo.new(COLLAPSE_TIME, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
local DRAG_TWEEN_INFO = TweenInfo.new(DRAG_SMOOTH_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local VIEWPORT_TWEEN_INFO = TweenInfo.new(VIEWPORT_TWEEN_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local BUTTON_FEEDBACK_TWEEN_INFO = TweenInfo.new(BUTTON_FEEDBACK_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

-- ============================================================================
-- 2. SMALL UI HELPERS
-- ============================================================================

local function addCorner(parent, radius)
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, radius)
    corner.Parent = parent
    return corner
end

local function addStroke(parent, color, transparency, thickness)
    local stroke = Instance.new("UIStroke")
    stroke.Color = color
    stroke.Transparency = transparency
    stroke.Thickness = thickness
    stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    stroke.Parent = parent
    return stroke
end

local function addLabel(parent, name, text, position, size, textSize, color, bold, zIndex)
    local label = Instance.new("TextLabel")
    label.Name = name
    label.Position = position
    label.Size = size
    label.BackgroundTransparency = 1
    label.BorderSizePixel = 0
    label.Text = text
    label.TextSize = textSize
    label.TextColor3 = color
    label.Font = bold and Enum.Font.GothamBold or Enum.Font.Gotham
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.TextYAlignment = Enum.TextYAlignment.Center
    label.ZIndex = zIndex or 3
    label.Parent = parent
    return label
end

local function inputPositionToVector2(input)
    local position = input.Position
    return Vector2.new(position.X, position.Y)
end

-- ============================================================================
-- 3. BUILD THE GUI
-- ============================================================================

-- Remove a previous copy when the script is re-run in the same session.
local oldGui = playerGui:FindFirstChild(SCREEN_GUI_NAME)
if oldGui then
    oldGui:Destroy()
end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = SCREEN_GUI_NAME
screenGui.ResetOnSpawn = false
-- CoreUISafeInsets keeps every child clear of the top bar and device cutouts
-- (notches, rounded corners). All positions below are relative to this safe area.
screenGui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screenGui.DisplayOrder = 100
screenGui.Parent = playerGui

-- Invisible window / drag origin.
-- Its top-left corner is the button's top-left corner AND the panel's top-left corner.
-- It is always sized for the expanded panel so nothing ever has to move when the
-- panel changes size; only its Position changes while dragging.
local window = Instance.new("Frame")
window.Name = "Window"
window.Position = UDim2.fromOffset(INITIAL_POSITION.X, INITIAL_POSITION.Y)
window.Size = UDim2.fromOffset(EXPANDED_WIDTH, EXPANDED_HEIGHT)
window.BackgroundTransparency = 1
window.BorderSizePixel = 0
window.Active = false
window.ClipsDescendants = false
window.ZIndex = 1
window.Parent = screenGui

-- Expanding panel. It starts at button size, under the button, and grows right/down.
local panel = Instance.new("Frame")
panel.Name = "Panel"
panel.Position = UDim2.fromOffset(0, 0)
panel.Size = UDim2.fromOffset(BUTTON_SIZE, BUTTON_SIZE)
panel.BackgroundColor3 = COLOR_PANEL
panel.BackgroundTransparency = 0
panel.BorderSizePixel = 0
panel.ClipsDescendants = true
panel.Active = true -- when visible, sink clicks/touches so they don't reach the game
panel.Visible = false
panel.ZIndex = 1
panel.Parent = window
addCorner(panel, PANEL_CORNER_RADIUS)
addStroke(panel, COLOR_STROKE, STROKE_TRANSPARENCY, 1)

-- Content is drawn inside a CanvasGroup so the whole menu can fade as one unit.
local content = Instance.new("CanvasGroup")
content.Name = "Content"
content.Position = UDim2.fromOffset(0, 0)
content.Size = UDim2.fromScale(1, 1)
content.BackgroundTransparency = 1
content.BorderSizePixel = 0
content.GroupTransparency = 1
content.Visible = false
content.ZIndex = 2
content.Parent = panel

-- Header (sits to the right of the button).
addLabel(
    content,
    "Heading",
    "GUI REFERENCE",
    UDim2.fromOffset(BUTTON_SIZE + 12, 7),
    UDim2.new(1, -(BUTTON_SIZE + 22), 0, 16),
    12,
    COLOR_TEXT,
    true,
    3
)

addLabel(
    content,
    "Subheading",
    "Expandable  •  Draggable",
    UDim2.fromOffset(BUTTON_SIZE + 12, 22),
    UDim2.new(1, -(BUTTON_SIZE + 22), 0, 13),
    10,
    COLOR_MUTED,
    false,
    3
)

-- Reference menu rows (visual placeholders; the panel itself is the hit target).
local ROW_TOP = 44
local ROW_HEIGHT = 29
local ROW_GAP = 2

for index, item in ipairs(MENU_ITEMS) do
    local row = Instance.new("Frame")
    row.Name = "Row_" .. item.title
    row.Position = UDim2.new(0, 8, 0, ROW_TOP + (index - 1) * (ROW_HEIGHT + ROW_GAP))
    row.Size = UDim2.new(1, -16, 0, ROW_HEIGHT)
    row.BackgroundColor3 = COLOR_ROW
    row.BackgroundTransparency = ROW_BACKGROUND_TRANSPARENCY
    row.BorderSizePixel = 0
    row.Active = false
    row.ZIndex = 2
    row.Parent = content
    addCorner(row, 8)

    local badge = Instance.new("Frame")
    badge.Name = "Badge"
    badge.Position = UDim2.fromOffset(5, 3)
    badge.Size = UDim2.fromOffset(23, 23)
    badge.BackgroundColor3 = COLOR_BADGE
    badge.BackgroundTransparency = 0
    badge.BorderSizePixel = 0
    badge.Active = false
    badge.ZIndex = 3
    badge.Parent = row
    addCorner(badge, 7)

    local badgeLabel = addLabel(
        badge,
        "Letter",
        item.badge,
        UDim2.fromScale(0, 0),
        UDim2.fromScale(1, 1),
        11,
        COLOR_ACCENT,
        true,
        4
    )
    badgeLabel.TextXAlignment = Enum.TextXAlignment.Center

    addLabel(
        row,
        "Title",
        item.title,
        UDim2.fromOffset(36, 0),
        UDim2.new(1, -44, 1, 0),
        13,
        COLOR_TEXT,
        false,
        3
    )
end

-- Main button: on top of the panel's top-left corner, at window-local (0, 0).
local button = Instance.new("TextButton")
button.Name = "MainButton"
button.Position = UDim2.fromOffset(0, 0)
button.Size = UDim2.fromOffset(BUTTON_SIZE, BUTTON_SIZE)
button.BackgroundColor3 = COLOR_BUTTON
button.BackgroundTransparency = 0
button.BorderSizePixel = 0
button.AutoButtonColor = false
button.Active = true
button.Selectable = false
button.Text = ""
button.ZIndex = 10
button.Parent = window
addCorner(button, CORNER_RADIUS)
addStroke(button, COLOR_STROKE, STROKE_TRANSPARENCY, 1)

-- Minimal three-line (hamburger) icon, drawn with frames so no image assets are needed.
for index, yOffset in ipairs({ -5, 0, 5 }) do
    local line = Instance.new("Frame")
    line.Name = "IconLine" .. index
    line.AnchorPoint = Vector2.new(0.5, 0.5)
    line.Position = UDim2.new(0.5, 0, 0.5, yOffset)
    line.Size = UDim2.fromOffset(16, 2)
    line.BackgroundColor3 = COLOR_ICON
    line.BackgroundTransparency = 0
    line.BorderSizePixel = 0
    line.ZIndex = 11
    line.Parent = button

    local lineCorner = Instance.new("UICorner")
    lineCorner.CornerRadius = UDim.new(1, 0)
    lineCorner.Parent = line
end

-- ============================================================================
-- 4. SAFE-AREA SIZE + POSITION CLAMPING
-- ============================================================================

-- With CoreUISafeInsets, screenGui.AbsoluteSize is the usable safe-area size
-- (the viewport minus the top bar and any device cutouts). Window.Position
-- offsets are relative to that same safe area, so no manual inset math is needed.
local function getSafeAreaSize()
    local area = screenGui.AbsoluteSize
    if area.X > 0 and area.Y > 0 then
        return area
    end

    -- Fallback for the brief moment before AbsoluteSize is first populated.
    local camera = workspace.CurrentCamera
    return camera and camera.ViewportSize or Vector2.new(1280, 720)
end

-- Full panel size, reduced only if the current safe area is too small for it.
local function getExpandedSize()
    local safeArea = getSafeAreaSize()
    local available = safeArea - Vector2.new(EDGE_PADDING * 2, EDGE_PADDING * 2)
    return Vector2.new(
        math.max(BUTTON_SIZE, math.min(EXPANDED_WIDTH, available.X)),
        math.max(BUTTON_SIZE, math.min(EXPANDED_HEIGHT, available.Y))
    )
end

-- Footprint that must remain inside the safe area for the given state.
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

-- ============================================================================
-- 5. STATE
-- ============================================================================

local isExpanded = false                    -- target / logical state of the panel
local anchorPosition = clampAnchorPosition(INITIAL_POSITION, false)
window.Position = UDim2.fromOffset(anchorPosition.X, anchorPosition.Y)

-- Active pointer press (only set when the press began inside the button).
local activeInput = nil                     -- InputObject that started the press
local activeInputType = nil                 -- MouseButton1 or Touch
local pressStartPosition = Vector2.zero     -- pointer position when pressed
local pressStartAnchorPosition = Vector2.zero -- window top-left when pressed
local isDragging = false                    -- true after DRAG_THRESHOLD is crossed

-- Running tweens kept so animations can be cancelled and reversed cleanly.
local panelSizeTween = nil
local contentTween = nil
local positionTween = nil
local buttonColorTween = nil

-- ============================================================================
-- 6. MOVEMENT + EXPAND / COLLAPSE ANIMATIONS
-- ============================================================================

-- Smoothly tween the window to a new top-left position.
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

local function setButtonPressed(pressed)
    if buttonColorTween then
        buttonColorTween:Cancel()
        buttonColorTween = nil
    end

    local tween = TweenService:Create(button, BUTTON_FEEDBACK_TWEEN_INFO, {
        BackgroundColor3 = pressed and COLOR_BUTTON_PRESSED or COLOR_BUTTON,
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

    -- Cancel any in-progress panel animation and continue from current values,
    -- which makes rapid click / tap reversals smooth instead of jumpy.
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

    -- If the expanded panel would cross an edge of the safe area, slide
    -- the whole assembly inward just enough to keep it visible. The panel still
    -- grows from its top-left corner toward the right and bottom.
    local goalPosition = clampAnchorPosition(anchorPosition, isExpanded)
    if (goalPosition - anchorPosition).Magnitude > 0.01 then
        tweenWindowPosition(goalPosition, tweenInfo)
    else
        anchorPosition = goalPosition
    end

    -- Size tween: top-left is fixed, so animating Size from button-sized to
    -- expanded-sized makes the frame stretch to the right and downward.
    local sizeTween = TweenService:Create(panel, tweenInfo, {
        Size = UDim2.fromOffset(targetSize.X, targetSize.Y),
    })
    panelSizeTween = sizeTween
    sizeTween:Play()

    -- Fade content in while opening and out while closing.
    local fadeDuration = math.max(duration * (shouldExpand and 0.65 or 0.45), 0.01)
    local fadeTween = TweenService:Create(
        content,
        TweenInfo.new(fadeDuration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
        { GroupTransparency = shouldExpand and 0 or 1 }
    )
    contentTween = fadeTween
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

-- ============================================================================
-- 7. DRAG + CLICK / TAP INPUT
-- ============================================================================

local function isPressInputType(inputType)
    return inputType == Enum.UserInputType.MouseButton1
        or inputType == Enum.UserInputType.Touch
end

-- Step 1: accept a press ONLY if it starts inside the button.
-- button.InputBegan does not fire when a held finger slides into the button.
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

button.InputBegan:Connect(beginPress)

-- Step 2: once movement passes the threshold, drag the window smoothly.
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
        -- cannot take over the drag.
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
            return -- still a potential click / tap
        end
        isDragging = true
    end

    -- Compute from the press-start position (not frame-to-frame deltas) so
    -- short smoothing tweens can never accumulate drift.
    local desiredPosition = clampAnchorPosition(pressStartAnchorPosition + totalDelta, isExpanded)
    tweenWindowPosition(desiredPosition, DRAG_TWEEN_INFO)
end

UserInputService.InputChanged:Connect(handleInputChanged)

-- Step 3: release decides between drag and click / tap.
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
        -- A drag never toggles the panel. Settle on the last clamped target.
        local settledPosition = clampAnchorPosition(anchorPosition, isExpanded)
        tweenWindowPosition(settledPosition, DRAG_TWEEN_INFO)
    else
        -- The pointer never crossed the drag threshold: it was a click / tap.
        setExpanded(not isExpanded)
    end
end

UserInputService.InputEnded:Connect(finishPress)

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

UserInputService.WindowFocusReleased:Connect(cancelInteraction)

-- Keep the GUI inside the safe area when the viewport changes (for example
-- when a phone rotates between portrait and landscape).
local function handleViewportChange()
    if activeInput ~= nil then
        return
    end

    local goalPosition = clampAnchorPosition(anchorPosition, isExpanded)
    if (goalPosition - anchorPosition).Magnitude > 0.01 then
        tweenWindowPosition(goalPosition, VIEWPORT_TWEEN_INFO)
    end
end

screenGui:GetPropertyChangedSignal("AbsoluteSize"):Connect(handleViewportChange)
