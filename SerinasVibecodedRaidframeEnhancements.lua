-- ========================================================================
-- Addon: Serina's Vibecoded Raidframe Enhancements
-- Version: Master (Renamed with Minimap Button)
-- ========================================================================

-- Namespace setup
local addonName, ns = ...
local SVRE = {}
_G["SVRE_Global"] = SVRE

-- Cache globals for performance
local _G = _G
local pairs, ipairs, math, string = pairs, ipairs, math, string
local InCombatLockdown, UnitExists, GetTime = InCombatLockdown, UnitExists, GetTime

--Reload ui pop-up initialize
StaticPopupDialogs["SVRE_RELOAD_PROMPT"] = {
    text = "Serina's Vibecoded Enhancements: A UI reload is required to apply Native Blizzard aura changes.",
    button1 = "Reload UI",
    button2 = "Later",
    OnAccept = function() ReloadUI() end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

-- Initialize saved variables
RaidFrameOptionsDB = RaidFrameOptionsDB or {}

-- Reuse table to prevent memory churn
local activeAuras = {}

-- Helper: Hex to RGB
local function HexToRGB(hex)
    hex = hex:gsub("#", "")
    if #hex == 6 then
        local r = tonumber(hex:sub(1, 2), 16) / 255
        local g = tonumber(hex:sub(3, 4), 16) / 255
        local b = tonumber(hex:sub(5, 6), 16) / 255
        return r, g, b
    end
    return 1, 1, 1 -- Default white on fail
end

-- Helper: RGB to Hex
local function RGBToHex(r, g, b)
    return string.format("%02x%02x%02x", math.floor(r * 255), math.floor(g * 255), math.floor(b * 255))
end

local function GetDefaults()
    return {
        raidBuffSize = 12, raidDebuffSize = 12,
        partyBuffSize = 15, partyDebuffSize = 15,
        raidBuffTimerScale = 0.5, raidDebuffTimerScale = 0.5,
        partyBuffTimerScale = 0.6, partyDebuffTimerScale = 0.6,
        showDuration = true, 
        reverseBuffs = false, 
        aggroScale = 0.5, 
        autoSwitchLayout = false,
        disableBuffSwipe = false,
        disableDebuffSwipe = false,
        reverseSwipe = false,
        roleIconScale = 0.7,
        showRoleIcons = true,
        importantDebuffScale = 1.2,
        useNativeRaidBuffs = false,
        useNativeRaidDebuffs = false,
        useNativePartyBuffs = false,
        useNativePartyDebuffs = false,
        enableBarColor = false,
        enableGreyAbsorb = true,
        absorbAnchorPos = "LEFT",
        barColorR = 1.0, barColorG = 1.0, barColorB = 1.0,
        barColorHex = "ffffff",
        centerIconScale = 0.6,
        centerIconPos = "TOPLEFT",
        profileMain = "None", profile5Man = "None", profile10Man = "None",
        profile25Man = "None", profile30Man = "None", profile40Man = "None", profilePvP = "None",
        minimapPos = 45, -- Default angle for the minimap button
    }
end

local function InitDB()
    local defaults = GetDefaults()
    for k, v in pairs(defaults) do
        if RaidFrameOptionsDB[k] == nil then RaidFrameOptionsDB[k] = v end
    end
end

-- =====================================================
-- Core Logic: Auras & Icons
-- =====================================================

local function SetupAura(frame, size, isBuff, index, unitFrame)
    if not frame or frame:IsForbidden() then return end

    frame:SetSize(size, size)
    if frame.Icon then frame.Icon:SetSize(size, size) end
    
    if frame.count then
        frame.count:ClearAllPoints()
        frame.count:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 3, 3)
        if not frame.count.isStyled then
            frame.count:SetFont(frame.count:GetFont(), 10, "OUTLINE")
            frame.count.isStyled = true
        end
    end

    if not InCombatLockdown() then
        frame:ClearAllPoints()
        local maxPerRow = 3
        local row = math.floor((index - 1) / maxPerRow)
        local col = (index - 1) % maxPerRow
        
        local xOffset = col * (size + 1) + 2
        local yOffset = row * (size + 1) + 2

        if isBuff then 
            frame:SetPoint("BOTTOMRIGHT", unitFrame, "BOTTOMRIGHT", -xOffset, yOffset)
        else 
            frame:SetPoint("BOTTOMLEFT", unitFrame, "BOTTOMLEFT", xOffset, yOffset) 
        end
    end

    if frame.cooldown then
        local db = RaidFrameOptionsDB
        local shouldDisableSwipe = (isBuff and db.disableBuffSwipe) or (not isBuff and db.disableDebuffSwipe)
        
        frame.cooldown:SetDrawSwipe(not shouldDisableSwipe)
        frame.cooldown:SetDrawEdge(not shouldDisableSwipe)
        frame.cooldown:SetReverse(db.reverseSwipe)
        frame.cooldown:SetHideCountdownNumbers(not db.showDuration)
        
        if frame.cooldown.GetRegions then
            for _, region in ipairs({frame.cooldown:GetRegions()}) do
                if region:IsObjectType("FontString") then 
                    local isRaid = IsInRaid()
                    local scale = isBuff 
                        and (isRaid and db.raidBuffTimerScale or db.partyBuffTimerScale)
                        or (isRaid and db.raidDebuffTimerScale or db.partyDebuffTimerScale)
                    region:SetScale(scale or 1.0)
                    region:SetShown(db.showDuration)
                    break 
                end
            end
        end
    end
