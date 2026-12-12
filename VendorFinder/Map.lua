--[[----------------------------------------------------------------------------
    VendorFinder - map canvas
    Atlas style world-map art with vendor pins, player marker, dotted trail
    and the tracked vendor highlight.  Rendering runs at 0.5x scale so the
    256x256 client tiles land on exact pixels and do not show seams.
    ----------------------------------------------------------------------------]]

local VF = _G.VendorFinder
local Map = {}
VF.Map = Map

local WHITE = "Interface\\Buttons\\WHITE8X8"
local PIN_TEXTURE = "Interface\\AddOns\\VendorFinder\\Media\\Pin"
local ARROW_TEXTURE = "Interface\\Minimap\\MinimapArrow"

Map.WIDTH = 501
Map.HEIGHT = 334
Map.TILE = 128
Map.MAX_PINS = 320

-- Supplied zone art: 1002x668 visible map area stored in the top-left of a
-- 1024x1024 BLP2 texture (DXT1 + mips).  See tools/build_maps.py.
Map.MAP_TEX_W = 1024
Map.MAP_TEX_H = 1024
Map.MAP_CONTENT_W = 1002
Map.MAP_CONTENT_H = 668

function Map:TilePath(folder, index)
    return "Interface\\WorldMap\\" .. folder .. "\\" .. folder .. index
end

function Map:ArtPath(base)
    return "Interface\\AddOns\\VendorFinder\\Maps\\" .. base
end

function Map:Create(parent)
    if self.canvas then return self.canvas end

    local canvas = CreateFrame("Frame", "VendorFinderMapCanvas", parent)
    canvas:SetSize(self.WIDTH, self.HEIGHT)
    canvas:EnableMouse(true)
    canvas:SetFrameLevel((parent:GetFrameLevel() or 1) + 2)
    self.canvas = canvas

    local background = canvas:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints(canvas)
    background:SetTexture(0, 0, 0, 1)
    self.background = background

    -- Supplied high-resolution zone art (one texture per zone).  The visible
    -- 1002x668 area sits in the top-left of a 1024x1024 texture, so crop to it
    -- and draw the result at exactly half scale (501x334).
    local custom = canvas:CreateTexture(nil, "BACKGROUND", nil, 0)
    custom:SetSize(self.WIDTH, self.HEIGHT)
    custom:SetPoint("TOPLEFT", canvas, "TOPLEFT", 0, 0)
    custom:SetTexCoord(0, self.MAP_CONTENT_W / self.MAP_TEX_W,
                       0, self.MAP_CONTENT_H / self.MAP_TEX_H)
    custom:Hide()
    self.custom = custom

    -- Fallback: 4 x 3 tiles of the client's own 256x256 world-map art, used
    -- for zones the supplied pack does not cover (Outland/Northrend/etc).
    self.tiles = {}
    for i = 1, 12 do
        local texture = canvas:CreateTexture(nil, "BACKGROUND", nil, 1)
        local column = (i - 1) % 4
        local row = math.floor((i - 1) / 4)
        texture:SetSize(self.TILE, self.TILE)
        texture:SetPoint("TOPLEFT", canvas, "TOPLEFT", column * self.TILE, -row * self.TILE)
        texture:SetTexture(self:TilePath("Durotar", i))
        texture:Hide()
        self.tiles[i] = texture
    end

    -- Dotted trail from the player to the tracked vendor.
    self.trail = {}
    for i = 1, 48 do
        local dot = canvas:CreateTexture(nil, "ARTWORK")
        dot:SetTexture(WHITE)
        dot:SetSize(3, 3)
        dot:SetVertexColor(1, 0.82, 0.25, 0.65)
        dot:Hide()
        self.trail[i] = dot
    end

    -- Tracked vendor ring (uses the pin art as a soft glow).
    local ring = canvas:CreateTexture(nil, "ARTWORK", nil, 2)
    ring:SetTexture(PIN_TEXTURE)
    ring:SetSize(46, 46)
    ring:SetVertexColor(1, 0.85, 0.3, 0.55)
    ring:Hide()
    self.ring = ring
    self.ringBaseSize = 46

    -- Player marker: glow plus a facing arrow.
    local player = CreateFrame("Frame", nil, canvas)
    player:SetSize(28, 28)
    player:SetFrameLevel((canvas:GetFrameLevel() or 1) + 8)
    local glow = player:CreateTexture(nil, "BACKGROUND")
    glow:SetTexture(PIN_TEXTURE)
    glow:SetSize(30, 30)
    glow:SetPoint("CENTER")
    glow:SetVertexColor(0.25, 1, 0.45, 0.45)
    local arrow = player:CreateTexture(nil, "OVERLAY")
    arrow:SetTexture(ARROW_TEXTURE)
    arrow:SetSize(20, 20)
    arrow:SetPoint("CENTER")
    arrow:SetVertexColor(0.4, 1, 0.55, 1)
    player.arrow = arrow
    player:Hide()
    self.player = player

    -- Pin pool.
    self.pins = {}

    -- 3.3.5 has no OnMouseMove script, so poll the cursor instead.  The
    -- throttle keeps this at ~20 Hz, and OnMouseMove only forwards changes.
    canvas:SetScript("OnUpdate", function(_, elapsed)
        self.hoverElapsed = (self.hoverElapsed or 0) + elapsed
        if self.hoverElapsed < 0.05 then return end
        self.hoverElapsed = 0
        self:OnMouseMove()
    end)
    canvas:SetScript("OnLeave", function()
        self.hoverX, self.hoverY = nil, nil
        if VF.UI and VF.UI.OnMapHover then VF.UI:OnMapHover() end
    end)

    return canvas
