--[[----------------------------------------------------------------------------
    VendorFinder - core
    Offline vendor database, search, player position, tracking and TomTom bridge.
    ----------------------------------------------------------------------------]]

local VF = {}
_G.VendorFinder = VF

VF.VERSION = "1.0.0"

local band   = bit.band
local strfind = string.find
local strlower = string.lower
local strsub  = string.sub
local sqrt, atan2 = math.sqrt, math.atan2

-- Unit NPC flags (3.3.5a build 12340) --------------------------------------
VF.FLAG = {
    VENDOR        = 0x00000080,
    AMMO          = 0x00000100,
    FOOD          = 0x00000200,
    POISON        = 0x00000400,
    REAGENT       = 0x00000800,
    REPAIR        = 0x00001000,
    FLIGHT        = 0x00002000,
    SPIRIT_HEALER = 0x00004000,
    INN           = 0x00010000,
    BANK          = 0x00020000,
    BATTLEMASTER  = 0x00100000,
    AUCTION       = 0x00200000,
    STABLE        = 0x00400000,
    TRAINER       = 0x00000010,
    CLASS_TRAINER = 0x00000020,
    PROF_TRAINER  = 0x00000040,
}

local TRAINER_FLAGS = VF.FLAG.TRAINER + VF.FLAG.CLASS_TRAINER + VF.FLAG.PROF_TRAINER

-- Filter menu --------------------------------------------------------------
VF.CATEGORY_MENU = {
    { "all",     "All services" },
    { "goods",   "Goods & vendors" },
    { "weapon",  "Weapons" },
    { "armor",   "Armor & cloth" },
    { "food",    "Food & drink" },
    { "trade",   "Trade goods" },
    { "reagent", "Reagents & poisons" },
    { "prof",    "Profession supplies" },
    { "repair",  "Repair" },
    { "inn",     "Innkeeper" },
    { "bank",    "Banker" },
    { "auction", "Auctioneer" },
    { "stable",  "Stable master" },
    { "flight",  "Flight master" },
    { "trainer", "Trainer" },
}

VF.CATEGORY_LABEL = {}
for i = 1, #VF.CATEGORY_MENU do
    VF.CATEGORY_LABEL[VF.CATEGORY_MENU[i][1]] = VF.CATEGORY_MENU[i][2]
end

-- Searchable category text for items.  Item names alone are too narrow: an
-- "ammo" search should find arrows and bullets too, and "sword" should find
-- swords whose names do not contain the word.  Class/subclass numbers come
-- from the 3.3.5 item DBC (stored in VF_ITEMS as {name, quality, class,
-- subclass, itemLevel, requiredLevel}).
local ITEM_CLASS_CONTEXT = {
    [0]  = "consumable",
    [1]  = "container bag",
    [2]  = "weapon",
    [3]  = "gem",
    [4]  = "armor",
    [5]  = "reagent",
    [6]  = "projectile ammo ammunition",
    [7]  = "trade goods",
    [9]  = "recipe",
    [10] = "money",
    [11] = "quiver ammo pouch ammunition",
    [12] = "quest",
    [13] = "key",
    [15] = "miscellaneous",
    [16] = "glyph",
}

local ITEM_SUBCLASS_CONTEXT = {
    [0] = {
        [1] = "potion", [2] = "elixir", [3] = "flask", [4] = "scroll",
        [5] = "food drink", [6] = "item enhancement", [7] = "bandage",
    },
    [1] = {
        [0] = "bag", [1] = "soul bag", [2] = "herb bag",
        [3] = "enchanting bag", [4] = "engineering bag", [5] = "gem bag",
        [6] = "mining bag", [7] = "leatherworking bag", [8] = "inscription bag",
    },
    [2] = {
        [0] = "axe one-handed", [1] = "axe two-handed", [2] = "bow",
        [3] = "gun", [4] = "mace one-handed", [5] = "mace two-handed",
        [6] = "polearm", [7] = "sword one-handed", [8] = "sword two-handed",
        [10] = "staff", [13] = "fist weapon", [14] = "misc weapon",
        [15] = "dagger", [16] = "thrown", [17] = "spear", [18] = "crossbow",
        [19] = "wand", [20] = "fishing pole",
    },
    [3] = {
        [0] = "intellect", [1] = "agility", [2] = "strength", [3] = "stamina",
        [4] = "spirit", [5] = "critical strike", [7] = "haste", [8] = "hit",
        [9] = "defense", [10] = "dodge", [11] = "parry", [12] = "block",
    },
    [4] = {
        [0] = "misc armor", [1] = "cloth", [2] = "leather", [3] = "mail",
        [4] = "plate", [5] = "buckler", [6] = "shield", [7] = "libram",
        [8] = "idol", [9] = "totem", [10] = "sigil",
    },
    [6] = {
        [0] = "projectile ammo", [1] = "projectile ammo",
        [2] = "arrow arrows projectile ammo ammunition",
        [3] = "bullet bullets shot shell projectile ammo ammunition",
        [4] = "thrown projectile ammo",
    },
    [7] = {
        [0] = "trade goods", [1] = "parts", [2] = "explosives",
        [3] = "device", [4] = "jewelcrafting", [5] = "cloth",
        [6] = "leather", [7] = "metal stone ore", [8] = "meat",
        [9] = "herb", [10] = "elemental", [12] = "enchanting",
    },
    [9] = {
        [0] = "recipe book", [1] = "leatherworking recipe",
        [2] = "tailoring pattern", [3] = "engineering schematic",
        [4] = "blacksmithing plans", [5] = "cooking recipe",
        [6] = "alchemy recipe", [7] = "first aid", [8] = "enchanting formula",
        [9] = "fishing", [10] = "jewelcrafting", [11] = "inscription",
    },
    [11] = {
        [0] = "quiver ammo pouch ammunition", [1] = "quiver ammo pouch ammunition",
        [2] = "quiver ammo pouch ammunition", [3] = "ammo pouch quiver ammunition",
    },
    [15] = {
        [0] = "junk", [1] = "reagent", [2] = "companion pet", [3] = "holiday",
        [4] = "other", [5] = "mount",
    },
}