end

local function UpdateUnitFrames(unitFrame)
    if not unitFrame or unitFrame:IsForbidden() or not unitFrame:IsShown() then return end
    
    local db = RaidFrameOptionsDB
    local isRaid = IsInRaid()

    if unitFrame.aggroHighlight then 
        unitFrame.aggroHighlight:SetScale(db.aggroScale or 1.0) 
    end

    if unitFrame.roleIcon then
        unitFrame.roleIcon:SetShown(db.showRoleIcons)
        unitFrame.roleIcon:SetScale(db.roleIconScale or 1.0)
    end

    if unitFrame.CenterDefensiveBuff then
        unitFrame.CenterDefensiveBuff:SetScale(db.centerIconScale or 1.0)
        if not InCombatLockdown() then
            unitFrame.CenterDefensiveBuff:ClearAllPoints()
            local pos = db.centerIconPos or "CENTER"
            unitFrame.CenterDefensiveBuff:SetPoint(pos, unitFrame, pos, 0, 0)
        end
    end

    -- BUFFS SECTION
    local useNativeBuffs = (isRaid and db.useNativeRaidBuffs) or (not isRaid and db.useNativePartyBuffs)
    if unitFrame.buffFrames and not useNativeBuffs then
        wipe(activeAuras)
        for i=1, #unitFrame.buffFrames do 
            local buff = unitFrame.buffFrames[i]
            if buff and buff:IsShown() then table.insert(activeAuras, buff) end 
        end
        
        local count = #activeAuras
        local bSize = isRaid and db.raidBuffSize or db.partyBuffSize
        for i, buff in ipairs(activeAuras) do
            local idx = db.reverseBuffs and (count - i + 1) or i
            SetupAura(buff, bSize, true, idx, unitFrame)
        end
    end
    
    -- DEBUFFS SECTION
    local useNativeDebuffs = (isRaid and db.useNativeRaidDebuffs) or (not isRaid and db.useNativePartyDebuffs)
    if unitFrame.debuffFrames and not useNativeDebuffs then
        wipe(activeAuras)
        for i=1, #unitFrame.debuffFrames do 
            local debuff = unitFrame.debuffFrames[i]
            if debuff and debuff:IsShown() then table.insert(activeAuras, debuff) end 
        end
        
        local dSize = isRaid and db.raidDebuffSize or db.partyDebuffSize
        for i, debuff in ipairs(activeAuras) do 
            local finalSize = dSize
            if debuff.baseSize and unitFrame.unit then
                local aura = C_UnitAuras.GetAuraDataByIndex(unitFrame.unit, debuff:GetID(), "HARMFUL")
                if aura and aura.isBossAura then
                    finalSize = dSize * (db.importantDebuffScale or 1.2)
                end
            end
            SetupAura(debuff, finalSize, false, i, unitFrame) 
        end
    end
end

-- =====================================================
-- Auto-Layout Switcher
-- =====================================================