end

function Map:OnMouseMove()
    local canvas = self.canvas
    if not canvas or not canvas:IsShown() then return end
    local scale = canvas:GetEffectiveScale()
    if not scale or scale == 0 then return end
    local x, y = GetCursorPosition()
    local left, top = canvas:GetLeft(), canvas:GetTop()
    if not left or not top then return end
    x = (x / scale) - left
    y = top - (y / scale)
    local hx, hy
    if x < 0 or y < 0 or x > self.WIDTH or y > self.HEIGHT then
        hx, hy = nil, nil
    else
        hx = x / self.WIDTH
        hy = y / self.HEIGHT
    end
    if hx == self.hoverX and hy == self.hoverY then return end
    self.hoverX, self.hoverY = hx, hy
    if VF.UI and VF.UI.OnMapHover then
        VF.UI:OnMapHover(hx, hy)
    end
end

function Map:SetZone(area)
    self.area = area
    local zone = area and VF.zones and VF.zones[area]
    local base = zone and VF_MAPS and VF_MAPS[area]
    if not zone then
        self.custom:Hide()
        for i = 1, 12 do
            self.tiles[i]:Hide()
        end
        self:BuildPins()
        self:UpdatePlayer(true)
        return
    end

    if base then
        for i = 1, 12 do
            self.tiles[i]:Hide()
        end
        self.background:Hide()
        self.custom:SetTexture(self:ArtPath(base))
        self.custom:Show()
    else
        self.custom:Hide()
        self.background:Hide()
        for i = 1, 12 do
            local texture = self.tiles[i]
            texture:SetTexture(self:TilePath(zone.folder, i))
            texture:Show()
        end
    end
    self:BuildPins()
    self:UpdatePlayer(true)
end

function Map:GetPin(index)
    local pin = self.pins[index]
    if pin then return pin end

    pin = CreateFrame("Button", nil, self.canvas)
    pin:SetSize(20, 20)
    pin:SetFrameLevel((self.canvas:GetFrameLevel() or 1) + 5)
    pin:RegisterForClicks("LeftButtonUp")
    local texture = pin:CreateTexture(nil, "OVERLAY")
    texture:SetTexture(PIN_TEXTURE)
    texture:SetAllPoints(pin)
    texture:SetVertexColor(1, 0.8, 0.2, 1)
    pin.texture = texture

    -- Hover highlight.  A texture keeps the button's hit box fixed: scaling
    -- the button itself made OnEnter/OnLeave fire in a loop (flicker/bounce).
    local glow = pin:CreateTexture(nil, "BACKGROUND")
    glow:SetTexture(PIN_TEXTURE)
    glow:SetSize(36, 36)
    glow:SetPoint("CENTER")
    glow:SetVertexColor(1, 0.95, 0.6, 0.55)
    glow:Hide()
    pin.glow = glow

    pin:SetScript("OnEnter", function(self) Map:PinOnEnter(self) end)
    pin:SetScript("OnLeave", function(self) Map:PinOnLeave(self) end)
    pin:SetScript("OnClick", function(self) Map:PinOnClick(self) end)
    pin:Hide()

    self.pins[index] = pin
    return pin
end

function Map:BuildPins()
    local filterKey = VF.UI and VF.UI:GetFilterKey() or "all"
    local factionOnly = VF.UI and VF.UI:GetFactionOnly() or false
    local tracked = VF:GetTrackedVendor()
    local area = self.area
    local list = area and VF.byZone[area]
    local used = 0

    if list then
        for i = 1, #list do
            local vendor = list[i]
            local spawns = vendor.spawns[area]
            if spawns then
                local shown = VF:PassesFilters(vendor, filterKey, factionOnly)
                local red, green, blue = VF:PinColor(vendor)
                local isTracked = tracked == vendor
                local alpha = shown and 1 or 0.22
                for j = 1, #spawns - 1, 2 do
                    if used >= self.MAX_PINS then break end
                    used = used + 1
                    local pin = self:GetPin(used)
                    pin.vendor = vendor
                    pin.area = area
                    pin.mapX = spawns[j]
                    pin.mapY = spawns[j + 1]
                    pin.isTracked = isTracked
                    pin:ClearAllPoints()
                    pin:SetPoint("CENTER", self.canvas, "TOPLEFT",
                        pin.mapX * self.WIDTH, -pin.mapY * self.HEIGHT)
                    pin.texture:SetVertexColor(red, green, blue, alpha)
                    pin:SetScale(isTracked and 1.55 or 1)
                    pin:Show()
                end
            end
        end
    end

    for i = used + 1, #self.pins do
        self.pins[i]:Hide()
    end
