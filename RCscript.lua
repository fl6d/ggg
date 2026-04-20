local repo = "https://raw.githubusercontent.com/mstudio45/LinoriaLib/main/"

local Library     = loadstring(game:HttpGet(repo .. "Library.lua"))()
local ThemeManager = loadstring(game:HttpGet(repo .. "addons/ThemeManager.lua"))()
local SaveManager  = loadstring(game:HttpGet(repo .. "addons/SaveManager.lua"))()

local Options = Library.Options
local Toggles = Library.Toggles

-- ================================================================
--  DEVICE DETECTION
-- ================================================================
local UserInputService = game:GetService("UserInputService")
local GuiService       = game:GetService("GuiService")
local Camera           = workspace.CurrentCamera

local function DetectDevice()
    local hasTouch  = UserInputService.TouchEnabled
    local hasMouse  = UserInputService.MouseEnabled
    local screen    = Camera.ViewportSize
    local shortSide = math.min(screen.X, screen.Y)

    if not hasTouch then
        return "PC"
    elseif shortSide >= 768 then
        return "iPad"
    else
        return "Mobile"
    end
end

local Device = DetectDevice()

-- ================================================================
--  PER-DEVICE SIZE CONFIG
-- ================================================================
local DeviceSettings = {
    PC = {
        Size      = UDim2.new(0, 660, 0, 480),
        Center    = true,
        Resizable = true,
        Cursor    = true,
        NotifyMsg = "PC detected — full layout active",
    },
    iPad = {
        Size      = UDim2.new(0, 580, 0, 440),
        Center    = true,
        Resizable = false,
        Cursor    = false,
        NotifyMsg = "iPad detected — tablet layout active",
    },
    Mobile = {
        Size      = UDim2.new(0, 390, 0, 340),
        Center    = true,
        Resizable = false,
        Cursor    = false,
        NotifyMsg = "Mobile detected — compact layout active",
    },
}

local cfg = DeviceSettings[Device]

-- ================================================================
--  LIBRARY GLOBALS
-- ================================================================
Library.ShowToggleFrameInKeybinds = true
Library.ShowCustomCursor          = cfg.Cursor
Library.NotifySide                = "Right"

-- ================================================================
--  CREATE WINDOW
-- ================================================================
local Window = Library:CreateWindow({
    Title                = "RC | Rivals Configs",
    Center               = cfg.Center,
    AutoShow             = true,
    Resizable            = cfg.Resizable,
    ShowCustomCursor     = cfg.Cursor,
    UnlockMouseWhileOpen = true,
    NotifySide           = "Right",
    TabPadding           = 8,
    MenuFadeTime         = 0.2,
    Size                 = cfg.Size,
})

-- ================================================================
--  TABS
-- ================================================================
local Tabs = {
    Main      = Window:AddTab("Main"),
    VoidSpam  = Window:AddTab("VoidSpam"),
    Misc      = Window:AddTab("Misc"),
    Settings  = Window:AddTab("Settings"),
}

-- ================================================================
--  MAIN TAB
-- ================================================================
local CombatBox  = Tabs.Main:AddRightGroupbox("Combat")
local MainBox    = Tabs.Main:AddLeftGroupbox("Main")

-- Anti Reload
local function applyAntiReload()
    local ItemLibrary = require(game:GetService("ReplicatedStorage").Modules.ItemLibrary)
    local Items = rawget(ItemLibrary, "Items")
    if (not Items) then return end

    local WhitelistedItems = {"bow", "daggers", "slingshot"}

    for _, Item in pairs(Items) do
        local Name = Item.Name:lower()

        local isWhitelisted = false
        for _, whitelistedName in ipairs(WhitelistedItems) do
            if Name == whitelistedName then
                isWhitelisted = true
                break
            end
        end

        if (not isWhitelisted) then continue end
        if (not Item["ReloadLength"]) then continue end

        rawset(Item, "ReloadLength", (Name == "daggers" and 0.09 or 0))
    end
end

MainBox:AddToggle("AntiReload", {
    Text    = "Anti Reload",
    Default = false,
    Tooltip = "Removes reload delay for Bow, Daggers, and Slingshot",
    Callback = function(Value)
        if Value then
            applyAntiReload()
        end
    end,
})

-- Desync
local _desyncHook = nil