function SVRE:SwitchLayoutByInstance()
    if InCombatLockdown() or not RaidFrameOptionsDB.autoSwitchLayout then return end
    local _, type, _, _, maxPlayers = GetInstanceInfo()
    local targetLayoutName = RaidFrameOptionsDB.profileMain
    
    if type == "party" then targetLayoutName = RaidFrameOptionsDB.profile5Man
    elseif type == "raid" then
        if maxPlayers <= 10 then targetLayoutName = RaidFrameOptionsDB.profile10Man
        elseif maxPlayers <= 25 then targetLayoutName = RaidFrameOptionsDB.profile25Man
        elseif maxPlayers <= 30 then targetLayoutName = RaidFrameOptionsDB.profile30Man
        else targetLayoutName = RaidFrameOptionsDB.profile40Man end
    elseif type == "arena" or type == "pvp" then targetLayoutName = RaidFrameOptionsDB.profilePvP end

    if targetLayoutName and targetLayoutName ~= "None" and EditModeManagerFrame then
        local layouts = EditModeManagerFrame:GetLayouts()
        for i, layout in ipairs(layouts) do
            if layout.layoutName == targetLayoutName then
                local currentActive = EditModeManagerFrame:GetActiveLayoutInfo()
                if not currentActive or i ~= currentActive.layoutIndex then
                    EditModeManagerFrame:SelectLayout(i)
                end
                break
            end
        end
    end
end

-- =====================================================
-- GUI Construction
-- =====================================================