end

function Map:PinOnEnter(pin)
    local vendor = pin.vendor
    if not vendor then return end
    pin.hovered = true
    if pin.glow then pin.glow:Show() end

    GameTooltip:SetOwner(pin, "ANCHOR_CURSOR")
    GameTooltip:AddLine(vendor.name, 1, 0.82, 0)
    local role = VF:RoleText(vendor)
    if role and role ~= "" then
        GameTooltip:AddLine(role, 0.75, 0.78, 0.85)
    end
    GameTooltip:AddLine(string.format("%s   %.1f, %.1f",
        VF:ZoneName(pin.area), pin.mapX * 100, pin.mapY * 100), 0.65, 0.82, 1)
    if vendor.faction == "A" then
        GameTooltip:AddLine("Alliance", 0.3, 0.55, 1)
    elseif vendor.faction == "H" then
        GameTooltip:AddLine("Horde", 1, 0.3, 0.3)
    elseif vendor.faction == "AH" then
        GameTooltip:AddLine("Alliance & Horde", 0.9, 0.9, 0.6)
    end
    if #vendor.stock > 0 then
        GameTooltip:AddLine(#vendor.stock .. " item(s) sold", 0.55, 0.9, 0.55)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click to select  ·  Double-click to track", 0.6, 0.6, 0.6)
    GameTooltip:Show()

    if VF.UI and VF.UI.OnPinHover then
        VF.UI:OnPinHover(vendor, pin.area)
    end
end

function Map:PinOnLeave(pin)
    pin.hovered = nil
    if pin.glow then pin.glow:Hide() end
    GameTooltip:Hide()
    if VF.UI and VF.UI.OnPinHover then
        VF.UI:OnPinHover(nil)
    end
end

function Map:PinOnClick(pin)
    local vendor = pin.vendor
    if not vendor then return end
    local now = GetTime()
    if pin.lastClick and now - pin.lastClick < 0.35 then
        pin.lastClick = nil
        VF:Track(vendor.id, pin.area)
        if VF.UI then VF.UI:OnVendorTracked(vendor, pin.area) end
        return
    end
    pin.lastClick = now
    if VF.UI then VF.UI:SelectVendor(vendor, pin.area) end
end

function Map:UpdatePlayer(force)
    local canvas = self.canvas
    if not canvas then return end
    local player = VF.player
    local area = self.area

    if player and area and player.area == area
        and player.mapX and player.mapX > 0 and player.mapY > 0 then
        self.player:ClearAllPoints()
        self.player:SetPoint("CENTER", canvas, "TOPLEFT",
            player.mapX * self.WIDTH, -player.mapY * self.HEIGHT)
        self.player.arrow:SetRotation(player.facing or 0)
        self.player:Show()
    else
        self.player:Hide()
    end

    self:UpdateTrail()
end

function Map:UpdateTrail()
    local canvas = self.canvas
    local area = self.area
    local player = VF.player
    local trackArea, trackX, trackY = VF:TrackedPoint()
    local ring = self.ring

    if not area or not trackArea or trackArea ~= area or not trackX then
        ring:Hide()
        for i = 1, #self.trail do self.trail[i]:Hide() end
        return
    end

    local targetX = trackX * self.WIDTH
    local targetY = trackY * self.HEIGHT

    -- Gentle pulse on the tracked marker.  Textures have no SetScale in 3.3.5,
    -- so animate the size instead of scaling.
    local pulse = 0.5 + 0.5 * math.sin(GetTime() * 3)
    local size = self.ringBaseSize * (0.9 + pulse * 0.2)
    ring:ClearAllPoints()
    ring:SetSize(size, size)
    ring:SetPoint("CENTER", canvas, "TOPLEFT", targetX, -targetY)
    ring:SetAlpha(0.35 + pulse * 0.35)
    ring:Show()

    if not player or player.area ~= area or not player.mapX or player.mapX <= 0 then
        for i = 1, #self.trail do self.trail[i]:Hide() end
        return
    end

    local fromX = player.mapX * self.WIDTH
    local fromY = player.mapY * self.HEIGHT
    local dx, dy = targetX - fromX, targetY - fromY
    local distance = math.sqrt(dx * dx + dy * dy)
    if distance < 8 then
        for i = 1, #self.trail do self.trail[i]:Hide() end
        return
    end

    local step = 14
    local count = math.floor((distance - 4) / step)
    for i = 1, #self.trail do
        local dot = self.trail[i]
        if i <= count then
            local t = i / (count + 1)
            dot:ClearAllPoints()
            dot:SetPoint("CENTER", canvas, "TOPLEFT", fromX + dx * t, -(fromY + dy * t))
            dot:Show()
        else
            dot:Hide()
        end
    end
end

function Map:OnMouseWheel()
    -- Reserved for future zoom support.
end