local function ItemContext(info)
    local parts = {}
    local class = info[3]
    local cls = ITEM_CLASS_CONTEXT[class]
    if cls then parts[#parts + 1] = cls end
    local subMap = ITEM_SUBCLASS_CONTEXT[class]
    local sub = subMap and subMap[info[4]]
    if sub then parts[#parts + 1] = sub end
    return table.concat(parts, " ")
end


-- WorldMapArea art folders whose client display name differs from the art
-- folder name ("Hilsbrad" -> "Hillsbrad Foothills", ...).
local FOLDER_ALIASES = {
    Alterac = "Alterac Mountains",
    Arathi = "Arathi Highlands",
    Aszhara = "Azshara",
    Barrens = "The Barrens",
    Darnassis = "Darnassus",
    Dustwallow = "Dustwallow Marsh",
    Elwynn = "Elwynn Forest",
    Hellfire = "Hellfire Peninsula",
    Hilsbrad = "Hillsbrad Foothills",
    Hinterlands = "The Hinterlands",
    LakeWintergrasp = "Wintergrasp",
    Ogrimmar = "Orgrimmar",
    Redridge = "Redridge Mountains",
    Silverpine = "Silverpine Forest",
    Stormwind = "Stormwind City",
    Stranglethorn = "Stranglethorn Vale",
    Sunwell = "Isle of Quel'Danas",
    Tirisfal = "Tirisfal Glades",
    -- Map folders with no direct world-map zone name.
    Durotar = "Durotar",
    Mulgore = "Mulgore",
    Teldrassil = "Teldrassil",
}
VF.FOLDER_ALIASES = FOLDER_ALIASES

local DEFAULT_DB = {
    scale = 1,
    filter = "all",
    factionOnly = false,
    follow = true,
    viewZone = nil,
    trackedEntry = nil,
    trackedArea = nil,
    autoWaypoint = true,
    showArrow = true,
    winPoint = nil,
    arrowPoint = nil,
    minimap = { hide = false, angle = 205 },
}

-- Small helpers ------------------------------------------------------------
local function trim(s)
    return (string.gsub(s or "", "^%s*(.-)%s*$", "%1"))
end

local function norm(name)
    if type(name) ~= "string" then return "" end
    local n = strlower(name)
    n = string.gsub(n, "[^%w]", "")
    n = string.gsub(n, "^the", "")
    return n
end
VF.Norm = norm

local function hasword(s, pat)
    return strfind(s, pat, 1, true) ~= nil
end

function VF:Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99VendorFinder|r: " .. tostring(msg))
end

-- Data preparation ---------------------------------------------------------
function VF:ClassifyVendor(v)
    local s = v.lsub
    local flags = v.flags

    local weapon = hasword(s, "weapon") or hasword(s, "bowyer") or hasword(s, "gunsmith")
        or hasword(s, "axe") or hasword(s, "blade") or hasword(s, "dagger")
        or hasword(s, "mace") or hasword(s, "polearm") or hasword(s, "crossbow")
        or hasword(s, "fist") or hasword(s, "ammo")
    local armor = hasword(s, "armor") or hasword(s, "armorer") or hasword(s, "leather")
        or hasword(s, "mail") or hasword(s, "plate") or hasword(s, "cloth")
        or hasword(s, "shield") or hasword(s, "cloak") or hasword(s, "wear")
    local food = hasword(s, "food") or hasword(s, "drink") or hasword(s, "butcher")
        or hasword(s, "bartender") or hasword(s, "innkeeper") or hasword(s, "wine")
        or hasword(s, "cheese") or hasword(s, "meat") or hasword(s, "fish")
        or hasword(s, "fruit") or hasword(s, "smokywood") or hasword(s, "baker")
        or hasword(s, "cook")
    local reagent = hasword(s, "reagent") or hasword(s, "poison")
    local prof = hasword(s, "blacksmithing") or hasword(s, "alchemy")
        or hasword(s, "engineering") or hasword(s, "tailoring")
        or hasword(s, "leatherworking") or hasword(s, "enchanting")
        or hasword(s, "cooking") or hasword(s, "fishing")
        or hasword(s, "jewelcrafting") or hasword(s, "inscription")
        or hasword(s, "mining") or hasword(s, "skinning") or hasword(s, "first aid")
    local trade = (not prof) and (not reagent) and (
        hasword(s, "trade supplies") or hasword(s, "trade goods")
        or hasword(s, "general goods") or hasword(s, "general supplies")
        or hasword(s, "goods") or hasword(s, "supplies"))

    -- Vendors without a subtype: fall back to what they actually stock.
    if s == "" and #v.stock > 0 then
        local n = #v.stock
        local weaponCount, armorCount, tradeCount = 0, 0, 0
        for i = 1, n do
            local item = VF_ITEMS[v.stock[i]]
            if item then
                local class = item[3]
                if class == 2 then
                    weaponCount = weaponCount + 1
                elseif class == 4 then
                    armorCount = armorCount + 1
                elseif class == 7 or class == 5 then
                    tradeCount = tradeCount + 1
                end
            end
        end
        if weaponCount * 2 >= n then weapon = true end
        if armorCount * 2 >= n then armor = true end
        if tradeCount * 2 >= n then trade = true end
    end

    v.isWeapon  = weapon
    v.isArmor   = armor
    v.isFood    = food or band(flags, VF.FLAG.FOOD) ~= 0
    v.isReagent = reagent or band(flags, VF.FLAG.REAGENT) ~= 0 or band(flags, VF.FLAG.POISON) ~= 0
    v.isProf    = prof
    v.isTrade   = trade
end

function VF:PrepareData()
    if self.dataReady then return end

    self.zones = VF_ZONES
    self.items = VF_ITEMS
    self.zoneList = {}
    self.zoneByName = {}
    self.zoneByFolder = {}
    self.zoneByWMA = {}
    self.zoneNorm = {}

    for area, z in pairs(VF_ZONES) do
        z.area = area
        z.folder = z[1]
        z.name = z[2]
        z.cont = z[3]
        z.map = z[8]
        z.wma = z[9]
        self.zoneList[#self.zoneList + 1] = area
        self.zoneByName[norm(z.name)] = area
        self.zoneByFolder[norm(z.folder)] = area
        self.zoneByWMA[z.wma] = area
        self.zoneNorm[area] = norm(z.name)
    end
    table.sort(self.zoneList, function(a, b)
        local za, zb = VF_ZONES[a], VF_ZONES[b]
        local ca, cb = za[3], zb[3]
        if ca == 0 then ca = 99 end
        if cb == 0 then cb = 99 end
        if ca ~= cb then return ca < cb end
        return za[2] < zb[2]
    end)

    self.vendors = {}
    self.byZone = {}
    self.byItem = {}
    self.vendorCount = 0
    local count = 0

    for entry, v in pairs(VF_NPCS) do
        v.id = entry
        v.name = v[1]
        v.sub = v[2] or ""
        v.flags = v[3] or 0
        v.homeArea = v[4]
        v.faction = v[5] or ""
        v.spawns = v[6] or {}
        v.stock = v[7] or {}
        v.lname = strlower(v.name)
        v.lsub = strlower(v.sub)
        self:ClassifyVendor(v)
        self.vendors[entry] = v
        count = count + 1

        for area in pairs(v.spawns) do
            local list = self.byZone[area]
            if not list then
                list = {}
                self.byZone[area] = list
            end
            list[#list + 1] = v
        end
        for i = 1, #v.stock do
            local item = v.stock[i]
            local list = self.byItem[item]
            if not list then
                list = {}
                self.byItem[item] = list
            end
            list[#list + 1] = v
        end
    end
    self.vendorCount = count

    for _, list in pairs(self.byZone) do
        table.sort(list, function(a, b)
            if a.lname == b.lname then return a.id < b.id end
            return a.lname < b.lname
        end)
    end

    self.itemKeys = {}
    for item in pairs(VF_ITEMS) do
        self.itemKeys[#self.itemKeys + 1] = item
    end
    table.sort(self.itemKeys)

    self.dataReady = true
end

function VF:EnsureItemNames()
    if self.itemLower then return end
    local lower, context = {}, {}
    for item, info in pairs(VF_ITEMS) do
        lower[item] = strlower(info[1])
        context[item] = ItemContext(info)
    end
    self.itemLower = lower
    self.itemContext = context
end

-- Zone helpers -------------------------------------------------------------
function VF:GetZone(area)
    return self.zones and self.zones[area]
end

function VF:ZoneName(area)
    local z = self.zones and self.zones[area]
    return z and z.name or "Unknown"
end

function VF:ZoneLabel(area)
    local z = self.zones and self.zones[area]
    if not z then return "Unknown" end
    if z.cont == 0 then
        return z.name
    end
    return z.name
end

function VF:ZoneVendorCount(area)
    local list = self.byZone and self.byZone[area]
    return list and #list or 0
end

function VF:AreaForName(name)
    local n = norm(name)
    if n == "" then return nil end
    local area = self.zoneByName[n]
    if area then return area end
    for i = 1, #self.zoneList do
        local candidate = self.zoneList[i]
        local zn = self.zoneNorm[candidate]
        if zn and zn ~= "" and (strfind(zn, n, 1, true) or strfind(n, zn, 1, true)) then
            return candidate
        end
    end
    return nil
end

function VF:AreaForMap(folder, wmaID)
    if folder then
        local area = self.zoneByFolder[norm(folder)]
        if area then return area end
    end
    if wmaID then
        local area = self.zoneByWMA[wmaID] or self.zoneByWMA[wmaID - 1]
        if area then return area end
    end
    return self:AreaForName(GetRealZoneText()) or self:AreaForName(GetZoneText())
end

function VF:MapToWorld(area, mx, my)
    local z = self.zones[area]
    if not z then return nil end
    local worldY = z[4] + (z[5] - z[4]) * mx
    local worldX = z[6] + (z[7] - z[6]) * my
    return worldX, worldY
end

function VF:WorldToMap(area, worldX, worldY)
    local z = self.zones[area]
    if not z then return nil end
    local mx = (worldY - z[4]) / (z[5] - z[4])
    local my = (worldX - z[6]) / (z[7] - z[6])
    return mx, my
end

-- Player state -------------------------------------------------------------
function VF:UpdatePlayer(force)
    local now = GetTime()
    if not force and now - (self.lastPlayerRead or 0) < 0.35 then
        return false
    end
    self.lastPlayerRead = now

    if WorldMapFrame and WorldMapFrame:IsShown() then
        return false
    end

    local oldCont, oldZone = GetCurrentMapContinent(), GetCurrentMapZone()
    if not pcall(SetMapToCurrentZone) then
        return false
    end

    local folder = GetMapInfo()
    local mx, my = GetPlayerMapPosition("player")
    local wmaID = GetCurrentMapAreaID()

    if oldCont and oldCont > 0 then
        if oldZone and oldZone > 0 then
            pcall(SetMapZoom, oldCont, oldZone)
        else
            pcall(SetMapZoom, oldCont)
        end
    else
        pcall(SetMapToCurrentZone)
    end

    if not mx or not my or (mx <= 0 and my <= 0) then
        self.player = nil
        return true
    end

    local area = self:AreaForMap(folder, wmaID)
    local player = {
        area = area,
        folder = folder,
        mapX = mx,
        mapY = my,
        facing = GetPlayerFacing() or 0,
        realZone = GetRealZoneText() or "",
    }
    if area then
        player.worldX, player.worldY = self:MapToWorld(area, mx, my)
    end
    self.player = player
    return true
end

function VF:GetPlayer()
    return self.player
end

function VF:GetViewZone()
    local db = self.db
    if db and db.viewZone and self.zones[db.viewZone] then
        return db.viewZone
    end
    if self.player and self.player.area then
        return self.player.area
    end
    return self.zoneList[1]
end

function VF:SetViewZone(area)
    if not area or not self.zones[area] then return end
    self.db.viewZone = area
    if self.OnViewZoneChanged then self.OnViewZoneChanged(area) end
end

-- Distance / direction -----------------------------------------------------
-- Returns distance in yards plus the east/north deltas from the player.
function VF:DeltasTo(area, x, y)
    local p = self.player
    if not p or not p.area then return nil end
    local z1 = self.zones[p.area]
    local z2 = self.zones[area]
    if not z1 or not z2 then return nil end

    local dEast, dNorth
    if p.area == area then
        dEast = (z1[5] - z1[4]) * (x - p.mapX)
        dNorth = (z1[7] - z1[6]) * (y - p.mapY)
    elseif z1[3] > 0 and z1[3] == z2[3] and p.worldX then
        local worldX, worldY = self:MapToWorld(area, x, y)
        dEast = worldY - p.worldY
        dNorth = worldX - p.worldX
    else
        return nil
    end
    local dist = sqrt(dEast * dEast + dNorth * dNorth)
    return dist, dEast, dNorth
end

-- Texture rotation (positive = counter-clockwise in 3.3.5) that points an
-- up-facing arrow at a target on a north-up map, plus the distance in yards.
-- The HUD arrow subtracts GetPlayerFacing() to stay camera-relative.
function VF:BearingTo(area, x, y)
    local dist, dEast, dNorth = self:DeltasTo(area, x, y)
    if not dist then return nil end
    return atan2(dEast, dNorth), dist
end

function VF:NearestSpawn(v, area)
    local list = v.spawns and v.spawns[area]
    if not list or #list < 2 then return nil end
    local p = self.player
    if not p or p.area ~= area then
        return list[1], list[2]
    end
    local z = self.zones[area]
    local w, h = z[5] - z[4], z[7] - z[6]
    local bestX, bestY, bestD
    for i = 1, #list - 1, 2 do
        local x, y = list[i], list[i + 1]
        local dx, dy = (x - p.mapX) * w, (y - p.mapY) * h
        local d = dx * dx + dy * dy
        if not bestD or d < bestD then
            bestD, bestX, bestY = d, x, y
        end
    end
    return bestX, bestY
end

-- Filtering / search -------------------------------------------------------
function VF:MatchCategory(v, key)
    if key == "all" then return true end
    local f = v.flags
    if key == "goods"   then return band(f, VF.FLAG.VENDOR) ~= 0 end
    if key == "repair"  then return band(f, VF.FLAG.REPAIR) ~= 0 end
    if key == "inn"     then return band(f, VF.FLAG.INN) ~= 0 end
    if key == "bank"    then return band(f, VF.FLAG.BANK) ~= 0 end
    if key == "auction" then return band(f, VF.FLAG.AUCTION) ~= 0 end
    if key == "stable"  then return band(f, VF.FLAG.STABLE) ~= 0 end
    if key == "flight"  then return band(f, VF.FLAG.FLIGHT) ~= 0 end
    if key == "trainer" then return band(f, TRAINER_FLAGS) ~= 0 end
    if key == "weapon"  then return v.isWeapon end
    if key == "armor"   then return v.isArmor end
    if key == "food"    then return v.isFood end
    if key == "trade"   then return v.isTrade end
    if key == "reagent" then return v.isReagent end
    if key == "prof"    then return v.isProf end
    return true
end

local function factionOK(v, faction, only)
    if not only then return true end
    local f = v.faction
    if f == "" or f == "AH" then return true end
    if not faction then return true end
    return strfind(f, faction, 1, true) ~= nil
end

function VF:FactionOK(v, only)
    return factionOK(v, self.playerFaction, only)
end

function VF:PassesFilters(v, filterKey, factionOnly)
    return self:MatchCategory(v, filterKey or "all") and self:FactionOK(factionOnly)
end

local SERVICE_TESTS = {
    { "weapon",  VF.FLAG.VENDOR, "Weapon vendor" },
    { "armor",   VF.FLAG.VENDOR, "Armor vendor" },
    { "food",    VF.FLAG.FOOD,   "Food & drink" },
    { "reagent", VF.FLAG.REAGENT,"Reagents" },
    { "repair",  VF.FLAG.REPAIR, "Repair" },
    { "inn",     VF.FLAG.INN,    "Innkeeper" },
    { "bank",    VF.FLAG.BANK,   "Banker" },
    { "auction", VF.FLAG.AUCTION,"Auctioneer" },
    { "stable",  VF.FLAG.STABLE, "Stable master" },
    { "flight",  VF.FLAG.FLIGHT, "Flight master" },
}

-- Human readable service list for the detail panel.
function VF:ServiceList(v)
    local out = {}
    local flags = v.flags
    for i = 1, #SERVICE_TESTS do
        local test = SERVICE_TESTS[i]
        if band(flags, test[2]) ~= 0 then
            local label = test[3]
            if test[1] == "weapon" then
                if v.isWeapon then out[#out + 1] = "Weapon vendor" end
            elseif test[1] == "armor" then
                if v.isArmor then out[#out + 1] = "Armor vendor" end
            elseif test[1] == "food" then
                if v.isFood then out[#out + 1] = "Food & drink" end
            elseif test[1] == "reagent" then
                if v.isReagent then out[#out + 1] = "Reagents" end
            else
                out[#out + 1] = label
            end
        end
    end
    if band(flags, TRAINER_FLAGS) ~= 0 then
        out[#out + 1] = "Trainer"
    end
    if #out == 0 then
        if band(flags, VF.FLAG.VENDOR) ~= 0 then
            out[1] = v.sub ~= "" and v.sub or "Vendor"
        else
            out[1] = "NPC"
        end
    end
    return out
end

-- Pin tint per primary service.
local PIN_COLORS = {
    goods   = { 1.00, 0.80, 0.22 },
    weapon  = { 0.98, 0.45, 0.35 },
    armor   = { 0.60, 0.70, 0.98 },
    food    = { 0.95, 0.70, 0.40 },
    trade   = { 0.92, 0.88, 0.55 },
    reagent = { 0.50, 0.90, 0.55 },
    prof    = { 0.70, 0.85, 0.95 },
    repair  = { 0.40, 0.88, 0.40 },
    inn     = { 0.45, 0.62, 1.00 },
    bank    = { 1.00, 0.72, 0.25 },
    auction = { 1.00, 0.95, 0.45 },
    stable  = { 0.85, 0.65, 0.45 },
    flight  = { 0.35, 0.95, 0.95 },
    trainer = { 0.78, 0.58, 1.00 },
}

function VF:PinColor(v)
    local flags = v.flags
    local key
    if band(flags, VF.FLAG.REPAIR) ~= 0 then
        key = "repair"
    elseif band(flags, VF.FLAG.INN) ~= 0 then
        key = "inn"
    elseif band(flags, VF.FLAG.AUCTION) ~= 0 then
        key = "auction"
    elseif band(flags, VF.FLAG.BANK) ~= 0 then
        key = "bank"
    elseif band(flags, VF.FLAG.STABLE) ~= 0 then
        key = "stable"
    elseif band(flags, VF.FLAG.FLIGHT) ~= 0 then
        key = "flight"
    elseif band(flags, TRAINER_FLAGS) ~= 0 then
        key = "trainer"
    elseif v.isWeapon then
        key = "weapon"
    elseif v.isArmor then
        key = "armor"
    elseif v.isFood then
        key = "food"
    elseif v.isReagent then
        key = "reagent"
    elseif v.isProf then
        key = "prof"
    elseif v.isTrade then
        key = "trade"
    else
        key = "goods"
    end
    local color = PIN_COLORS[key]
    return color[1], color[2], color[3]
end

-- Short description of a vendor's primary role, e.g. "Weaponsmith".
function VF:RoleText(v)
    if v.sub ~= "" then return v.sub end
    local services = self:ServiceList(v)
    return services[1] or "NPC"
end

local function tokensMatch(text, tokens)
    for i = 1, #tokens do
        if not strfind(text, tokens[i], 1, true) then return false end
    end
    return true
end

-- Each token may match either the item's name or its class/subclass words.
local function itemTokensMatch(name, context, tokens)
    for i = 1, #tokens do
        local token = tokens[i]
        local hit = (name and strfind(name, token, 1, true))
            or (context and strfind(context, token, 1, true))
        if not hit then return false end
    end
    return true
end

-- Builds the visible result list.
-- Empty query  -> vendors in `zoneArea`.
-- Non-empty    -> global match on vendor name, service type and sold item names
--                 or item category keywords (ammo -> arrows/bullets, etc).
function VF:BuildResults(query, filterKey, factionOnly, zoneArea, itemFilter)
    local results = {}
    local seen = {}
    local faction = self.playerFaction

    local q = trim(strlower(query or ""))
    local tokens = {}
    for token in string.gmatch(q, "%S+") do
        tokens[#tokens + 1] = token
    end

    if #tokens == 0 then
        local list = self.byZone[zoneArea]
        if not list then return results, false end
        local p = self.player
        for i = 1, #list do
            local v = list[i]
            if self:MatchCategory(v, filterKey) and factionOK(v, faction, factionOnly) then
                local dist
                if p and p.area == zoneArea then
                    local x, y = self:NearestSpawn(v, zoneArea)
                    if x then dist = self:DeltasTo(zoneArea, x, y) end
                end
                results[#results + 1] = { vendor = v, vendorArea = zoneArea, distance = dist }
            end
        end
        table.sort(results, function(a, b)
            local da, db = a.distance, b.distance
            if da and db and da ~= db then return da < db end
            if da and not db then return true end
            if db and not da then return false end
            return a.vendor.lname < b.vendor.lname
        end)
        return results, false
    end

    -- Vendor name / subtype matches.
    for i = 1, #self.zoneList do
        local area = self.zoneList[i]
        local list = self.byZone[area]
        if list then
            for j = 1, #list do
                local v = list[j]
                if not seen[v.id] and factionOK(v, faction, factionOnly)
                    and self:MatchCategory(v, filterKey) then
                    if tokensMatch(v.lname, tokens) or tokensMatch(v.lsub, tokens)
                        or tokensMatch(v.lname .. " " .. v.lsub, tokens) then
                        seen[v.id] = true
                        results[#results + 1] = { vendor = v, vendorArea = v.homeArea, nameMatch = true }
                    end
                end
            end
        end
    end

    -- An item picked from the suggestion list is seeded by id first so that a
    -- selection always yields at least its own vendors, regardless of how the
    -- text tokenises.  Category/text matches are still added below.
    if itemFilter then
        local vendors = self.byItem[itemFilter]
        if vendors then
            for i = 1, #vendors do
                local v = vendors[i]
                if not seen[v.id] and factionOK(v, faction, factionOnly)
                    and self:MatchCategory(v, filterKey) then
                    seen[v.id] = true
                    results[#results + 1] = { vendor = v, vendorArea = v.homeArea,
                        itemMatch = itemFilter }
                end
            end
        end
    end

    -- Item sold matches, by name or by class/subclass keywords.  Very short
    -- queries stay name-only: every class word would match a single letter.
    self:EnsureItemNames()
    local matched = {}
    local itemContext = self.itemContext or {}
    local useContext = #q >= 3
    for i = 1, #self.itemKeys do
        local item = self.itemKeys[i]
        local hit
        if useContext then
            hit = itemTokensMatch(self.itemLower[item], itemContext[item], tokens)
        else
            hit = tokensMatch(self.itemLower[item], tokens)
        end
        if hit then matched[item] = true end
    end
    for i = 1, #self.itemKeys do
        local item = self.itemKeys[i]
        local vendors = matched[item] and self.byItem[item]
        if vendors then
            for j = 1, #vendors do
                local v = vendors[j]
                if not seen[v.id] and factionOK(v, faction, factionOnly)
                    and self:MatchCategory(v, filterKey) then
                    seen[v.id] = true
                    results[#results + 1] = { vendor = v, vendorArea = v.homeArea, itemMatch = item }
                end
            end
        end
    end

    table.sort(results, function(a, b)
        if a.nameMatch ~= b.nameMatch then return a.nameMatch end
        return a.vendor.lname < b.vendor.lname
    end)

    if #results > 500 then
        for i = #results, 501, -1 do results[i] = nil end
    end
    return results, #results >= 500
end

-- Autocomplete -------------------------------------------------------------
-- Number of vendors matching a service category (cached; only computed for
-- categories that actually appear in a suggestion list).
function VF:CategoryCount(key)
    self.categoryCounts = self.categoryCounts or {}
    local n = self.categoryCounts[key]
    if n then return n end
    n = 0
    for _, v in pairs(self.vendors) do
        if self:MatchCategory(v, key) then n = n + 1 end
    end
    self.categoryCounts[key] = n
    return n
end

-- Suggestions for the search box: items sold, vendor names and service
-- filters that contain `query`.  Items and vendors only appear when they have
-- at least one vendor passing the active filter/faction toggle, so picking a
-- suggestion always yields results.
function VF:BuildSuggestions(query, filterKey, factionOnly, limit)
    limit = limit or 8
    local out = {}
    local q = trim(strlower(query or ""))
    if q == "" or not self.dataReady then return out end

    local faction = self.playerFaction
    local function matchScore(text)
        if not text then return nil end
        local pos = strfind(text, q, 1, true)
        if not pos then return nil end
        if pos == 1 then return 0 end
        if strsub(text, pos - 1, pos - 1) == " " then return 1 end
        return 2
    end
    local function passes(v)
        return factionOK(v, faction, factionOnly)
            and self:MatchCategory(v, filterKey or "all")
    end

    -- Service filters are collected first so a prefix match ("weap" ->
    -- Weapons) reserves a slot instead of being crowded out by item names.
    local services = {}
    for i = 2, #VF.CATEGORY_MENU do
        local key, label = VF.CATEGORY_MENU[i][1], VF.CATEGORY_MENU[i][2]
        local score = matchScore(strlower(label))
        if score then
            local count = self:CategoryCount(key)
            if count > 0 then
                services[#services + 1] = { kind = "service", key = key,
                    text = label, score = score, order = i, count = count }
            end
        end
    end
    table.sort(services, function(a, b)
        if a.score ~= b.score then return a.score < b.score end
        return a.order < b.order
    end)
    local reserved = 0
    for i = 1, #services do
        if services[i].score == 0 and reserved < 2 then
            reserved = reserved + 1
        end
    end
    local itemBudget = limit - reserved

    -- Items ---------------------------------------------------------------
    self:EnsureItemNames()
    local qTokens = {}
    for token in string.gmatch(q, "%S+") do
        qTokens[#qTokens + 1] = token
    end
    local itemContext = self.itemContext or {}
    local useContext = #q >= 3
    local candidates = {}
    for i = 1, #self.itemKeys do
        local item = self.itemKeys[i]
        local name = self.itemLower[item]
        local score = matchScore(name)
        if not score and useContext then
            local contextScore = matchScore(itemContext[item])
            if contextScore then
                -- Context-only matches rank after direct name matches.
                score = contextScore + 1
            elseif #qTokens > 1 and itemTokensMatch(name, itemContext[item], qTokens) then
                score = 3
            end
        end
        if score then
            candidates[#candidates + 1] = { item = item, score = score,
                text = VF_ITEMS[item][1] }
        end
    end
    table.sort(candidates, function(a, b)
        if a.score ~= b.score then return a.score < b.score end
        return a.text < b.text
    end)
    local checked = 0
    for i = 1, #candidates do
        if #out >= itemBudget or checked >= 80 then break end
        local c = candidates[i]
        local list = self.byItem[c.item]
        local count = 0
        if list then
            checked = checked + 1
            for j = 1, #list do
                if passes(list[j]) then count = count + 1 end
            end
        end
        if count > 0 then
            out[#out + 1] = { kind = "item", item = c.item, text = c.text,
                score = c.score, count = count }
        end
    end

    -- Vendors -------------------------------------------------------------
    if #out < limit - reserved then
        local vendors = {}
        for _, v in pairs(self.vendors) do
            local score = matchScore(v.lname)
            if not score and v.lsub ~= "" then score = matchScore(v.lsub) end
            if score and passes(v) then
                vendors[#vendors + 1] = { kind = "vendor", vendor = v,
                    area = v.homeArea, text = v.name, score = score }
            end
        end
        table.sort(vendors, function(a, b)
            if a.score ~= b.score then return a.score < b.score end
            return a.text < b.text
        end)
        for i = 1, #vendors do
            if #out >= limit - reserved then break end
            out[#out + 1] = vendors[i]
        end
    end

    -- Service filters -----------------------------------------------------
    for i = 1, #services do
        if #out >= limit then break end
        out[#out + 1] = services[i]
    end

    return out
end

-- Tracking ----------------------------------------------------------------
function VF:BuildClientZoneIndex()
    if self.clientZoneIndex then return end
    local index = {}
    for c = 1, 4 do
        local names = { GetMapZones(c) }
        for i = 1, #names do
            index[norm(names[i])] = i
        end
    end
    self.clientZoneIndex = index
end

function VF:ClientZoneIndex(area)
    local z = self.zones[area]
    if not z then return nil end
    self:BuildClientZoneIndex()
    local idx = self.clientZoneIndex[norm(z.name)]
    if idx then return idx end
    local alias = FOLDER_ALIASES[z.folder]
    if alias then
        idx = self.clientZoneIndex[norm(alias)]
        if idx then return idx end
    end
    return nil
end

function VF:ClearTomTom()
    if self.tomtomUID and TomTom and TomTom.RemoveWaypoint then
        pcall(TomTom.RemoveWaypoint, TomTom, self.tomtomUID)
    end
    self.tomtomUID = nil
end

function VF:SetTomTomWaypoint(area, x, y, title)
    if not (TomTom and TomTom.AddZWaypoint) then return false end
    local z = self.zones[area]
    if not z or z.cont < 1 or z.cont > 4 then return false end
    local zi = self:ClientZoneIndex(area)
    if not zi then return false end
    self:ClearTomTom()
    local uid = TomTom:AddZWaypoint(z.cont, zi, x * 100, y * 100, title)
    self.tomtomUID = uid
    return true
end

function VF:GetTrackedVendor()
    local entry = self.trackedEntry
    return entry and self.vendors[entry]
end

function VF:Track(entry, area)
    local v = self.vendors[entry]
    if not v then return end
    if not area or not v.spawns[area] then
        area = v.homeArea
    end
    if not area or not v.spawns[area] then
        area = next(v.spawns)
    end
    if not area then return end

    self.trackedEntry = entry
    self.trackedArea = area
    self.db.trackedEntry = entry
    self.db.trackedArea = area

    if self.db.autoWaypoint then
        local x, y = self:NearestSpawn(v, area)
        if x then self:SetTomTomWaypoint(area, x, y, v.name) end
    end

    if self.OnTrackChanged then self.OnTrackChanged() end
end

function VF:Untrack()
    self.trackedEntry = nil
    self.trackedArea = nil
    self.db.trackedEntry = nil
    self.db.trackedArea = nil
    self:ClearTomTom()
    if self.OnTrackChanged then self.OnTrackChanged() end
end

function VF:TrackedPoint()
    local v = self:GetTrackedVendor()
    if not v then return nil end
    local area = self.trackedArea or v.homeArea
    if not area then return nil end
    local x, y = self:NearestSpawn(v, area)
    if not x then return nil end
    return area, x, y, v
end

-- Saved variables ----------------------------------------------------------
function VF:InitDB()
    VendorFinderDB = VendorFinderDB or {}
    local db = VendorFinderDB
    for key, value in pairs(DEFAULT_DB) do
        if db[key] == nil then
            if type(value) == "table" then
                local copy = {}
                for k, v in pairs(value) do copy[k] = v end
                db[key] = copy
            else
                db[key] = value
            end
        end
    end
    if type(db.minimap) ~= "table" then db.minimap = { hide = false, angle = 205 } end
    if db.minimap.hide == nil then db.minimap.hide = false end
    if db.minimap.angle == nil then db.minimap.angle = 205 end
    self.db = db
end

-- Minimap button -----------------------------------------------------------
local minimapButton

local function minimapButtonUpdate()
    if not minimapButton then return end
    local angle = math.rad(VendorFinder.db.minimap.angle or 205)
    local radius = (Minimap:GetWidth() / 2) + 6
    minimapButton:ClearAllPoints()
    minimapButton:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function minimapButtonOnDrag(self)
    local mx, my = GetCursorPosition()
    local scale = UIParent:GetEffectiveScale()
    local cx, cy = Minimap:GetCenter()
    mx, my = mx / scale, my / scale
    local angle = math.deg(math.atan2(my - cy, mx - cx))
    VendorFinder.db.minimap.angle = angle
    minimapButtonUpdate()
end

function VF:CreateMinimapButton()
    if minimapButton or self.db.minimap.hide then return end

    local button = CreateFrame("Button", "VendorFinderMinimapButton", Minimap)
    button:SetSize(32, 32)
    button:SetFrameStrata("MEDIUM")
    button:SetClampedToScreen(true)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetMovable(true)

    local icon = button:CreateTexture(nil, "BACKGROUND")
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER", 0, 0)
    icon:SetTexture("Interface\\Icons\\INV_Misc_Map_01")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    button.icon = icon

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetSize(52, 52)
    border:SetPoint("TOPLEFT", 0, 0)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    local highlight = button:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetSize(32, 32)
    highlight:SetPoint("CENTER")
    highlight:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    highlight:SetBlendMode("ADD")

    button:SetHighlightTexture(highlight)

    button:SetScript("OnClick", function(_, mouseButton)
        if mouseButton == "RightButton" then
            if VendorFinder:GetTrackedVendor() then
                VendorFinder:Untrack()
                VendorFinder:Print("Tracking cleared.")
            else
                VendorFinder:ToggleMainFrame()
            end
        else
            VendorFinder:ToggleMainFrame()
        end
    end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("VendorFinder", 1, 0.82, 0)
        GameTooltip:AddLine("Left-click: open vendor map", 1, 1, 1)
        GameTooltip:AddLine("Right-click: clear tracking", 1, 1, 1)
        GameTooltip:AddLine("Drag: move button", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    button:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", minimapButtonOnDrag)
    end)
    button:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)

    minimapButton = button
    minimapButtonUpdate()
end

function VF:SetMinimapButtonShown(shown)
    self.db.minimap.hide = not shown
    if shown then
        if minimapButton then
            minimapButton:Show()
        else
            self:CreateMinimapButton()
        end
    elseif minimapButton then
        minimapButton:Hide()
    end
end

-- Addon lifecycle ----------------------------------------------------------
local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("ZONE_CHANGED")
events:RegisterEvent("ZONE_CHANGED_INDOORS")
events:RegisterEvent("ZONE_CHANGED_NEW_AREA")

events:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= "VendorFinder" then return end
        VF:InitDB()
        VF:PrepareData()
        VF.trackedEntry = VF.db.trackedEntry
        VF.trackedArea = VF.db.trackedArea
        VF:UpdatePlayer(true)
        if VF.db.viewZone == nil and VF.player and VF.player.area then
            VF.db.viewZone = VF.player.area
        end
    elseif event == "PLAYER_LOGIN" then
        local group = UnitFactionGroup("player")
        VF.playerFaction = group == "Alliance" and "A" or group == "Horde" and "H" or nil
        VF:CreateMinimapButton()
        if VF.trackedEntry and VF.db.autoWaypoint then
            local area, x, y = VF:TrackedPoint()
            local vendor = VF:GetTrackedVendor()
            if area and x and vendor then
                VF:SetTomTomWaypoint(area, x, y, vendor.name)
            end
        end
    elseif event == "PLAYER_ENTERING_WORLD" then
        VF:UpdatePlayer(true)
        if VF.OnPlayerMoved then VF.OnPlayerMoved() end
    else
        VF:UpdatePlayer(true)
        if VF.db and VF.db.follow and VF.player and VF.player.area
            and VF.OnFollowZone then
            VF.OnFollowZone(VF.player.area)
        end
        if VF.OnPlayerMoved then VF.OnPlayerMoved() end
    end
end)
VF.events = events