function SVRE:CreateGUI()
    if self.gui then return end
    local f = CreateFrame("Frame", "SVRE_MainConfig", UIParent, "BasicFrameTemplateWithInset")
    f:SetSize(420, 500); f:SetPoint("CENTER"); f:SetFrameStrata("DIALOG")
    f:EnableMouse(true); f:SetMovable(true); f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving); f:SetScript("OnDragStop", f.StopMovingOrSizing)
    
    f.Title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    f.Title:SetPoint("TOP", 0, -5); f.Title:SetText("Serina's Vibecoded Enhancements")

    f.tab1 = CreateFrame("Frame", nil, f); f.tab1:SetAllPoints()
    f.tab2 = CreateFrame("Frame", nil, f); f.tab2:SetAllPoints(); f.tab2:Hide()
    f.tab3 = CreateFrame("Frame", nil, f); f.tab3:SetAllPoints(); f.tab3:Hide()
    f.tab4 = CreateFrame("Frame", nil, f); f.tab4:SetAllPoints(); f.tab4:Hide()

    local function MakeSlider(parent, key, label, x, y, minV, maxV, isStep, width)
        local s = CreateFrame("Slider", nil, parent, "OptionsSliderTemplate")
        s:SetPoint("TOPLEFT", x, y); s:SetMinMaxValues(minV, maxV); s:SetWidth(width or 220) 
        local val = RaidFrameOptionsDB[key] or (isStep and 1.0 or 15)
        s:SetValue(val)
        local text = s.Text or _G[s:GetName().."Text"]
        local fmt = isStep and "%.1f" or "%d"
        text:SetText(label..": "..string.format(fmt, val))
        s:SetValueStep(isStep and 0.1 or 1)
        s:SetScript("OnValueChanged", function(_, v)
            if not isStep then v = math.floor(v) end
            RaidFrameOptionsDB[key] = v
            text:SetText(label..": "..string.format(fmt, v))
            if not InCombatLockdown() then SVRE:RefreshAll() end
        end)
        return s
    end

    local function MakeCheckBox(parent, key, label, y, requiresReload)
        local cb = CreateFrame("CheckButton", nil, parent, "ChatConfigCheckButtonTemplate")
        cb:SetPoint("TOPLEFT", 40, y); cb:SetChecked(RaidFrameOptionsDB[key])
        cb.Text:SetText(label)
        cb:SetScript("OnClick", function(self) 
            RaidFrameOptionsDB[key] = self:GetChecked()
            if not InCombatLockdown() then SVRE:RefreshAll() end
            if requiresReload then StaticPopup_Show("SVRE_RELOAD_PROMPT") end
        end)
        return cb
    end

    local function MakeGenericDropDown(parent, key, label, y, options)
        local lbl = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        lbl:SetPoint("TOPLEFT", 40, y); lbl:SetText(label)
        local dd = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
        dd:SetPoint("TOPLEFT", 160, y + 8); dd:SetWidth(160)
        local function UpdateDisplay() dd:SetDefaultText(RaidFrameOptionsDB[key] or "None") end
        dd:SetupMenu(function(dropdown, rootDescription)
            for _, val in ipairs(options) do
                rootDescription:CreateButton(val, function() 
                    RaidFrameOptionsDB[key] = val
                    UpdateDisplay(); SVRE:RefreshAll()
                end)
            end
        end)
        UpdateDisplay()
    end
    
    local function MakeLabel(parent, text, y, font, r, g, b)
        local lbl = parent:CreateFontString(nil, "OVERLAY", font or "GameFontNormal")
        lbl:SetPoint("TOP", parent, "TOP", 0, y); lbl:SetWidth(380); lbl:SetJustifyH("CENTER"); lbl:SetWordWrap(true); lbl:SetText(text)
        if r then lbl:SetTextColor(r, g or 1, b or 1) end
        return lbl
    end

    -- Tab 1: Global Settings
    local auraHeader = f.tab1:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    auraHeader:SetPoint("TOPLEFT", 40, -50); auraHeader:SetText("Aura Countdown Settings")
    MakeCheckBox(f.tab1, "showDuration", "Show Duration Number Text", -80)
    MakeCheckBox(f.tab1, "reverseSwipe", "Reverse Swipe Direction", -110)
    MakeCheckBox(f.tab1, "disableBuffSwipe", "Disable Swipe (Buffs)", -140)
    MakeCheckBox(f.tab1, "disableDebuffSwipe", "Disable Swipe (Debuffs)", -170)

    -- Tab 2: Party and Raid Aura Scaling
    local partyHeader = f.tab2:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    partyHeader:SetPoint("TOPLEFT", 40, -40); partyHeader:SetText("Party Frame Auras")
    MakeSlider(f.tab2, "partyBuffSize", "Buff Size", 30, -80, 10, 40, false, 150)
    MakeSlider(f.tab2, "partyDebuffSize", "Debuff Size", 220, -80, 10, 40, false, 150)
    MakeSlider(f.tab2, "partyBuffTimerScale", "Buff Duration Text Scale", 30, -120, 0.1, 2.0, true, 150)
    MakeSlider(f.tab2, "partyDebuffTimerScale", "Debuff Duration Text Scale", 220, -120, 0.1, 2.0, true, 150)
    
    local raidHeader = f.tab2:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    raidHeader:SetPoint("TOPLEFT", 40, -180); raidHeader:SetText("Raid Frame Auras")
    MakeSlider(f.tab2, "raidBuffSize", "Buff Size", 30, -220, 10, 40, false, 150)
    MakeSlider(f.tab2, "raidDebuffSize", "Debuff Size", 220, -220, 10, 40, false, 150)
    MakeSlider(f.tab2, "raidBuffTimerScale", "Buff Duration Text Scale", 30, -260, 0.1, 2.0, true, 150)
    MakeSlider(f.tab2, "raidDebuffTimerScale", "Debuff Duration Text Scale", 220, -260, 0.1, 2.0, true, 150)
    MakeSlider(f.tab2, "importantDebuffScale", "Important Debuff Scale", 130, -300, 0.1, 2.0, true, 150)
    
    MakeLabel(f.tab2, "Use the below options to disable customizations and use the standard Blizzard auras:", -340, "GameFontHighlight")
    MakeLabel(f.tab2, "* Requires UI Reload", -370, "GameFontNormalSmall", 1, 0, 0)
    MakeCheckBox(f.tab2, "useNativeRaidBuffs", "Use native Blizzard Buffs (Raid)", -390, true)
    MakeCheckBox(f.tab2, "useNativeRaidDebuffs", "Use native Blizzard Debuffs (Raid)", -410, true)
    MakeCheckBox(f.tab2, "useNativePartyBuffs", "Use native Blizzard Buffs (Party)", -430, true)
    MakeCheckBox(f.tab2, "useNativePartyDebuffs", "Use native Blizzard Debuffs (Party)", -450, true)

    -- Tab 3: Misc
    MakeCheckBox(f.tab3, "enableGreyAbsorb", "Enable Overshield Overlay", -40)
    MakeGenericDropDown(f.tab3, "absorbAnchorPos", "Overshield Anchor:", -70, {"LEFT","RIGHT"})
    MakeSlider(f.tab3, "aggroScale", "Aggro Highlight (Border) Scale", 40, -110, 0.1, 1.5, true, 250)
    MakeCheckBox(f.tab3, "showRoleIcons", "Show Role Icons", -150)
    MakeSlider(f.tab3, "roleIconScale", "Role Icon Scale", 220, -150, 0.1, 2.0, true, 150)
    MakeGenericDropDown(f.tab3, "centerIconPos", "Defensive Icon Position:", -210, {"CENTER", "TOP", "BOTTOM", "LEFT", "RIGHT", "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT"})
    MakeSlider(f.tab3, "centerIconScale", "Defensive Icon Scale", 40, -250, 0.1, 3.0, true, 250)
    MakeCheckBox(f.tab3, "reverseBuffs", "Reverse Buff Sorting", -310)

    local colorHeader = f.tab3:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    colorHeader:SetPoint("TOPLEFT", 40, -370); colorHeader:SetText("Experimental Health Color Change")
    MakeCheckBox(f.tab3, "enableBarColor", "Enable health bar color change when ANY buff is visible on the frame", -400)
    
    local colorBtn = CreateFrame("Button", nil, f.tab3, "UIPanelButtonTemplate")
    colorBtn:SetSize(100, 25); colorBtn:SetPoint("TOPLEFT", 40, -430); colorBtn:SetText("Pick Color")
    
    local hexBox = CreateFrame("EditBox", nil, f.tab3, "InputBoxTemplate")
    hexBox:SetSize(70, 25); hexBox:SetPoint("LEFT", colorBtn, "RIGHT", 15, 0); hexBox:SetAutoFocus(false); hexBox:SetMaxLetters(6); hexBox:SetText(RaidFrameOptionsDB.barColorHex or "ffffff")

    local function SyncColor(r, g, b, fromHex)
        RaidFrameOptionsDB.barColorR, RaidFrameOptionsDB.barColorG, RaidFrameOptionsDB.barColorB = r, g, b
        local hex = RGBToHex(r, g, b)
        RaidFrameOptionsDB.barColorHex = hex
        if not fromHex then hexBox:SetText(hex) end
        SVRE:RefreshAll()
    end

    colorBtn:SetScript("OnClick", function()
        ColorPickerFrame:SetupColorPickerAndShow({
            r = RaidFrameOptionsDB.barColorR, g = RaidFrameOptionsDB.barColorG, b = RaidFrameOptionsDB.barColorB,
            swatchFunc = function() SyncColor(ColorPickerFrame:GetColorRGB()) end,
            cancelFunc = function(old) SyncColor(old.r, old.g, old.b) end
        })
    end)

    hexBox:SetScript("OnEnterPressed", function(self)
        local r, g, b = HexToRGB(self:GetText())
        SyncColor(r, g, b, true)
        self:ClearFocus()
    end)

    -- Tab 4: Edit Mode Layouts
    local editmodeHeader = f.tab4:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    editmodeHeader:SetPoint("TOPLEFT", 40, -40); editmodeHeader:SetText("Automatically switch Edit Mode profile depending on Instance Type/Size")
    MakeCheckBox(f.tab4, "autoSwitchLayout", "Enable Auto-Layout Switching", -80)
    local layouts = {"None"}
    if EditModeManagerFrame then for _, layout in ipairs(EditModeManagerFrame:GetLayouts()) do table.insert(layouts, layout.layoutName) end end
    MakeGenericDropDown(f.tab4, "profileMain", "World:", -130, layouts)
    MakeGenericDropDown(f.tab4, "profile5Man", "5-Man:", -170, layouts)
    MakeGenericDropDown(f.tab4, "profile10Man", "10-Man:", -210, layouts)
    MakeGenericDropDown(f.tab4, "profile25Man", "25-Man:", -250, layouts)
    MakeGenericDropDown(f.tab4, "profile30Man", "30-Man:", -290, layouts)
    MakeGenericDropDown(f.tab4, "profile40Man", "40-Man:", -330, layouts)
    MakeGenericDropDown(f.tab4, "profilePvP", "PvP:", -370, layouts)

    -- Tab system
    f.Tabs = {}
    local function CreateTab(id, text, container)
        local b = CreateFrame("Button", "SVRETab"..id, f, "PanelTabButtonTemplate")
        b:SetID(id); b:SetText(text)
        b:SetScript("OnClick", function(self)
            f.tab1:Hide(); f.tab2:Hide(); f.tab3:Hide(); f.tab4:Hide()
            container:Show(); PanelTemplates_SetTab(f, self:GetID())
        end)
        f.Tabs[id] = b
        if id == 1 then b:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 15, 2) else b:SetPoint("TOPLEFT", f.Tabs[id-1], "TOPRIGHT", 5, 0) end
        return b
    end

    CreateTab(1, "General", f.tab1); CreateTab(2, "Auras", f.tab2); CreateTab(3, "Misc", f.tab3); CreateTab(4, "Layouts", f.tab4)
    PanelTemplates_SetNumTabs(f, 4); PanelTemplates_SetTab(f, 1)
    self.gui = f
