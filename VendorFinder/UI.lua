--[[----------------------------------------------------------------------------
    VendorFinder - user interface
    Map-book styled window: search, filters, zone vendor list, map with pins,
    vendor details, zone picker, tracking HUD arrow and slash commands.
    ----------------------------------------------------------------------------]]

local VF = _G.VendorFinder
local UI = {}
VF.UI = UI

local WHITE = "Interface\\Buttons\\WHITE8X8"
local TOOLTIP_BORDER = "Interface\\Tooltips\\UI-Tooltip-Border"
local TOOLTIP_BG = "Interface\\Tooltips\\UI-Tooltip-Background"
local PIN_TEXTURE = "Interface\\AddOns\\VendorFinder\\Media\\Pin"

local ROW_HEIGHT = 30
local VISIBLE_ROWS = 13
local ZONE_ROW_HEIGHT = 24
local ZONE_VISIBLE_ROWS = 14
local SUGGEST_ROWS = 8
local SUGGEST_ROW_HEIGHT = 22

-- FauxScrollFrame stores the current row separately from the scroll frame.
-- SetVerticalScroll(0) alone leaves that row offset untouched, so switching
-- to a shorter list (another zone) can render only empty rows.
local function ResetFauxScroll(scroll)
    if not scroll then return end
    scroll.offset = 0
    if FauxScrollFrame_SetOffset then
        FauxScrollFrame_SetOffset(scroll, 0)
    end
    if scroll.SetVerticalScroll then scroll:SetVerticalScroll(0) end
    local name = scroll.GetName and scroll:GetName()
    local bar = (name and _G[name .. "ScrollBar"]) or scroll.scrollBar or scroll.ScrollBar
    if type(bar) == "table" and bar.SetValue then bar:SetValue(0) end
end

local function SafeScrollOffset(scroll, total, visibleRows, rowHeight)
    local offset = (FauxScrollFrame_GetOffset and FauxScrollFrame_GetOffset(scroll)) or scroll.offset or 0
    local maxOffset = math.max(0, (total or 0) - (visibleRows or 0))
    if offset < 0 then offset = 0 end
    if offset > maxOffset then
        offset = maxOffset
        scroll.offset = offset
        if FauxScrollFrame_SetOffset then
            FauxScrollFrame_SetOffset(scroll, offset)
        end
        if scroll.SetVerticalScroll then
            scroll:SetVerticalScroll(offset * (rowHeight or ROW_HEIGHT))
        end
        local name = scroll.GetName and scroll:GetName()
        local bar = (name and _G[name .. "ScrollBar"]) or scroll.scrollBar or scroll.ScrollBar
        if type(bar) == "table" and bar.SetValue then
            bar:SetValue(offset * (rowHeight or ROW_HEIGHT))
        end
    end
    return offset
end

local QUALITY_FALLBACK = {
    { 0.62, 0.62, 0.62 }, { 1.00, 1.00, 1.00 }, { 0.12, 1.00, 0.00 },
    { 0.00, 0.44, 1.00 }, { 0.64, 0.21, 0.93 }, { 1.00, 0.50, 0.00 },
    { 0.90, 0.80, 0.50 }, { 0.90, 0.80, 0.50 },
}

local function ItemColor(itemID)
    local info = VF_ITEMS[itemID]
    local quality = info and info[2] or 1
    local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    if color then return color.r, color.g, color.b end
    local fallback = QUALITY_FALLBACK[quality + 1] or QUALITY_FALLBACK[2]
    return fallback[1], fallback[2], fallback[3]
end

local function ColorText(r, g, b, text)
    return string.format("|cff%02x%02x%02x%s|r",
        math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5), text)
end

local function DistanceText(distance)
    if not distance then return "" end
    if distance >= 1000 then return string.format("%.0f yards", distance) end
    return string.format("%d yards", math.floor(distance + 0.5))
end