local function _rakhook(packet)
    if packet.PacketId == 0x1B then
        local data = packet.AsBuffer
        buffer.writeu32(data, 1, 0xFFFFFFFF)
        packet:SetData(data)
    end
end

MainBox:AddToggle("Desync", {
    Text    = "Desync",
    Default = false,
    Tooltip = "Hooks RakNet packets to desync your position from the server",
    Callback = function(enabled)
        if enabled then
            if raknet and not _desyncHook then
                _desyncHook = raknet.add_send_hook(_rakhook)
            end
        else
            if _desyncHook then
                pcall(function() raknet.remove_send_hook(_desyncHook) end)
                _desyncHook = nil
            end
        end
    end,
})

-- ================================================================
--  VOIDSPAM TAB
-- ================================================================
local VoidSpamBox = Tabs.VoidSpam:AddLeftGroupbox("VoidSpam")

-- ----------------------------------------------------------------
--  VOID CORE — STATE & SERVICES
-- ----------------------------------------------------------------
local RunService = game:GetService("RunService")
local Players    = game:GetService("Players")
local LP         = Players.LocalPlayer

-- Slider level → float power value
local VOID_POWER_MAP = {
    [1]  = 1e10,
    [2]  = 1e20,
    [3]  = 1e30,
    [4]  = 1e40,
    [5]  = 1e50,
    [6]  = 1e60,
    [7]  = 1e70,
    [8]  = 1e80,
    [9]  = 1e90,
    [10] = 1e100,
}

-- Only 1 method runs at a time
local voidConnection = nil
local activeMethod   = nil

local function stopVoid()
    if voidConnection then
        voidConnection:Disconnect()
        voidConnection = nil
    end
    voidBurstRunning = false   -- kills any active Void Burst loop
    activeMethod = nil
end

local function getVoidRootPart()
    local char = LP.Character
    if not char then return nil end
    return char:FindFirstChild("HumanoidRootPart")
end

-- ----------------------------------------------------------------
--  METHOD: CLASSIC VOIDSPAM
-- ----------------------------------------------------------------
local voidElapsed = 0
local voidX, voidZ = 0, 0
local voidYOffset, voidYDir = 0, 1
local voidDirX, voidDirZ = 1, 1

-- ----------------------------------------------------------------
--  METHOD: SPIRAL VOID — STATE
-- ----------------------------------------------------------------
local spiralAngle  = 0
local spiralRadius = 0

local function resetSpiralState(power)
    spiralAngle  = 0
    spiralRadius = power * 1e-4   -- scales with power (e.g. 1e50 → 1e46)
end

local function startSpiralVoid(power)
    resetSpiralState(power)

    local yBase      = power * 1e-2    -- 1e50 → 1e48
    local ySpeed     = power           -- full power value
    local radStep    = power * 1e-6    -- 1e50 → 1e44 per step

    voidConnection = RunService.Stepped:Connect(function()
        local rootPart = getVoidRootPart()
        if not rootPart then return end

        spiralAngle  = spiralAngle  + 0.01
        spiralRadius = spiralRadius + radStep

        local x = math.cos(spiralAngle) * spiralRadius
        local z = math.sin(spiralAngle) * spiralRadius
        local y = yBase + math.sin(spiralAngle * 2) * ySpeed

        pcall(function()
            rootPart.CFrame = CFrame.new(x, y, z)
        end)
    end)
end

-- ----------------------------------------------------------------
--  METHOD: VOID DRIFT — STATE
-- ----------------------------------------------------------------
local driftVelocity = Vector3.new(0, 0, 0)

local function resetDriftState()
    driftVelocity = Vector3.new(0, 0, 0)
end

local function startVoidDrift(power)
    local acceleration = power
    local maxSpeed     = power

    voidConnection = RunService.Heartbeat:Connect(function()
        local rootPart = getVoidRootPart()
        if not rootPart then return end

        local char = LP.Character
        if char then
            local hum = char:FindFirstChildOfClass("Humanoid")
            if hum then hum.PlatformStand = true end
            rootPart.AssemblyLinearVelocity = Vector3.zero
        end

        driftVelocity = driftVelocity + Vector3.new(acceleration, 0, acceleration) * 0.016

        if driftVelocity.Magnitude > maxSpeed then
            driftVelocity = driftVelocity.Unit * maxSpeed
        end

        pcall(function()
            local pos = rootPart.Position
            rootPart.CFrame = CFrame.new(
                pos.X + driftVelocity.X * 0.016,
                500,
                pos.Z + driftVelocity.Z * 0.016
            )
        end)
    end)