end

function SVRE:RefreshAll()
    if InCombatLockdown() then return end
    if CompactRaidFrameContainer and CompactRaidFrameContainer.ApplyToFrames then
        CompactRaidFrameContainer:ApplyToFrames("normal", UpdateUnitFrames)
    end
    if CompactPlayerFrame then UpdateUnitFrames(CompactPlayerFrame) end
end

function SVRE:ToggleGUI()
    if not SVRE.gui then SVRE:CreateGUI() end
    if SVRE.gui:IsShown() then SVRE.gui:Hide() else SVRE.gui:Show() end
end

-- =====================================================
-- Slash Commands & Init
-- =====================================================

SLASH_SVRE1 = "/svre"
SlashCmdList["SVRE"] = function() SVRE:ToggleGUI() end

local e = CreateFrame("Frame")
e:RegisterEvent("PLAYER_LOGIN")
e:RegisterEvent("PLAYER_REGEN_ENABLED")
e:RegisterEvent("ZONE_CHANGED_NEW_AREA")
e:RegisterEvent("PLAYER_ENTERING_WORLD")
e:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        InitDB()
        hooksecurefunc("CompactUnitFrame_UpdateAuras", function(frame) if frame and not frame:IsForbidden() then UpdateUnitFrames(frame) end end)
        hooksecurefunc("CompactUnitFrame_UpdateCenterStatusIcon", function(frame) if frame and not frame:IsForbidden() then UpdateUnitFrames(frame) end end)
        hooksecurefunc("CompactUnitFrame_UpdateRoleIcon", function(frame) if frame and not frame:IsForbidden() then UpdateUnitFrames(frame) end end)
        C_Timer.After(2, function() SVRE:SwitchLayoutByInstance() end)
        SVRE:CreateMinimapButton()
    elseif event == "PLAYER_REGEN_ENABLED" then SVRE:RefreshAll()
    elseif event == "ZONE_CHANGED_NEW_AREA" or event == "PLAYER_ENTERING_WORLD" then
        C_Timer.After(1, function() SVRE:SwitchLayoutByInstance() end)
    end