local function FrameBackdrop(frame, edge, alpha)
    frame:SetBackdrop({
        bgFile = TOOLTIP_BG,
        edgeFile = edge or TOOLTIP_BORDER,
        tile = true, tileSize = 16, edgeSize = 14,
        insets = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    frame:SetBackdropColor(0.02, 0.025, 0.04, alpha or 0.86)
    frame:SetBackdropBorderColor(0.55, 0.45, 0.28, 1)
end

local function PanelBackdrop(frame)
    frame:SetBackdrop({
        bgFile = TOOLTIP_BG,
        edgeFile = TOOLTIP_BORDER,
        tile = true, tileSize = 16, edgeSize = 12,
        insets = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    frame:SetBackdropColor(0.01, 0.015, 0.03, 0.78)
    frame:SetBackdropBorderColor(0.38, 0.33, 0.22, 0.9)
end

local function CreateButton(parent, text, width, height)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width or 80, height or 22)
    button:SetText(text or "")
    return button
end

local function CreateLabel(parent, font, text)
    local label = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    label:SetText(text or "")
    return label
end

------------------------------------------------------------------------------
-- Filter helpers
------------------------------------------------------------------------------
function UI:GetFilterKey()
    local key = self.db and self.db.filter
    if not key or not VF.CATEGORY_LABEL[key] then key = "all" end
    return key
end

function UI:GetFactionOnly()
    return self.db and self.db.factionOnly or false
end

function UI:GetSearchText()
    return self.searchBox and self.searchBox:GetText() or ""
end

function UI:ClearSearch()
    self.suppressText = true
    self.searchBox:SetText("")
    self.suppressText = false
    self.searchItem = nil
    self.searchDirty = nil
    self:HideSuggestions()
    self:UpdateSearchPlaceholder()
    self:RefreshList()
end

------------------------------------------------------------------------------
-- Window construction
------------------------------------------------------------------------------
function UI:Create()
    if self.main then return self.main end

    self.db = VendorFinder.db

    local frame = CreateFrame("Frame", "VendorFinderFrame", UIParent)
    frame:SetSize(800, 600)
    frame:SetPoint("CENTER", UIParent, "CENTER", 0, 30)
    frame:SetFrameStrata("DIALOG")
    frame:SetToplevel(true)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 32, edgeSize = 32,
        insets = { left = 11, right = 12, top = 12, bottom = 11 },
    })
    frame:SetBackdropColor(1, 1, 1, 1)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint(1)
        local db = VendorFinder.db
        db.winPoint = { point, relPoint, x, y }
    end)
    frame:Hide()

    self.main = frame
    table.insert(UISpecialFrames, "VendorFinderFrame")

    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -4)
    close:SetScript("OnClick", function() frame:Hide() end)

    local title = CreateLabel(frame, "GameFontNormalLarge", "VendorFinder")
    title:SetPoint("TOPLEFT", frame, "TOPLEFT", 26, -14)
    title:SetTextColor(1, 0.84, 0.32)

    local subtitle = CreateLabel(frame, "GameFontHighlightSmall",
        "Vendors, services and sold items on the world map")
    subtitle:SetPoint("TOPLEFT", title, "TOPLEFT", 0, -20)
    subtitle:SetTextColor(0.72, 0.7, 0.65)

    local divider = frame:CreateTexture(nil, "ARTWORK")
    divider:SetTexture(WHITE)
    divider:SetVertexColor(0.66, 0.54, 0.28, 0.7)
    divider:SetPoint("TOPLEFT", frame, "TOPLEFT", 22, -60)
    divider:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -22, -60)
    divider:SetHeight(1)

    -- Search box ------------------------------------------------------------
    local search = CreateFrame("EditBox", "VendorFinderSearchBox", frame, "InputBoxTemplate")
    search:SetSize(298, 28)
    search:SetPoint("TOPLEFT", frame, "TOPLEFT", 24, -70)
    search:SetAutoFocus(false)
    search:SetTextInsets(8, 26, 0, 0)
    search:SetFontObject(ChatFontNormal)
    search:SetScript("OnEscapePressed", function(self)
        UI:HideSuggestions()
        self:ClearFocus()
    end)
    search:SetScript("OnTextChanged", function(self)
        if UI.suppressText then
            UI:UpdateSearchPlaceholder()
            return
        end
        -- Typing replaces any item selected from the dropdown.
        UI.searchItem = nil
        UI.searchDirty = GetTime()
        UI.suggestDirty = GetTime()
        UI:UpdateSearchPlaceholder()
    end)
    search:SetScript("OnEnterPressed", function(self)
        local list = UI.suggestionList
        -- Only complete a suggestion the user actually highlighted.  A plain
        -- Enter runs the typed text as a search (e.g. "ammo" stays broad).
        if UI.suggest and UI.suggest:IsShown() and list and #list > 0
            and UI.suggestionIndex then
            UI:ApplySuggestion(list[UI.suggestionIndex])
            return
        end
        self:ClearFocus()
        UI:HideSuggestions()
        UI:RefreshList()
    end)
    self.searchBox = search

    local placeholder = search:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    placeholder:SetPoint("LEFT", search, "LEFT", 8, 0)
    placeholder:SetText("Search vendor, service or item...")
    placeholder:SetTextColor(0.55, 0.55, 0.55)
    placeholder:SetJustifyH("LEFT")
    self.searchPlaceholder = placeholder

    local clear = CreateFrame("Button", nil, search)
    clear:SetSize(18, 18)
    clear:SetPoint("RIGHT", search, "RIGHT", -6, 0)
    local clearText = clear:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    clearText:SetPoint("CENTER")
    clearText:SetText("x")
    clearText:SetTextColor(0.8, 0.8, 0.8)
    clear:SetScript("OnClick", function()
        UI:ClearSearch()
    end)
    clear:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Clear search", 1, 1, 1)
        GameTooltip:Show()
    end)
    clear:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- Search suggestion dropdown -------------------------------------------
    local suggest = CreateFrame("Frame", "VendorFinderSuggest", frame)
    suggest:SetPoint("TOPLEFT", search, "BOTTOMLEFT", 0, -2)
    suggest:SetSize(298, SUGGEST_ROWS * SUGGEST_ROW_HEIGHT + 8)
    suggest:SetFrameLevel(frame:GetFrameLevel() + 25)
    FrameBackdrop(suggest)
    suggest:Hide()
    suggest.rows = {}
    for i = 1, SUGGEST_ROWS do
        local row = CreateFrame("Button", nil, suggest)
        row:SetPoint("TOPLEFT", suggest, "TOPLEFT", 4, -4 - (i - 1) * SUGGEST_ROW_HEIGHT)
        row:SetPoint("TOPRIGHT", suggest, "TOPRIGHT", -4, -4 - (i - 1) * SUGGEST_ROW_HEIGHT)
        row:SetHeight(SUGGEST_ROW_HEIGHT)

        local sel = row:CreateTexture(nil, "BACKGROUND")
        sel:SetAllPoints(row)
        sel:SetTexture(WHITE)
        sel:SetVertexColor(0.95, 0.78, 0.32, 0.2)
        sel:Hide()
        row.sel = sel

        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(row)
        hl:SetTexture(WHITE)
        hl:SetVertexColor(0.95, 0.78, 0.32, 0.12)

        local swatch = row:CreateTexture(nil, "ARTWORK")
        swatch:SetSize(8, 8)
        swatch:SetPoint("LEFT", row, "LEFT", 4, 0)
        swatch:SetTexture(WHITE)
        row.swatch = swatch

        local label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        label:SetPoint("LEFT", row, "LEFT", 18, 0)
        label:SetPoint("RIGHT", row, "RIGHT", -78, 0)
        label:SetJustifyH("LEFT")
        label:SetWordWrap(false)
        row.label = label

        local hint = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        hint:SetPoint("RIGHT", row, "RIGHT", -4, 0)
        hint:SetWidth(72)
        hint:SetJustifyH("RIGHT")
        row.hint = hint

        row:SetScript("OnClick", function(self)
            UI:ApplySuggestion(self.suggestion)
        end)
        row:SetScript("OnEnter", function(self)
            if self.suggestion then
                UI.suggestionIndex = self.index
                UI:UpdateSuggestionHighlight()
            end
        end)
        suggest.rows[i] = row
    end
    self.suggest = suggest

    search:SetScript("OnEditFocusGained", function() UI:UpdateSuggestions() end)
    search:SetScript("OnEditFocusLost", function() UI.suggestHideAt = GetTime() + 0.2 end)
    search:SetScript("OnKeyDown", function(_, key)
        if key == "DOWN" then UI:MoveSuggestion(1) end
        if key == "UP" then UI:MoveSuggestion(-1) end
    end)
    search:SetScript("OnTabPressed", function()
        local list = UI.suggestionList
        if list and #list > 0 then UI:ApplySuggestion(list[UI.suggestionIndex or 1]) end
    end)

    -- Filter dropdown -------------------------------------------------------
    local filter = CreateFrame("Frame", "VendorFinderFilterDropDown", frame, "UIDropDownMenuTemplate")
    filter:SetPoint("TOPLEFT", frame, "TOPLEFT", 330, -66)
    UIDropDownMenu_SetWidth(filter, 148)
    UIDropDownMenu_Initialize(filter, function(_, level)
        local info = UIDropDownMenu_CreateInfo()
        info.text = "Show"
        info.isTitle = 1
        info.notCheckable = 1
        UIDropDownMenu_AddButton(info, level)
        for i = 1, #VF.CATEGORY_MENU do
            local entry = VF.CATEGORY_MENU[i]
            local item = UIDropDownMenu_CreateInfo()
            item.text = entry[2]
            item.value = entry[1]
            item.checked = (UI:GetFilterKey() == entry[1])
            item.func = function()
                UI:SetFilter(entry[1])
            end
            UIDropDownMenu_AddButton(item, level)
        end
    end)
    UIDropDownMenu_SetText(filter, VF.CATEGORY_LABEL[UI:GetFilterKey()])
    self.filterDropdown = filter

    -- Faction checkbox ------------------------------------------------------
    local faction = CreateFrame("CheckButton", "VendorFinderFactionCheck", frame, "UICheckButtonTemplate")
    faction:SetSize(26, 26)
    faction:SetPoint("TOPLEFT", frame, "TOPLEFT", 560, -71)
    faction:SetScript("OnClick", function(self)
        UI.db.factionOnly = self:GetChecked() and true or false
        UI:RefreshList()
        if VF.Map and VF.Map.canvas then VF.Map:BuildPins() end
    end)
    faction:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("My faction only", 1, 0.82, 0)
        GameTooltip:AddLine("Hide vendors that do not serve your faction.", 0.8, 0.8, 0.8)
        GameTooltip:Show()
    end)
    faction:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.factionCheck = faction
    local factionLabel = CreateLabel(frame, "GameFontHighlightSmall", "My faction")
    factionLabel:SetPoint("LEFT", faction, "RIGHT", 0, 0)

    -- Left panel ------------------------------------------------------------
    local listHeader = CreateLabel(frame, "GameFontNormal", "Vendors")
    listHeader:SetPoint("TOPLEFT", frame, "TOPLEFT", 24, -102)
    listHeader:SetTextColor(0.95, 0.85, 0.55)
    self.listHeader = listHeader

    local listCount = CreateLabel(frame, "GameFontHighlightSmall", "")
    listCount:SetPoint("TOPRIGHT", frame, "TOPLEFT", 250, -104)
    listCount:SetJustifyH("RIGHT")
    listCount:SetTextColor(0.7, 0.7, 0.65)
    self.listCount = listCount

    local listPanel = CreateFrame("Frame", nil, frame)
    listPanel:SetPoint("TOPLEFT", frame, "TOPLEFT", 20, -122)
    listPanel:SetPoint("BOTTOMRIGHT", frame, "BOTTOMLEFT", 256, 58)
    PanelBackdrop(listPanel)
    self.listPanel = listPanel

    local empty = CreateLabel(listPanel, "GameFontDisable", "No vendors found.\nTry another search or clear filters.")
    empty:SetPoint("TOPLEFT", listPanel, "TOPLEFT", 12, -18)
    empty:SetPoint("TOPRIGHT", listPanel, "TOPRIGHT", -28, -18)
    empty:SetJustifyH("CENTER")
    empty:SetJustifyV("TOP")
    empty:Hide()
    self.emptyText = empty

    local scroll = CreateFrame("ScrollFrame", "VendorFinderListScroll", listPanel, "FauxScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", listPanel, "TOPLEFT", 4, -6)
    scroll:SetPoint("BOTTOMRIGHT", listPanel, "BOTTOMRIGHT", -20, 6)
    scroll:SetScript("OnVerticalScroll", function(self, offset)
        FauxScrollFrame_OnVerticalScroll(self, offset, ROW_HEIGHT, function() UI:UpdateRows() end)
    end)
    self.scroll = scroll

    self.rows = {}
    for i = 1, VISIBLE_ROWS do
        local row = CreateFrame("Button", nil, listPanel)
        row:SetHeight(ROW_HEIGHT)
        row:SetPoint("TOPLEFT", scroll, "TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
        row:SetPoint("RIGHT", scroll, "RIGHT", -18, 0)
        row:SetFrameLevel(scroll:GetFrameLevel() + 2)

        local highlight = row:CreateTexture(nil, "HIGHLIGHT")
        highlight:SetAllPoints(row)
        highlight:SetTexture(WHITE)
        highlight:SetVertexColor(0.9, 0.8, 0.5, 0.12)

        local selected = row:CreateTexture(nil, "BACKGROUND")
        selected:SetAllPoints(row)
        selected:SetTexture(WHITE)
        selected:SetVertexColor(1, 0.82, 0.3, 0.14)
        selected:Hide()
        row.selected = selected

        local accent = row:CreateTexture(nil, "ARTWORK")
        accent:SetSize(3, ROW_HEIGHT - 8)
        accent:SetPoint("LEFT", row, "LEFT", 0, 0)
        accent:SetTexture(WHITE)
        row.accent = accent

        local name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        name:SetPoint("TOPLEFT", row, "TOPLEFT", 8, -3)
        name:SetPoint("TOPRIGHT", row, "TOPRIGHT", -64, -3)
        name:SetJustifyH("LEFT")
        name:SetHeight(12)
        row.name = name

        local sub = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        sub:SetPoint("TOPLEFT", row, "TOPLEFT", 8, -16)
        sub:SetPoint("TOPRIGHT", row, "TOPRIGHT", -64, -16)
        sub:SetJustifyH("LEFT")
        sub:SetHeight(11)
        row.sub = sub

        local distance = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        distance:SetPoint("TOPRIGHT", row, "TOPRIGHT", -4, -8)
        distance:SetWidth(58)
        distance:SetJustifyH("RIGHT")
        distance:SetTextColor(0.6, 0.8, 0.65)
        row.distance = distance

        row:SetScript("OnClick", function(self) UI:RowOnClick(self) end)
        row:SetScript("OnEnter", function(self) UI:RowOnEnter(self) end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)

        self.rows[i] = row
    end

    -- Map ---------------------------------------------------------------
    local bezel = CreateFrame("Frame", nil, frame)
    bezel:SetSize(505, 338)
    bezel:SetPoint("TOPLEFT", frame, "TOPLEFT", 266, -102)
    bezel:SetBackdrop({
        bgFile = WHITE,
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = false, edgeSize = 14,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    bezel:SetBackdropColor(0, 0, 0, 1)
    bezel:SetBackdropBorderColor(0.6, 0.5, 0.3, 1)
    self.bezel = bezel

    local canvas = VF.Map:Create(frame)
    canvas:SetPoint("TOPLEFT", frame, "TOPLEFT", 268, -104)
    self.canvas = canvas

    local mapTitleBar = CreateFrame("Frame", nil, canvas)
    mapTitleBar:SetPoint("TOPLEFT", canvas, "TOPLEFT", 0, 0)
    mapTitleBar:SetPoint("TOPRIGHT", canvas, "TOPRIGHT", 0, 0)
    mapTitleBar:SetHeight(22)
    mapTitleBar:SetFrameLevel((canvas:GetFrameLevel() or 1) + 10)
    local titleBg = mapTitleBar:CreateTexture(nil, "BACKGROUND")
    titleBg:SetAllPoints(mapTitleBar)
    titleBg:SetTexture(WHITE)
    titleBg:SetVertexColor(0, 0, 0, 0.52)
    local mapTitle = CreateLabel(mapTitleBar, "GameFontNormal", "")
    mapTitle:SetPoint("LEFT", mapTitleBar, "LEFT", 8, 0)
    mapTitle:SetTextColor(1, 0.88, 0.55)
    self.mapTitle = mapTitle
    local mapSub = CreateLabel(mapTitleBar, "GameFontHighlightSmall", "")
    mapSub:SetPoint("RIGHT", mapTitleBar, "RIGHT", -8, 0)
    mapSub:SetTextColor(0.75, 0.75, 0.7)
    self.mapSub = mapSub

    local mapFooter = CreateFrame("Frame", nil, canvas)
    mapFooter:SetPoint("BOTTOMLEFT", canvas, "BOTTOMLEFT", 0, 0)
    mapFooter:SetPoint("BOTTOMRIGHT", canvas, "BOTTOMRIGHT", 0, 0)
    mapFooter:SetHeight(18)
    mapFooter:SetFrameLevel((canvas:GetFrameLevel() or 1) + 10)
    local footerBg = mapFooter:CreateTexture(nil, "BACKGROUND")
    footerBg:SetAllPoints(mapFooter)
    footerBg:SetTexture(WHITE)
    footerBg:SetVertexColor(0, 0, 0, 0.52)
    local coords = CreateLabel(mapFooter, "GameFontHighlightSmall", "")
    coords:SetPoint("LEFT", mapFooter, "LEFT", 8, 0)
    coords:SetTextColor(0.72, 0.85, 0.95)
    self.coordText = coords
    local footerHint = CreateLabel(mapFooter, "GameFontDisableSmall", "Double-click a pin to track")
    footerHint:SetPoint("RIGHT", mapFooter, "RIGHT", -8, 0)
    self.mapFooterHint = footerHint

    -- Detail panel ------------------------------------------------------
    local detail = CreateFrame("Frame", nil, frame)
    detail:SetPoint("TOPLEFT", frame, "TOPLEFT", 268, -446)
    detail:SetSize(505, 108)
    PanelBackdrop(detail)
    self.detail = detail

    local detailName = CreateLabel(detail, "GameFontNormalLarge", "Select a vendor")
    detailName:SetPoint("TOPLEFT", detail, "TOPLEFT", 10, -8)
    detailName:SetTextColor(1, 0.85, 0.4)
    self.detailName = detailName

    local detailRole = CreateLabel(detail, "GameFontHighlightSmall", "")
    detailRole:SetPoint("TOPLEFT", detail, "TOPLEFT", 10, -27)
    detailRole:SetTextColor(0.78, 0.8, 0.85)
    self.detailRole = detailRole

    local detailFaction = CreateLabel(detail, "GameFontHighlightSmall", "")
    detailFaction:SetPoint("TOPRIGHT", detail, "TOPRIGHT", -10, -27)
    detailFaction:SetJustifyH("RIGHT")
    self.detailFaction = detailFaction

    local detailZone = CreateLabel(detail, "GameFontHighlightSmall", "")
    detailZone:SetPoint("TOPLEFT", detail, "TOPLEFT", 10, -43)
    detailZone:SetTextColor(0.7, 0.82, 0.95)
    self.detailZone = detailZone

    local detailDistance = CreateLabel(detail, "GameFontHighlightSmall", "")
    detailDistance:SetPoint("TOPRIGHT", detail, "TOPRIGHT", -10, -43)
    detailDistance:SetJustifyH("RIGHT")
    detailDistance:SetTextColor(0.6, 0.85, 0.7)
    self.detailDistance = detailDistance

    local detailServices = CreateLabel(detail, "GameFontHighlightSmall", "")
    detailServices:SetPoint("TOPLEFT", detail, "TOPLEFT", 10, -59)
    detailServices:SetWidth(330)
    detailServices:SetJustifyH("LEFT")
    detailServices:SetTextColor(0.72, 0.78, 0.72)
    self.detailServices = detailServices

    local detailItems = detail:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    detailItems:SetPoint("TOPLEFT", detail, "TOPLEFT", 10, -75)
    detailItems:SetWidth(236)
    detailItems:SetHeight(30)
    detailItems:SetJustifyH("LEFT")
    detailItems:SetWordWrap(true)
    self.detailItems = detailItems

    local trackButton = CreateButton(detail, "Track", 84, 22)
    trackButton:SetPoint("BOTTOMRIGHT", detail, "BOTTOMRIGHT", -10, 8)
    trackButton:SetScript("OnClick", function() UI:TrackSelected() end)
    self.trackButton = trackButton

    local clearButton = CreateButton(detail, "Clear", 64, 22)
    clearButton:SetPoint("RIGHT", trackButton, "LEFT", -4, 0)
    clearButton:SetScript("OnClick", function()
        VF:Untrack()
        UI:RefreshDetail()
    end)
    self.clearButton = clearButton

    local wpButton = CreateButton(detail, "Waypoint", 84, 22)
    wpButton:SetPoint("RIGHT", clearButton, "LEFT", -4, 0)
    wpButton:SetScript("OnClick", function() UI:SetSelectedWaypoint() end)
    self.waypointButton = wpButton

    -- Footer ------------------------------------------------------------
    local zoneButton = CreateButton(frame, "Zone", 226, 24)
    zoneButton:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 24, 16)
    zoneButton:SetScript("OnClick", function() UI:ToggleZonePicker() end)
    self.zoneButton = zoneButton

    local follow = CreateFrame("CheckButton", "VendorFinderFollowCheck", frame, "UICheckButtonTemplate")
    follow:SetSize(26, 26)
    follow:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 258, 14)
    follow:SetScript("OnClick", function(self)
        UI.db.follow = self:GetChecked() and true or false
        if UI.db.follow and VF.player and VF.player.area then
            VF:SetViewZone(VF.player.area)
        end
    end)
    follow:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Follow player", 1, 0.82, 0)
        GameTooltip:AddLine("Show the zone you are currently in.", 0.8, 0.8, 0.8)
        GameTooltip:Show()
    end)
    follow:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.followCheck = follow
    local followLabel = CreateLabel(frame, "GameFontHighlightSmall", "Follow player")
    followLabel:SetPoint("LEFT", follow, "RIGHT", 0, 0)

    local status = CreateLabel(frame, "GameFontDisableSmall", "")
    status:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -24, 21)
    status:SetJustifyH("RIGHT")
    self.statusText = status

    self:UpdateStatus()

    frame:SetScript("OnShow", function()
        UI:OnShow()
    end)
    frame:SetScript("OnHide", function()
        if UI.zonePicker then UI.zonePicker:Hide() end
        UI:HideSuggestions()
    end)

    local elapsed = 0
    frame:SetScript("OnUpdate", function(_, delta)
        elapsed = elapsed + delta
        if elapsed < 0.2 then return end
        elapsed = 0
        UI:OnUpdate()
    end)

    -- Restore the saved window position.
    local point = VendorFinder.db.winPoint
    if point then
        frame:ClearAllPoints()
        frame:SetPoint(point[1], UIParent, point[2] or point[1], point[3] or 0, point[4] or 0)
    end

    return frame