end

-- ----------------------------------------------------------------
--  METHOD: CLASSIC VOIDSPAM — STATE
-- ----------------------------------------------------------------
local function resetClassicState(power)
    local spread = power * 0.4
    voidX       = (math.random() - 0.5) * spread * 2
    voidZ       = (math.random() - 0.5) * spread * 2
    voidYOffset = 0
    voidYDir    = 1
    voidDirX    = math.random() * 2 - 1
    voidDirZ    = math.random() * 2 - 1
    voidElapsed = 0
end

local function startClassicVoid(power)
    resetClassicState(power)
    local driftStep = power * 0.1
    local yStep     = power * 0.02
    local yMax      = power * 0.1
    local xzBound   = power * 0.8

    voidConnection = RunService.Heartbeat:Connect(function()
        local rootPart = getVoidRootPart()
        if not rootPart then return end

        voidElapsed = voidElapsed + 0.05

        voidX = voidX + voidDirX * driftStep
        voidZ = voidZ + voidDirZ * driftStep
        if math.abs(voidX) > xzBound then voidDirX = -voidDirX end
        if math.abs(voidZ) > xzBound then voidDirZ = -voidDirZ end

        voidYOffset = voidYOffset + voidYDir * yStep
        if math.abs(voidYOffset) > yMax then voidYDir = -voidYDir end

        pcall(function()
            rootPart.CFrame = CFrame.new(voidX, power + voidYOffset, voidZ)
        end)
    end)
end

-- ----------------------------------------------------------------
--  METHOD: VOID BURST — STATE
-- ----------------------------------------------------------------
local voidBurstRunning = false

-- Slider level → burst interval (higher level = faster bursting)
local VOID_BURST_INTERVAL_MAP = {
    [1]  = 0.30,
    [2]  = 0.25,
    [3]  = 0.20,
    [4]  = 0.16,
    [5]  = 0.12,
    [6]  = 0.09,
    [7]  = 0.06,
    [8]  = 0.04,
    [9]  = 0.025,
    [10] = 0.016,
}

local function startVoidBurst(power)
    voidBurstRunning = true
    local level    = Options.VoidPowerSlider and Options.VoidPowerSlider.Value or 1
    local interval = VOID_BURST_INTERVAL_MAP[math.clamp(level, 1, 10)] or 0.1
    local yHeight  = power   -- how far into the void (scales with slider power map)

    task.spawn(function()
        while voidBurstRunning do
            local rootPart = getVoidRootPart()
            if rootPart then
                local originalPos = rootPart.Position
                pcall(function()
                    rootPart.CFrame = CFrame.new(0, yHeight, 0)
                end)
                task.wait(0.05)
                if voidBurstRunning then
                    pcall(function()
                        rootPart.CFrame = CFrame.new(originalPos)
                    end)
                end
            end
            task.wait(interval)
        end
    end)
end

-- ----------------------------------------------------------------
--  METHOD: QUANTUM TUNNELING — STATE
-- ----------------------------------------------------------------
local qtStates       = {}
local qtCurrentState = 1
local qtCoherence    = 0

local function buildQuantumStates(power)
    qtStates = {}
    for i = 1, 8 do
        local angle = (i - 1) * math.pi / 4
        qtStates[i] = {
            x = power * math.cos(angle),
            z = power * math.sin(angle),
            y = power + (power * 0.667) * math.sin(angle * 2),
        }
    end
end