end)

-- ============================================================
-- FEATURE: CUSTOM HEALTH BAR COLOR & ABSORBS
-- ============================================================

local function HasActiveBuff(frame)
    local unit = frame.unit
    if not unit or not UnitExists(unit) or not frame.buffFrames then return false end
    local inCombat, currentTime = InCombatLockdown(), GetTime()
    for i = 1, #frame.buffFrames do
        local buffFrame = frame.buffFrames[i]
        if buffFrame and buffFrame:IsShown() then
            if inCombat then return true end
            local aura = C_UnitAuras.GetAuraDataByAuraInstanceID(unit, buffFrame.auraInstanceID)
            if aura and aura.duration and aura.duration > 0 and (aura.expirationTime - currentTime < 60) then
                return true
            end
        end
    end
    return false
end

local isColorLocked = false
local function UpdateFrameColor(frame)
    if isColorLocked or not frame or frame:IsForbidden() or not frame.healthBar then return end
    local db = RaidFrameOptionsDB
    if not db or not db.enableBarColor then
        isColorLocked = true
        pcall(CompactUnitFrame_UpdateHealthColor, frame)
        isColorLocked = false
        return 
    end
    local shouldChangeColor = HasActiveBuff(frame)
    isColorLocked = true
    pcall(function()
        if shouldChangeColor then
            frame.healthBar:SetStatusBarColor(db.barColorR or 1, db.barColorG or 1, db.barColorB or 1, 1)
        else
            CompactUnitFrame_UpdateHealthColor(frame)
        end
    end)
    isColorLocked = false
end

hooksecurefunc("CompactUnitFrame_UpdateAuras", UpdateFrameColor)
hooksecurefunc("CompactUnitFrame_UpdateHealthColor", function(frame) if not isColorLocked then UpdateFrameColor(frame) end end)