end

------------------------------------------------------------------------------
-- Status / headers
------------------------------------------------------------------------------
function UI:UpdateStatus(text)
    if not self.statusText then return end
    if text then
        self.statusText:SetText(text)
    else
        self.statusText:SetText(string.format("%d zones  ·  %d vendors  ·  %d items",
            #VF.zoneList, VF.vendorCount or 0, #VF.itemKeys))
    end
end

function UI:UpdateSearchPlaceholder()
    if not self.searchPlaceholder then return end
    if self.searchBox:GetText() == "" then
        self.searchPlaceholder:Show()
    else
        self.searchPlaceholder:Hide()
    end
end

-- Search suggestions -------------------------------------------------------
function UI:HideSuggestions()
    self.suggestionIndex = nil
    if self.suggest then self.suggest:Hide() end
end

function UI:UpdateSuggestionHighlight()
    if not self.suggest then return end
    for i = 1, SUGGEST_ROWS do
        local row = self.suggest.rows[i]
        if row.suggestion and i == self.suggestionIndex then
            row.sel:Show()
        else
            row.sel:Hide()
        end
    end
end

function UI:MoveSuggestion(delta)
    local list = self.suggestionList
    if not list or #list == 0 or not self.suggest or not self.suggest:IsShown() then
        return
    end
    local index = (self.suggestionIndex or 0) + delta
    if index < 1 then
        index = #list
    elseif index > #list then
        index = 1
    end
    self.suggestionIndex = index
    self:UpdateSuggestionHighlight()
end

function UI:UpdateSuggestions()
    if not self.suggest or not self.searchBox then return end
    local text = self:GetSearchText()
    if text == "" or not self.searchBox:HasFocus() then
        self:HideSuggestions()
        return
    end

    local list = VF:BuildSuggestions(text, self:GetFilterKey(), self:GetFactionOnly(), SUGGEST_ROWS)
    self.suggestionList = list
    self.suggestionIndex = nil

    for i = 1, SUGGEST_ROWS do
        local row = self.suggest.rows[i]
        local s = list[i]
        if s then
            row.suggestion = s
            row.index = i
            local r, g, b, hint
            if s.kind == "item" then
                r, g, b = ItemColor(s.item)
                hint = string.format("%d vendor%s", s.count, s.count == 1 and "" or "s")
                row.label:SetText(ColorText(r, g, b, s.text))
            elseif s.kind == "vendor" then
                r, g, b = VF:PinColor(s.vendor)
                hint = VF:ZoneName(s.area)
                row.label:SetText(s.text)
                row.label:SetTextColor(0.95, 0.93, 0.86)
            else
                r, g, b = 1, 0.84, 0.32
                hint = string.format("%d vendors", s.count)
                row.label:SetText(s.text)
                row.label:SetTextColor(1, 0.84, 0.38)
            end
            row.swatch:SetVertexColor(r, g, b, 1)
            row.swatch:Show()
            row.hint:SetText(hint)
            row.sel:Hide()
            row:Show()
        else
            row.suggestion = nil
            row:Hide()
        end
    end

    if #list > 0 then
        self.suggest:SetHeight(#list * SUGGEST_ROW_HEIGHT + 8)
        self.suggest:Show()
    else
        self:HideSuggestions()
    end
end

function UI:ApplySuggestion(s)
    if not s then return end
    self.searchDirty = nil
    self.suggestDirty = nil
    self.suppressText = true
    if s.kind == "service" then
        self.searchItem = nil
        self.searchBox:SetText("")
        self.suppressText = false
        self:UpdateSearchPlaceholder()
        self:SetFilter(s.key)
    else
        -- Picking a concrete item/vendor should not be hidden by a stale
        -- service filter (e.g. "Weapons" selected while searching ammo).
        if self.db then self.db.filter = "all" end
        if self.filterDropdown then
            UIDropDownMenu_SetText(self.filterDropdown, VF.CATEGORY_LABEL.all)
        end
        self.searchItem = (s.kind == "item") and s.item or nil
        self.searchBox:SetText(s.text)
        self.suppressText = false
        self:UpdateSearchPlaceholder()
        self:RefreshList()
    end
    self:HideSuggestions()
    self.searchBox:ClearFocus()
end

function UI:SetFilter(key)
    if not VF.CATEGORY_LABEL[key] then key = "all" end
    self.db.filter = key
    UIDropDownMenu_SetText(self.filterDropdown, VF.CATEGORY_LABEL[key])
    self:RefreshList()
    if VF.Map and VF.Map.canvas then VF.Map:BuildPins() end
end

------------------------------------------------------------------------------
-- Zone handling
------------------------------------------------------------------------------
function UI:ApplyZone(area, skipMap)
    self.zone = area
    local name = VF:ZoneName(area)
    if self.mapTitle then
        self.mapTitle:SetText(name)
        local count = VF:ZoneVendorCount(area)
        self.mapSub:SetText(string.format("%d vendor%s", count, count == 1 and "" or "s"))
    end
    if self.zoneButton then
        self.zoneButton:SetText("Zone: " .. name)
    end
    if not skipMap then
        VF.Map:SetZone(area)
    end
    self:RefreshList()
    self:RefreshDetail()
end

function UI:OnFollowZone(area)
    if self.db and self.db.follow then
        self:ApplyZone(area)
    elseif self.mapTitle then
        self:RefreshMapPlayer()
    end
end

function UI:OnViewZoneChanged(area)
    self:ApplyZone(area)
end

function UI:CycleZone(direction)
    if not self.zone then return end
    local list = VF.zoneList
    local index = 1
    for i = 1, #list do
        if list[i] == self.zone then index = i break end
    end
    index = index + (direction or 1)
    if index < 1 then index = #list end
    if index > #list then index = 1 end
    VF:SetViewZone(list[index])
end

------------------------------------------------------------------------------
-- List
------------------------------------------------------------------------------
function UI:RefreshList()
    if not self.scroll then return end

    local zone = self.zone or VF:GetViewZone()
    self.zone = zone
    local query = self:GetSearchText()
    local results, capped = VF:BuildResults(query, self:GetFilterKey(), self:GetFactionOnly(), zone,
        self.searchItem)
    self.results = results
    self.query = query

    if query == "" then
        self.listHeader:SetText("Vendors in " .. VF:ZoneName(zone))
        self.listCount:SetText(tostring(#results))
    else
        self.listHeader:SetText("Search results")
        self.listCount:SetText(tostring(#results) .. (capped and "+" or ""))
    end

    -- Reset row offset before and after update.  FauxScrollFrame keeps this
    -- state internally; a stale offset from a previous longer list leaves the
    -- new rows rendered above the visible window (blank list).
    ResetFauxScroll(self.scroll)
    FauxScrollFrame_Update(self.scroll, #results, VISIBLE_ROWS, ROW_HEIGHT)
    local offset = SafeScrollOffset(self.scroll, #results, VISIBLE_ROWS, ROW_HEIGHT)
    if offset ~= 0 and (self.scroll.offset or 0) ~= offset then
        ResetFauxScroll(self.scroll)
        FauxScrollFrame_Update(self.scroll, #results, VISIBLE_ROWS, ROW_HEIGHT)
    end
    self:UpdateRows()
    -- Last-resort guard: if we have results but rendered nothing, force row 0.
    if #results > 0 and not (self.rows[1] and self.rows[1].result) then
        ResetFauxScroll(self.scroll)
        FauxScrollFrame_Update(self.scroll, #results, VISIBLE_ROWS, ROW_HEIGHT)
        self:UpdateRows()
    end
    if VF.Map and VF.Map.canvas then VF.Map:BuildPins() end
end

function UI:UpdateRows()
    local results = self.results or {}
    FauxScrollFrame_Update(self.scroll, #results, VISIBLE_ROWS, ROW_HEIGHT)
    local offset = SafeScrollOffset(self.scroll, #results, VISIBLE_ROWS, ROW_HEIGHT)
    if self.emptyText then
        if #results == 0 then self.emptyText:Show() else self.emptyText:Hide() end
    end

    for i = 1, VISIBLE_ROWS do
        local row = self.rows[i]
        local result = results[offset + i]
        if result then
            local vendor = result.vendor
            row.rowIndex = offset + i
            row.result = result
            local red, green, blue = VF:PinColor(vendor)
            row.accent:SetVertexColor(red, green, blue, 0.95)

            local name = vendor.name
            if vendor.faction == "A" then
                name = name .. "  |cff3366ff[A]|r"
            elseif vendor.faction == "H" then
                name = name .. "  |cffff3333[H]|r"
            end
            row.name:SetText(name)

            local area = result.vendorArea or vendor.homeArea
            if result.itemMatch then
                local item = VF_ITEMS[result.itemMatch]
                local itemName = item and item[1] or ("item " .. result.itemMatch)
                local r, g, b = ItemColor(result.itemMatch)
                row.sub:SetText(VF:ZoneName(area) .. "  ·  " .. ColorText(r, g, b, itemName))
            else
                row.sub:SetText(VF:ZoneName(area) .. "  ·  " .. VF:RoleText(vendor))
            end

            local dist = result.distance
            if not dist and VF.player and VF.player.area == area then
                local x, y = VF:NearestSpawn(vendor, area)
                if x then dist = VF:DeltasTo(area, x, y) end
            end
            row.distance:SetText(dist and DistanceText(dist) or "")

            local tracked = VF:GetTrackedVendor()
            if tracked == vendor or (self.selectedVendor == vendor) then
                row.selected:Show()
            else
                row.selected:Hide()
            end
            row:Show()
        else
            row.result = nil
            row:Hide()
        end
    end
end

function UI:RowOnClick(row)
    local result = row.result
    if not result then return end
    local now = GetTime()
    if row.lastClick and now - row.lastClick < 0.4 then
        row.lastClick = nil
        VF:Track(result.vendor.id, result.vendorArea)
        self:SelectVendor(result.vendor, result.vendorArea, result.itemMatch)
        return
    end
    row.lastClick = now
    self:SelectVendor(result.vendor, result.vendorArea, result.itemMatch)
end

function UI:RowOnEnter(row)
    local result = row.result
    if not result then return end
    local vendor = result.vendor
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(vendor.name, 1, 0.82, 0)
    local role = VF:RoleText(vendor)
    if role ~= "" then GameTooltip:AddLine(role, 0.8, 0.8, 0.85) end
    local area = result.vendorArea or vendor.homeArea
    local x, y = VF:NearestSpawn(vendor, area)
    if x then
        GameTooltip:AddLine(string.format("%s  %.1f, %.1f", VF:ZoneName(area), x * 100, y * 100),
            0.65, 0.82, 1)
    else
        GameTooltip:AddLine(VF:ZoneName(area), 0.65, 0.82, 1)
    end
    local services = VF:ServiceList(vendor)
    if #services > 0 then
        GameTooltip:AddLine(table.concat(services, ", "), 0.7, 0.85, 0.7)
    end
    if #vendor.stock > 0 then
        GameTooltip:AddLine(#vendor.stock .. " item(s) sold", 0.6, 0.9, 0.6)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click to select  ·  Double-click to track", 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

------------------------------------------------------------------------------
-- Selection and tracking
------------------------------------------------------------------------------
function UI:SelectVendor(vendor, area, itemMatch)
    if not vendor then return end
    self.selectedVendor = vendor
    self.selectedArea = area or vendor.homeArea
    self.selectedItem = itemMatch
    if self.selectedArea and self.selectedArea ~= self.zone then
        VF:SetViewZone(self.selectedArea)
    else
        self:RefreshDetail()
        self:UpdateRows()
    end
    self:RefreshDetail()
    self:UpdateRows()
end

function UI:TrackSelected()
    local vendor = self.selectedVendor
    if not vendor then
        vendor = VF:GetTrackedVendor()
    end
    if not vendor then return end
    if VF:GetTrackedVendor() == vendor then
        VF:Untrack()
    else
        VF:Track(vendor.id, self.selectedArea)
    end
    self:RefreshDetail()
    self:UpdateRows()
end

function UI:SetSelectedWaypoint()
    local vendor = self.selectedVendor
    if not vendor then return end
    local area = self.selectedArea or vendor.homeArea
    local x, y = VF:NearestSpawn(vendor, area)
    if not x then
        VF:Print("No spawn point known for " .. vendor.name .. ".")
        return
    end
    if VF:SetTomTomWaypoint(area, x, y, vendor.name) then
        VF:Print("Waypoint set for " .. vendor.name .. " in " .. VF:ZoneName(area) .. ".")
    else
        VF:Print("TomTom is not available (or this map has no world coordinates).")
    end
end

function UI:OnVendorTracked(vendor, area)
    self.selectedVendor = vendor
    self.selectedArea = area or vendor.homeArea
    self:RefreshDetail()
    self:UpdateRows()
    if VF.Map and VF.Map.canvas then
        VF.Map:BuildPins()
        VF.Map:UpdatePlayer()
    end
end

function UI:RefreshTrackState()
    self:RefreshDetail()
    self:UpdateRows()
    if VF.Map and VF.Map.canvas then
        VF.Map:BuildPins()
        VF.Map:UpdatePlayer()
    end
    self:UpdateArrow()
end

------------------------------------------------------------------------------
-- Detail panel
------------------------------------------------------------------------------
function UI:RefreshDetail()
    if not self.detailName then return end
    local vendor = self.selectedVendor
    if not vendor then vendor = VF:GetTrackedVendor() end

    if not vendor then
        self.detailName:SetText("Select a vendor")
        self.detailRole:SetText("Click a pin or a list entry to see details.")
        self.detailFaction:SetText("")
        self.detailZone:SetText("")
        self.detailDistance:SetText("")
        self.detailServices:SetText("")
        self.detailItems:SetText("")
        self.trackButton:Hide()
        self.clearButton:Hide()
        self.waypointButton:Hide()
        return
    end

    self.trackButton:Show()
    self.waypointButton:Show()

    local area = self.selectedArea or vendor.homeArea
    local x, y = VF:NearestSpawn(vendor, area)

    self.detailName:SetText(vendor.name)
    self.detailRole:SetText(VF:RoleText(vendor))

    local factionText = ""
    if vendor.faction == "A" then
        factionText = "|cff5599ffAlliance|r"
    elseif vendor.faction == "H" then
        factionText = "|cffff5555Horde|r"
    elseif vendor.faction == "AH" then
        factionText = "|cffe0d080Alliance & Horde|r"
    end
    self.detailFaction:SetText(factionText)

    if x then
        self.detailZone:SetText(string.format("%s    %.1f, %.1f",
            VF:ZoneName(area), x * 100, y * 100))
        local distance = VF:DeltasTo(area, x, y)
        self.detailDistance:SetText(distance and DistanceText(distance) or "")
    else
        self.detailZone:SetText(VF:ZoneName(area))
        self.detailDistance:SetText("")
    end

    local services = VF:ServiceList(vendor)
    self.detailServices:SetText(table.concat(services, "  ·  "))

    local parts = {}
    local limit = 5
    local stock = vendor.stock
    if self.selectedItem then
        local info = VF_ITEMS[self.selectedItem]
        if info then
            local r, g, b = ItemColor(self.selectedItem)
            parts[#parts + 1] = ColorText(r, g, b, info[1])
        end
    end
    for i = 1, #stock do
        local item = stock[i]
        if item ~= self.selectedItem then
            local info = VF_ITEMS[item]
            if info then
                local r, g, b = ItemColor(item)
                parts[#parts + 1] = ColorText(r, g, b, info[1])
                if #parts >= limit then break end
            end
        end
    end
    local more = #stock - #parts
    if #parts == 0 then
        self.detailItems:SetText("|cff808080No goods sold.|r")
    else
        local text = table.concat(parts, "|cff606060, |r")
        if more > 0 then
            text = text .. string.format(" |cff808080(+%d more)|r", more)
        end
        self.detailItems:SetText("Sells: " .. text)
    end

    local tracked = VF:GetTrackedVendor()
    if tracked == vendor then
        self.trackButton:SetText("Untrack")
        self.clearButton:Show()
    else
        self.trackButton:SetText("Track")
        self.clearButton:Hide()
    end

    if TomTom and TomTom.AddZWaypoint then
        self.waypointButton:SetText("Waypoint")
        self.waypointButton:Enable()
    else
        self.waypointButton:SetText("No TomTom")
        self.waypointButton:Disable()
    end
end

------------------------------------------------------------------------------
-- Map display
------------------------------------------------------------------------------
function UI:RefreshMapPlayer()
    if VF.Map and VF.Map.canvas then
        VF.Map:UpdatePlayer()
    end
    if self.mapSub and self.zone then
        local count = VF:ZoneVendorCount(self.zone)
        self.mapSub:SetText(string.format("%d vendor%s", count, count == 1 and "" or "s"))
    end
end

function UI:OnMapHover(x, y)
    if not self.coordText then return end
    if x and y then
        self.coordText:SetText(string.format("%.1f,  %.1f", x * 100, y * 100))
    else
        local player = VF.player
        if player and player.area == self.zone and player.mapX and player.mapX > 0 then
            self.coordText:SetText(string.format("You: %.1f,  %.1f", player.mapX * 100, player.mapY * 100))
        else
            self.coordText:SetText("")
        end
    end
end

function UI:OnPinHover(vendor)
    self.hoverVendor = vendor
    if not vendor then
        self:UpdateStatus()
        return
    end
    local services = VF:ServiceList(vendor)
    self:UpdateStatus(vendor.name .. "  ·  " .. table.concat(services, ", "))
end

------------------------------------------------------------------------------
-- Per-frame update
------------------------------------------------------------------------------
function UI:OnUpdate()
    if not self.main or not self.main:IsShown() then return end

    if self.searchDirty then
        local now = GetTime()
        if now - self.searchDirty > 0.28 then
            self.searchDirty = nil
            self:RefreshList()
        end
    end

    if self.suggestDirty then
        local now = GetTime()
        if now - self.suggestDirty > 0.12 then
            self.suggestDirty = nil
            self:UpdateSuggestions()
        end
    end

    if self.suggestHideAt then
        local now = GetTime()
        if now >= self.suggestHideAt then
            self.suggestHideAt = nil
            if not (MouseIsOver and self.suggest and MouseIsOver(self.suggest)) then
                self:HideSuggestions()
            end
        end
    end

    local oldArea = VF.player and VF.player.area
    VF:UpdatePlayer()
    local newArea = VF.player and VF.player.area

    if newArea ~= oldArea then
        if newArea and self.db.follow then
            self:ApplyZone(newArea)
        else
            self:RefreshMapPlayer()
            self:RefreshDetail()
            self:UpdateRows()
        end
    else
        self:RefreshMapPlayer()
        self:RefreshDetail()
    end

    if not self.hoverVendor then
        self:UpdateStatus()
    end
end

function UI:OnShow()
    VF:UpdatePlayer(true)

    local area = VF:GetViewZone()
    if self.db.follow and VF.player and VF.player.area then
        area = VF.player.area
    end
    if not area then area = self.zone end
    if not area then area = VF.zoneList[1] end

    self.factionCheck:SetChecked(self:GetFactionOnly())
    self.followCheck:SetChecked(self.db.follow and true or false)
    UIDropDownMenu_SetText(self.filterDropdown, VF.CATEGORY_LABEL[self:GetFilterKey()])
    self:UpdateSearchPlaceholder()

    self.selectedVendor = VF:GetTrackedVendor()
    self.selectedArea = VF.trackedArea
    self.selectedItem = nil

    self:ApplyZone(area)
    self:UpdateArrow()
end

------------------------------------------------------------------------------
-- Tracking HUD arrow
------------------------------------------------------------------------------
function UI:CreateArrow()
    if self.arrow then return self.arrow end

    local frame = CreateFrame("Frame", "VendorFinderArrow", UIParent)
    frame:SetSize(140, 120)
    frame:SetFrameStrata("MEDIUM")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint(1)
        VendorFinder.db.arrowPoint = { point, relPoint, x, y }
    end)
    frame:Hide()

    local disc = frame:CreateTexture(nil, "BACKGROUND")
    disc:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    disc:SetSize(88, 88)
    disc:SetPoint("CENTER", frame, "CENTER", 0, 0)
    disc:SetVertexColor(0.05, 0.06, 0.1, 0.85)

    local ring = frame:CreateTexture(nil, "BORDER")
    ring:SetTexture(PIN_TEXTURE)
    ring:SetSize(96, 96)
    ring:SetPoint("CENTER", disc, "CENTER")
    ring:SetVertexColor(0.8, 0.68, 0.35, 0.55)

    local arrow = frame:CreateTexture(nil, "ARTWORK")
    arrow:SetTexture("Interface\\Minimap\\MinimapArrow")
    arrow:SetSize(58, 58)
    arrow:SetPoint("CENTER", disc, "CENTER")
    arrow:SetVertexColor(1, 0.86, 0.35)
    frame.arrow = arrow

    local name = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    name:SetPoint("TOP", frame, "TOP", 0, 0)
    name:SetWidth(138)
    name:SetTextColor(1, 0.86, 0.4)
    name:SetJustifyH("CENTER")
    frame.name = name

    local distance = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    distance:SetPoint("BOTTOM", frame, "BOTTOM", 0, 0)
    distance:SetWidth(138)
    distance:SetTextColor(0.75, 0.9, 0.75)
    distance:SetJustifyH("CENTER")
    frame.distance = distance

    local hint = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("BOTTOM", distance, "TOP", 0, 1)
    hint:SetText("Right-click to stop")
    frame.hint = hint

    frame:SetScript("OnMouseUp", function(self, button)
        if button == "RightButton" then
            VF:Untrack()
            UI:RefreshTrackState()
        else
            UI:Show()
        end
    end)
    frame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("VendorFinder tracking", 1, 0.82, 0)
        GameTooltip:AddLine("Left-click: open the vendor map", 0.8, 0.8, 0.8)
        GameTooltip:AddLine("Right-click: stop tracking", 0.8, 0.8, 0.8)
        GameTooltip:AddLine("Drag to move", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local elapsed = 0
    frame:SetScript("OnUpdate", function(_, delta)
        elapsed = elapsed + delta
        if elapsed < 0.1 then return end
        elapsed = 0
        -- Keep the arrow live while the main window is closed.
        VF:UpdatePlayer()
        UI:UpdateArrow()
    end)

    local point = VendorFinder.db.arrowPoint
    if point then
        frame:ClearAllPoints()
        frame:SetPoint(point[1], UIParent, point[2] or point[1], point[3] or 0, point[4] or 0)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", -220, -140)
    end

    self.arrow = frame
    return frame
end

function UI:UpdateArrow()
    local vendor = VF:GetTrackedVendor()
    local frame = self.arrow
    if not vendor or (self.db and self.db.showArrow == false) then
        if frame then frame:Hide() end
        return
    end
    if not frame then
        frame = self:CreateArrow()
    end

    local area, x, y = VF:TrackedPoint()
    if not area or not x then
        frame:Hide()
        return
    end

    frame.name:SetText(vendor.name)

    local rotation, distance = VF:BearingTo(area, x, y)
    local playerArea = VF.player and VF.player.area
    frame.hint:SetText((playerArea and playerArea ~= area)
        and ("Go to " .. VF:ZoneName(area)) or "Right-click to stop")
    if rotation then
        local facing = (VF.player and VF.player.facing) or 0
        frame.arrow:SetRotation(rotation - facing)
        if distance then
            if distance < 12 then
                frame.distance:SetText("Arrived")
            else
                frame.distance:SetText(DistanceText(distance))
            end
        else
            frame.distance:SetText("")
        end
    else
        frame.arrow:SetRotation(0)
        frame.distance:SetText("Other continent — follow TomTom")
    end

    frame:Show()
end

------------------------------------------------------------------------------
-- Zone picker
------------------------------------------------------------------------------
function UI:BuildZonePicker()
    if self.zonePicker then return self.zonePicker end

    local picker = CreateFrame("Frame", "VendorFinderZonePicker", UIParent)
    picker:SetSize(310, 452)
    picker:SetFrameStrata("FULLSCREEN_DIALOG")
    picker:SetToplevel(true)
    picker:SetClampedToScreen(true)
    picker:EnableMouse(true)
    picker:SetBackdrop({
        bgFile = TOOLTIP_BG,
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 16, edgeSize = 28,
        insets = { left = 10, right = 10, top = 10, bottom = 10 },
    })
    picker:SetBackdropColor(0.03, 0.03, 0.05, 0.97)
    picker:SetBackdropBorderColor(0.8, 0.68, 0.35, 1)
    picker:Hide()

    local title = CreateLabel(picker, "GameFontNormal", "Choose a zone")
    title:SetPoint("TOPLEFT", picker, "TOPLEFT", 16, -12)
    title:SetTextColor(1, 0.85, 0.4)

    local close = CreateFrame("Button", nil, picker, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", picker, "TOPRIGHT", -4, -4)
    close:SetScript("OnClick", function() picker:Hide() end)

    local search = CreateFrame("EditBox", "VendorFinderZoneSearch", picker, "InputBoxTemplate")
    search:SetSize(268, 26)
    search:SetPoint("TOPLEFT", picker, "TOPLEFT", 18, -34)
    search:SetAutoFocus(false)
    search:SetTextInsets(8, 8, 0, 0)
    search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    search:SetScript("OnTextChanged", function()
        UI:RefreshZonePicker()
    end)
    picker.search = search

    local scroll = CreateFrame("ScrollFrame", "VendorFinderZoneScroll", picker, "FauxScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", picker, "TOPLEFT", 14, -68)
    scroll:SetPoint("BOTTOMRIGHT", picker, "BOTTOMRIGHT", -32, 40)
    scroll:SetScript("OnVerticalScroll", function(self, offset)
        FauxScrollFrame_OnVerticalScroll(self, offset, ZONE_ROW_HEIGHT, function()
            UI:UpdateZoneRows()
        end)
    end)
    picker.scroll = scroll

    picker.rows = {}
    for i = 1, ZONE_VISIBLE_ROWS do
        local row = CreateFrame("Button", nil, scroll)
        row:SetHeight(ZONE_ROW_HEIGHT)
        row:SetPoint("TOPLEFT", scroll, "TOPLEFT", 0, -(i - 1) * ZONE_ROW_HEIGHT)
        row:SetPoint("RIGHT", scroll, "RIGHT", -20, 0)

        local highlight = row:CreateTexture(nil, "HIGHLIGHT")
        highlight:SetAllPoints(row)
        highlight:SetTexture(WHITE)
        highlight:SetVertexColor(0.9, 0.8, 0.5, 0.14)

        local name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        name:SetPoint("LEFT", row, "LEFT", 4, 0)
        name:SetWidth(190)
        name:SetJustifyH("LEFT")
        row.name = name

        local count = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        count:SetPoint("RIGHT", row, "RIGHT", -6, 0)
        count:SetJustifyH("RIGHT")
        row.count = count

        row:SetScript("OnClick", function(self)
            if self.area then
                VF:SetViewZone(self.area)
                picker:Hide()
            end
        end)
        picker.rows[i] = row
    end

    local hint = CreateLabel(picker, "GameFontDisableSmall",
        "Filter zones by name  ·  Esc closes")
    hint:SetPoint("BOTTOMLEFT", picker, "BOTTOMLEFT", 18, 14)

    self.zonePicker = picker
    return picker
end

function UI:ToggleZonePicker()
    local picker = self:BuildZonePicker()
    if picker:IsShown() then
        picker:Hide()
        return
    end
    picker:ClearAllPoints()
    if self.zoneButton then
        picker:SetPoint("BOTTOMLEFT", self.zoneButton, "TOPLEFT", 0, 6)
    else
        picker:SetPoint("CENTER", UIParent, "CENTER")
    end
    picker.search:SetText("")
    self.zoneEntries = nil
    self:RefreshZonePicker()
    picker:Show()
    picker.search:SetFocus()
end

function UI:BuildZoneEntries()
    local entries = {}
    local filter = self.zonePicker and self.zonePicker.search:GetText() or ""
    filter = string.lower(filter)
    for i = 1, #VF.zoneList do
        local area = VF.zoneList[i]
        local zone = VF.zones[area]
        local count = VF:ZoneVendorCount(area)
        local name = zone.name
        if filter == "" or string.find(string.lower(name), filter, 1, true) then
            entries[#entries + 1] = { area = area, name = name, count = count }
        end
    end
    -- The picker is a lookup list, so sort it by name rather than following
    -- the continent order used elsewhere in the addon.
    table.sort(entries, function(a, b)
        local an, bn = string.lower(a.name), string.lower(b.name)
        if an ~= bn then return an < bn end
        return a.name < b.name
    end)
    self.zoneEntries = entries
    return entries
end

function UI:RefreshZonePicker()
    if not self.zonePicker then return end
    local entries = self:BuildZoneEntries()
    FauxScrollFrame_Update(self.zonePicker.scroll, #entries, ZONE_VISIBLE_ROWS, ZONE_ROW_HEIGHT)
    ResetFauxScroll(self.zonePicker.scroll)
    FauxScrollFrame_Update(self.zonePicker.scroll, #entries, ZONE_VISIBLE_ROWS, ZONE_ROW_HEIGHT)
    self:UpdateZoneRows()
end

function UI:UpdateZoneRows()
    local picker = self.zonePicker
    if not picker then return end
    local entries = self.zoneEntries or {}
    FauxScrollFrame_Update(picker.scroll, #entries, ZONE_VISIBLE_ROWS, ZONE_ROW_HEIGHT)
    local offset = SafeScrollOffset(picker.scroll, #entries, ZONE_VISIBLE_ROWS, ZONE_ROW_HEIGHT)

    for i = 1, ZONE_VISIBLE_ROWS do
        local row = picker.rows[i]
        local entry = entries[offset + i]
        if entry then
            row.area = entry.area
            row.name:SetText(entry.name)
            if entry.area == self.zone then
                row.name:SetTextColor(1, 0.85, 0.4)
            else
                row.name:SetTextColor(0.85, 0.85, 0.8)
            end
            row.count:SetText(entry.count > 0 and tostring(entry.count) or "|cff6060600|r")
            row:Show()
        else
            row.area = nil
            row:Hide()
        end
    end
end

------------------------------------------------------------------------------
-- Visibility and slash commands
------------------------------------------------------------------------------
function UI:Toggle()
    self:Create()
    if self.main:IsShown() then
        self.main:Hide()
    else
        self.main:Show()
    end
end

function UI:Show()
    self:Create()
    self.main:Show()
end

function UI:SetSearch(text)
    self:Create()
    self.main:Show()
    self.searchBox:SetText(text or "")
    self.searchBox:SetFocus()
    self:UpdateSearchPlaceholder()
    self:RefreshList()
    self:UpdateSuggestions()
end

VF.ToggleMainFrame = function()
    UI:Toggle()
end

VF.OnViewZoneChanged = function(area)
    if UI.main then UI:OnViewZoneChanged(area) end
end

VF.OnTrackChanged = function()
    if UI.main then UI:RefreshTrackState() end
end

VF.OnFollowZone = function(area)
    if UI.main and UI.main:IsShown() then UI:OnFollowZone(area) end
end

VF.OnPlayerMoved = function()
    if UI.main and UI.main:IsShown() then
        UI:RefreshMapPlayer()
        UI:RefreshDetail()
    end
end

------------------------------------------------------------------------------
-- Slash commands
------------------------------------------------------------------------------
local function PrintHelp()
    VF:Print("Commands:")
    VF:Print("  /vf - open or close the window")
    VF:Print("  /vf find <text> - search vendors and sold items")
    VF:Print("  /vf track <name> - track the first vendor with that name")
    VF:Print("  /vf follow - toggle following your current zone")
    VF:Print("  /vf arrow - toggle the tracking arrow")
    VF:Print("  /vf minimap - toggle the minimap button")
    VF:Print("  /vf reset - reset the window position")
end

SLASH_VENDORFINDER1 = "/vf"
SLASH_VENDORFINDER2 = "/vendorfinder"
SlashCmdList["VENDORFINDER"] = function(message)
    local command, rest = string.match(message or "", "^%s*(%S*)%s*(.-)%s*$")
    command = string.lower(command or "")
    rest = rest or ""

    UI:Create()
    local db = UI.db

    if command == "" then
        UI:Toggle()
    elseif command == "find" or command == "search" then
        UI:SetSearch(rest)
    elseif command == "track" then
        if rest == "" then
            VF:Print("Usage: /vf track <vendor name>")
        else
            local needle = string.lower(rest)
            local found
            for i = 1, #VF.zoneList do
                local list = VF.byZone[VF.zoneList[i]]
                if list then
                    for j = 1, #list do
                        local vendor = list[j]
                        if string.find(vendor.lname, needle, 1, true) then
                            found = vendor
                            break
                        end
                    end
                end
                if found then break end
            end
            if found then
                VF:Track(found.id, found.homeArea)
                UI:SelectVendor(found, found.homeArea)
                UI:Show()
                VF:Print("Tracking " .. found.name .. ".")
            else
                VF:Print("No vendor matching '" .. rest .. "'.")
            end
        end
    elseif command == "follow" then
        db.follow = not db.follow
        if UI.followCheck then UI.followCheck:SetChecked(db.follow and true or false) end
        VF:Print("Follow player: " .. (db.follow and "on" or "off"))
        if db.follow and VF.player and VF.player.area then
            VF:SetViewZone(VF.player.area)
        end
    elseif command == "arrow" then
        db.showArrow = not (db.showArrow ~= false)
        UI:UpdateArrow()
        VF:Print("Tracking arrow: " .. ((db.showArrow ~= false) and "on" or "off"))
    elseif command == "minimap" then
        VF:SetMinimapButtonShown(VF.db.minimap.hide)
        VF:Print("Minimap button: " .. (VF.db.minimap.hide and "hidden" or "shown"))
    elseif command == "reset" then
        db.winPoint = nil
        UI.main:ClearAllPoints()
        UI.main:SetPoint("CENTER", UIParent, "CENTER", 0, 30)
        VF:Print("Window position reset.")
    else
        PrintHelp()
    end
end

-- The window is created lazily so loading a character in a hurry stays cheap.