local function startQuantumTunneling(power)
    buildQuantumStates(power)
    qtCurrentState = 1
    qtCoherence    = 0

    voidConnection = RunService.Heartbeat:Connect(function()
        local rootPart = getVoidRootPart()
        if not rootPart then return end

        qtCoherence = qtCoherence + 0.025

        -- Tunneling probability oscillates over time
        local tunnelingProb = 0.3 + 0.2 * math.sin(qtCoherence * 4)
        if math.random() < tunnelingProb then
            local next = qtCurrentState
            while next == qtCurrentState do
                next = math.random(1, #qtStates)
            end
            qtCurrentState = next
        end

        local state = qtStates[qtCurrentState]
        -- Perturbation scales directly with power (slider-controlled)
        local perturbation = (power * 0.167) * math.sin(qtCoherence * 10)

        pcall(function()
            rootPart.CFrame = CFrame.new(
                state.x + perturbation,
                state.y + perturbation * 0.5,
                state.z - perturbation
            )
        end)
    end)
end

-- ----------------------------------------------------------------
--  METHOD DISPATCHER — swaps method, cancels the old one
-- ----------------------------------------------------------------
local function launchVoidMethod(method, power)
    stopVoid()
    activeMethod = method

    if method == "Classic VoidSpam" then
        startClassicVoid(power)
    elseif method == "Spiral Void" then
        startSpiralVoid(power)
    elseif method == "Void Drift" then
        startVoidDrift(power)
    elseif method == "Void Burst" then
        startVoidBurst(power)
    elseif method == "Quantum Tunneling" then
        startQuantumTunneling(power)
    end
end

local function getCurrentPower()
    local level = Options.VoidPowerSlider and Options.VoidPowerSlider.Value or 1
    return VOID_POWER_MAP[math.clamp(level, 1, 10)] or 1e10
end

local function getCurrentMethod()
    return Options.VoidMethodDropdown and Options.VoidMethodDropdown.Value or "Classic VoidSpam"
end

-- ----------------------------------------------------------------
--  GUI: TOGGLE — VoidSpam
-- ----------------------------------------------------------------
VoidSpamBox:AddToggle("VoidSpamToggle", {
    Text    = "VoidSpam",
    Default = false,
    Tooltip = "Start / stop the selected Void Method",
    Callback = function(enabled)
        if enabled then
            launchVoidMethod(getCurrentMethod(), getCurrentPower())
        else
            stopVoid()
        end
    end,
})

-- ----------------------------------------------------------------
--  GUI: DROPDOWN — Void Methods
-- ----------------------------------------------------------------
VoidSpamBox:AddDropdown("VoidMethodDropdown", {
    Text    = "Void Methods",
    Values  = { "Classic VoidSpam", "Spiral Void", "Void Drift", "Void Burst", "Quantum Tunneling" },
    Default = "Classic VoidSpam",
    Tooltip = "Select which void method to use (only one active at a time) — Classic | Spiral | Drift | Burst | Quantum",
    Callback = function(value)
        -- If currently running, hot-swap to the newly selected method instantly
        if Toggles.VoidSpamToggle and Toggles.VoidSpamToggle.Value then
            launchVoidMethod(value, getCurrentPower())
        end
    end,
})

-- ----------------------------------------------------------------
--  GUI: SLIDER — Void Power (1–10)
-- ----------------------------------------------------------------
VoidSpamBox:AddSlider("VoidPowerSlider", {
    Text     = "Void Power",
    Min      = 1,
    Max      = 10,
    Default  = 1,
    Rounding = 0,
    Tooltip  = "1=1e10 | 2=1e20 | 3=1e30 | 4=1e40 | 5=1e50 | 6=1e60 | 7=1e70 | 8=1e80 | 9=1e90 | 10=1e100",
    Callback = function(level)
        -- Live-restart with new power if void is active
        if Toggles.VoidSpamToggle and Toggles.VoidSpamToggle.Value then
            local power = VOID_POWER_MAP[math.clamp(level, 1, 10)] or 1e100
            launchVoidMethod(getCurrentMethod(), power)
        end
    end,
})

-- ================================================================
--  MISC TAB
-- ================================================================
local MiscBox = Tabs.Misc:AddLeftGroupbox("Misc")

-- ----------------------------------------------------------------
--  FONT — Starborn custom font
-- ----------------------------------------------------------------
local http = game:GetService("HttpService")

local _fontLoaded    = false
local _myfont        = nil
local _fontConnection = nil

local _badfont = tostring(Font.new("rbxasset://LuaPackages/Packages/_Index/BuilderIcons/BuilderIcons/BuilderIcons.json"))

local function _donttouch(this)
    if this.TextStrokeTransparency ~= 1 then return false end
    local cur = tostring(this.FontFace)
    return cur == _badfont or string.find(cur, "BuilderIcons")
end

local function _applyFont(txt)
    if txt:IsA("TextLabel") or txt:IsA("TextButton") or txt:IsA("TextBox") then
        if not _donttouch(txt) then
            txt.FontFace = _myfont
        end
    end
end

local function _loadFont()
    if _fontLoaded then return true end
    local ok = pcall(function()
        if not isfile("starborn.ttf") then
            writefile("starborn.ttf", game:HttpGet("https://granny.anondrop.net/uploads/6c2505542959f371/Starborn.ttf"))
        end
        writefile("starborn.json", http:JSONEncode({
            name  = "Starborn",
            faces = {{ name = "Regular", weight = 400, style = "normal", assetId = getcustomasset("starborn.ttf") }}
        }))
        _myfont = Font.new(getcustomasset("starborn.json"))
    end)
    if ok then _fontLoaded = true end
    return ok
end

MiscBox:AddToggle("FontToggle", {
    Text    = "Font",
    Default = false,
    Tooltip = "Replaces all in-game UI text with the Starborn custom font",
    Callback = function(enabled)
        if enabled then
            local ok = _loadFont()
            if not ok then
                Library:Notify("Font: failed to load Starborn font!", 4)
                Toggles.FontToggle:SetValue(false)
                return
            end

            -- Apply to all existing text objects
            for _, v in pairs(game:GetDescendants()) do
                spawn(function() _applyFont(v) end)
            end

            -- Apply to any new text objects
            _fontConnection = game.DescendantAdded:Connect(function(obj)
                spawn(function() _applyFont(obj) end)
            end)
        else
            if _fontConnection then
                _fontConnection:Disconnect()
                _fontConnection = nil
            end
        end
    end,
})

-- Anti AFK
local _antiAfkConnection = nil
local _Services = setmetatable({}, {
    __index = function(self, name)
        local ok, result = pcall(function()
            return cloneref(game:GetService(name))
        end)
        if ok then
            rawset(self, name, result)
            return result
        end
    end
})

MiscBox:AddToggle("AntiAfk", {
    Text    = "Anti AFK",
    Default = false,
    Tooltip = "Prevents the game from detecting you as AFK",
    Callback = function(enabled)
        if enabled then
            if not _antiAfkConnection then
                _antiAfkConnection = game:GetService("Players").LocalPlayer.Idled:Connect(function()
                    _Services.VirtualUser:CaptureController()
                    _Services.VirtualUser:ClickButton2(Vector2.new())
                end)
            end
        else
            if _antiAfkConnection then
                _antiAfkConnection:Disconnect()
                _antiAfkConnection = nil
            end
        end
    end,
})

-- Auto JumpShard
local _jumpShardRunning = false

MiscBox:AddToggle("AutoJumpShard", {
    Text    = "Auto JumpShard",
    Default = false,
    Tooltip = "Automatically collects all JumpShards in the map every 10 seconds",
    Callback = function(enabled)
        if enabled then
            _jumpShardRunning = true
            task.spawn(function()
                if not game:IsLoaded() then
                    repeat task.wait(5) until game:IsLoaded()
                end
                while _jumpShardRunning do
                    for _, s in workspace:GetDescendants() do
                        if not _jumpShardRunning then break end
                        if s.Name:lower() == "jumpshard" then
                            pcall(function()
                                local hrp = game:GetService("Players").LocalPlayer.Character.HumanoidRootPart
                                firetouchinterest(hrp, s.Hitbox, 1)
                                firetouchinterest(hrp, s.Hitbox, 0)
                            end)
                        end
                    end
                    task.wait(10)
                end
            end)
        else
            _jumpShardRunning = false
        end
    end,
})

-- ================================================================
--  SETTINGS TAB
-- ================================================================
local SettingsBox = Tabs.Settings:AddRightGroupbox("Settings")

ThemeManager:SetLibrary(Library)
SaveManager:SetLibrary(Library)

SaveManager:IgnoreThemeSettings()
SaveManager:SetIgnoreIndexes({})

ThemeManager:SetFolder("RC-RivalsConfigs")
SaveManager:SetFolder("RC-RivalsConfigs/configs")

ThemeManager:ApplyToGroupbox(SettingsBox)
SaveManager:BuildConfigSection(SettingsBox)

Library:Notify(cfg.NotifyMsg, 4)

-- Reset Quantum Tunneling state on respawn
LP.CharacterAdded:Connect(function()
    qtCurrentState = 1
    qtCoherence    = 0
end)