-- ============================================================
-- FEATURE: OVERSHIELD OVERLAY
-- ============================================================
local function UpdateAbsorbSync(frame)
    if not frame or frame:IsForbidden() or not frame.healthBar then return end
    
    local db = RaidFrameOptionsDB
    local enabled = db.enableGreyAbsorb
    local anchorPos = db.absorbAnchorPos
    
    if not frame.SVRE_AbsorbBar then
        local bar = CreateFrame("StatusBar", nil, frame)
        bar:SetAllPoints(frame.healthBar)
        bar:SetFrameLevel(frame:GetFrameLevel() + 5)
        bar:SetOrientation("HORIZONTAL")
        
        bar:SetStatusBarTexture("Interface\\RaidFrame\\Shield-Overlay")
        local tex = bar:GetStatusBarTexture()
        if tex then 
            tex:SetTexture("Interface\\RaidFrame\\Shield-Overlay", "REPEAT", "REPEAT")
            tex:SetHorizTile(true) 
            tex:SetVertTile(true) 
        end
        bar:SetStatusBarColor(0.55, 0.55, 0.55, 0.6)
        bar:SetMouseClickEnabled(false)
        bar:Hide()
        frame.SVRE_AbsorbBar = bar
    end
    
    if anchorPos == "RIGHT" then
        frame.SVRE_AbsorbBar:SetReverseFill(true)
    else
        frame.SVRE_AbsorbBar:SetReverseFill(false)
    end

    local nativeGlow = frame.overAbsorbGlow
    if nativeGlow then nativeGlow:SetAlpha(0) end

    if enabled and nativeGlow and nativeGlow:IsShown() then
        pcall(function()
            local unit = frame.displayedUnit or frame.unit
            frame.SVRE_AbsorbBar:SetMinMaxValues(0, UnitHealthMax(unit) or 1)
            frame.SVRE_AbsorbBar:SetValue(UnitGetTotalAbsorbs(unit) or 0)
        end)
        frame.SVRE_AbsorbBar:Show()
    else
        if nativeGlow then nativeGlow:SetAlpha(1) end
        if frame.SVRE_AbsorbBar then frame.SVRE_AbsorbBar:Hide() end
    end
end

hooksecurefunc("CompactUnitFrame_UpdateHealth", UpdateAbsorbSync)
hooksecurefunc("CompactUnitFrame_UpdateStatusText", UpdateAbsorbSync)
hooksecurefunc("CompactUnitFrame_SetUpFrame", function(frame)
    if frame:IsForbidden() or frame.SVRE_SyncTicker then return end
    frame.SVRE_SyncTicker = C_Timer.NewTicker(0.2, function() UpdateAbsorbSync(frame) end)
end)

-- ============================================================
-- FEATURE: MINIMAP BUTTON
-- ============================================================

function SVRE:CreateMinimapButton()
    if self.MinimapButton then return end
    
    local btn = CreateFrame("Button", "SVRE_MinimapButton", Minimap)
    btn:SetSize(31, 31)
    btn:SetFrameStrata("MEDIUM")
    btn:SetFrameLevel(8)
    btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    
    -- Icon
    local icon = btn:CreateTexture(nil, "BACKGROUND")
    icon:SetTexture("Interface\\Icons\\inv_misc_organ_03") -- Vibey heart/organ icon
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER", 0, 0)
    
    -- Border
    local overlay = btn:CreateTexture(nil, "OVERLAY")
    overlay:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    overlay:SetSize(53, 53)
    overlay:SetPoint("TOPLEFT")
    
    btn:RegisterForClicks("AnyUp")
    btn:RegisterForDrag("LeftButton")
    
    local function UpdatePosition()
        local angle = RaidFrameOptionsDB.minimapPos or 45
        btn:SetPoint("TOPLEFT", Minimap, "TOPLEFT", 52 - (80 * math.cos(math.rad(angle))), (80 * math.sin(math.rad(angle))) - 52)
    end

    btn:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", function()
        local x, y = GetCursorPosition()
        local x_min, y_min = Minimap:GetLeft(), Minimap:GetBottom()
        local scale = Minimap:GetEffectiveScale()
        x, y = (x/scale) - (x_min + 70), (y/scale) - (y_min + 70)
        RaidFrameOptionsDB.minimapPos = math.deg(math.atan2(y, x))
        UpdatePosition()
    end) end)
    
    btn:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    btn:SetScript("OnClick", function(self, button) SVRE:ToggleGUI() end)
    
    btn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Serina's Vibecoded Enhancements")
        GameTooltip:AddLine("|cffFFFFFFClick to toggle settings.|r", 1, 1, 1)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", GameTooltip_Hide)
    
    UpdatePosition()
    self.MinimapButton = btn
end