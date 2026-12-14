local ADDON, CP = ...

-- Waylaid Crates: every crate, which trade goods fill it, how many of each you already hold (all your characters,
-- bags and bank) and what the auction house wants for them. A crate takes ONE of the bundles listed for it.
-- Open it from the "Crates" button on the main window, or Alt+Shift-click the minimap button.
-- Which goods fill which crate is game data (crate item, level it drops from, then item/count pairs); the crate and
-- bundle data was read from ForeverDB.net (https://foreverdb.net), build 1.60.1.71346, with credit.
local K = {}
CP.Crates = K

K.list = {
  { 248682, 10, { 2447, 20, 765, 20, 2449, 10, 785, 10, 2450, 10 } },
  { 248683, 10, { 2770, 20, 2771, 20 } },
  { 248684, 10, { 2589, 40, 2318, 20 } },
  { 248685, 10, { 10940, 20, 10939, 4, 10978, 6, 11084, 2 } },
  { 248686, 10, { 3820, 10, 2453, 10, 3355, 10, 3369, 10, 3356, 10 } },
  { 248687, 10, { 2775, 10, 2772, 20 } },
  { 248688, 10, { 2592, 20, 4306, 40, 2319, 20 } },
  { 248689, 10, { 11083, 20, 11082, 4, 11138, 6, 11139, 2 } },
  { 248702, 10, { 4231, 2, 2996, 20 } },
  { 248703, 10, { 2840, 20, 3576, 20, 2841, 10 } },
  { 248704, 10, { 4359, 16, 4361, 16, 4363, 4 } },
  { 248705, 10, { 2997, 6, 4305, 10, 4233, 2 } },
  { 248706, 10, { 2842, 10, 3575, 20 } },
  { 248707, 10, { 4371, 8, 4375, 7, 4382, 4, 10558, 45 } },
  { 248690, 20, { 3357, 20, 3818, 10, 3821, 10, 3358, 10 } },
  { 248691, 20, { 3819, 10, 4625, 10, 8831, 20, 8836, 10 } },
  { 248692, 20, { 2776, 10, 3858, 20 } },
  { 248693, 20, { 4338, 40, 4234, 20 } },
  { 248694, 20, { 11137, 20, 11135, 4, 11177, 6, 11178, 2 } },
  { 248708, 20, { 4339, 8, 4236, 2 } },
  { 248709, 20, { 3860, 20, 3859, 15, 3577, 10 } },
  { 248710, 20, { 4387, 8, 10559, 5, 10560, 12, 10561, 5 } },
  { 248695, 35, { 13464, 10, 8838, 20, 8839, 10, 8845, 10, 8846, 10 } },
  { 248696, 35, { 13463, 20, 13465, 20, 13466, 20, 13467, 20 } },
  { 248697, 35, { 7911, 10, 10620, 20, 11370, 20 } },
  { 248698, 35, { 14047, 40, 4304, 20, 8170, 20 } },
  { 248699, 35, { 11176, 20, 11175, 4, 14343, 6, 14344, 2 } },
  { 248711, 35, { 14048, 8, 8172, 2 } },
  { 248712, 35, { 11371, 2, 6037, 10, 12359, 20 } },
  { 248713, 35, { 15994, 5, 18631, 5, 16000, 2 } },
}

-- Craftsman's Writs: the item that starts each crafting quest, and what you must craft for it (all level 60)
K.writs = {
  { 264011, "Elixir of Ogre's Strength" },
  { 264012, "Elixir of Wisdom" },
  { 264013, "Lesser Mana Potion" },
  { 264014, "Shadow Protection Potion" },
  { 264015, "Free Action Potion" },
  { 264016, "Elixir of Lesser Agility" },
  { 264017, "Lesser Troll's Blood Elixir" },
  { 264018, "Elixir of Defense" },
  { 264019, "Draught of Water Breathing" },
  { 264020, "Pearl-Handled Dagger" },
  { 264021, "Golden Rod" },
  { 264022, "Iridescent Hammer" },
  { 264023, "Silver Skeleton Key" },
  { 264024, "Heavy Bronze Mace" },
  { 264025, "Rough Bronze Leggings" },
  { 264026, "Green Iron Gauntlets" },
  { 264027, "Big Bronze Knife" },
  { 264028, "Green Iron Boots" },
  { 264029, "Ornate Spyglass" },
  { 264030, "Explosive Sheep" },
  { 264031, "Moonsight Rifle" },
  { 264032, "Minor Recombobulator" },
  { 264033, "Practice Lock" },
  { 264034, "Shadow Goggles" },
  { 264035, "Gnomish Universal Remote" },
  { 264036, "Big Bronze Bomb" },
  { 264037, "Crafted Solid Shot" },
  { 264038, "Heavy Leather Ball" },
  { 264039, "Fine Leather Pants" },
  { 264040, "Herbalist's Gloves" },
  { 264041, "Dark Leather Tunic" },
  { 264042, "Pilferer's Gloves" },
  { 264043, "Heavy Quiver" },
  { 264044, "Dark Leather Shoulders" },
  { 264045, "Barbaric Gloves" },
  { 264046, "Red Whelp Gloves" },
  { 264047, "Lesser Wizard's Robe" },
  { 264048, "Blue Overalls" },
  { 264049, "Azure Silk Hood" },
  { 264050, "Small Silk Pack" },
  { 264051, "Phoenix Pants" },
  { 264052, "Red Woolen Boots" },
  { 264053, "Colorful Kilt" },
  { 264054, "Greater Adept's Robe" },
  { 264055, "Spider Silk Slippers" },
  { 264056, "Frost Protection Potion" },
  { 264057, "Lesser Invisibility Potion" },
  { 264058, "Lesser Stoneshield Potion" },
  { 264059, "Nature Protection Potion" },
  { 264060, "Catseye Draught" },
  { 264061, "Great Rage Potion" },
  { 264062, "Mana Potion" },
  { 264063, "Fire Protection Potion" },
  { 264064, "Shadow Oil" },
  { 264065, "Goblin Rocket Fuel" },
  { 264066, "Elixir of Agility" },
  { 264067, "Wildvine Potion" },
  { 264068, "Steel Plate Helm" },
  { 264069, "Inlaid Mithril Cylinder" },
  { 264070, "Steel Weapon Chain" },
  { 264071, "Ornate Mithril Shoulders" },
  { 264072, "Blue Glittering Axe" },
  { 264073, "Moonsteel Broadsword" },
  { 264074, "Golden Scale Coif" },
  { 264075, "Solid Sharpening Stone" },
  { 264076, "Wicked Mithril Blade" },
  { 264077, "Truesilver Rod" },
  { 264078, "Golden Scale Gauntlets" },
  { 264079, "Heavy Mithril Axe" },
  { 264080, "Mechanical Dragonling" },
  { 264081, "Advanced Target Dummy" },
  { 264082, "Craftsman's Monocle" },
  { 264083, "Goblin Land Mine" },
  { 264084, "Catseye Ultra Goggles" },
  { 264085, "Unstable Trigger" },
  { 264086, "Flash Bomb" },
  { 264087, "Fire Goggles" },
  { 264088, "Mithril Frag Bomb" },
  { 264089, "Gyromatic Micro-Adjuster" },
  { 264090, "Mechanical Repair Kit" },
  { 264091, "Dark Iron Bomb" },
  { 264092, "Comfortable Leather Hat" },
  { 264093, "Guardian Cloak" },
  { 264094, "Dusky Bracers" },
  { 264095, "Wild Leather Helmet" },
  { 264096, "Wild Leather Shoulders" },
  { 264097, "Quickdraw Quiver" },
  { 264098, "Swift Boots" },
  { 264099, "Nightscape Shoulders" },
  { 264100, "Big Voodoo Mask" },
  { 264101, "Big Voodoo Robe" },
  { 264102, "Turtle Scale Breastplate" },
  { 264103, "Thick Leather Ammo Pouch" },
  { 264104, "Mageweave Bag" },
  { 264105, "Shadoweave Gloves" },
  { 264106, "Crimson Silk Robe" },
  { 264107, "Shadoweave Robe" },
  { 264108, "Enchanted Mageweave Pouch" },
  { 264109, "Star Belt" },
  { 264110, "Black Mageweave Vest" },
  { 264111, "Red Mageweave Pants" },
  { 264112, "Orange Martial Shirt" },
  { 264113, "White Bandit Mask" },
  { 264114, "Cindercloth Robe" },
  { 264115, "Earthen Silk Belt" },
  { 264116, "Potion of Demonslaying" },
  { 264117, "Dreamless Sleep Potion" },
  { 264118, "Greater Fire Protection Potion" },
  { 264119, "Draught of Detect Demon" },
  { 264120, "Gift of Arthas" },
  { 264121, "Flask of Chromatic Resistance" },
  { 264122, "Limited Invulnerability Potion" },
  { 264123, "Major Rejuvenation Potion" },
  { 264124, "Distilled Firewater" },
  { 264125, "Radiant Circlet" },
  { 264126, "Radiant Belt" },
  { 264127, "Orcish War Leggings" },
  { 264128, "Mithril Spurs" },
  { 264129, "Imperial Plate Chest" },
  { 264130, "Darkrune Gauntlets" },
  { 264131, "Huge Thorium Battleaxe" },
  { 264132, "Arcanite Skeleton Key" },
  { 264133, "Ebon Shiv" },
  { 264134, "Masterwork Target Dummy" },
  { 264135, "Green Lens" },
  { 264136, "Lifelike Mechanical Toad" },
  { 264137, "Gnomish Alarm-O-Bot" },
  { 264138, "Goblin Jumper Cables XL" },
  { 264139, "Field Repair Bot 74A" },
  { 264140, "Truesilver Transformer" },
  { 264141, "Sniper Scope" },
  { 264142, "Tranquil Mechanical Yeti" },
  { 264143, "Wicked Leather Pants" },
  { 264144, "Gordok Ogre Suit" },
  { 264145, "Volcanic Breastplate" },
  { 264146, "Runic Leather Headband" },
  { 264147, "Wicked Leather Bracers" },
  { 264148, "Chimeric Vest" },
  { 264149, "Heavy Scorpid Helm" },
  { 264150, "Runic Leather Bracers" },
  { 264151, "Frostsaber Boots" },
  { 264152, "Wizardweave Turban" },
  { 264153, "Runecloth Bag" },
  { 264154, "Runecloth Boots" },
  { 264155, "Tuxedo Jacket" },
  { 264156, "Felcloth Boots" },
  { 264157, "Cenarion Herb Bag" },
  { 264158, "Shadoweave Mask" },
  { 264159, "Ghostweave Vest" },
  { 264160, "Soul Pouch" },
}

local byCrate
local function Index()
  if byCrate then return byCrate end
  byCrate = {}
  for _, c in ipairs(K.list) do byCrate[c[1]] = c end
  return byCrate
end

local function Held(id)
  local n = 0
  for _, inv in pairs((CP.db and CP.db.inventory) or {}) do
    n = n + ((inv.bags and inv.bags[id]) or 0) + ((inv.bank and inv.bank[id]) or 0)
  end
  return n
end

local function Unit(id)
  local p = CP.db and CP.db.prices and CP.db.prices[id]
  if p and p.min and p.min > 0 then return p.min end
  local v = CP.db and CP.db.vendor and CP.db.vendor[id]
  return type(v) == "number" and v or nil
end

local function CrateName(id)
  local n = CP.ItemName(id)
  return (n:gsub("^Waylaid Crate:%s*", ""))
end

-- item tooltip: on a Waylaid Crate, what fills it; on a trade good, which crates take it
function K.Tip(tip, id)
  if not CP.db or not CP.db.settings or CP.db.settings.tooltips == false then return end
  local c = Index()[id]
  if c then
    tip:AddLine(" ")
    tip:AddLine("Profiteer: fill it with ONE of", 1, 0.82, 0)
    for i = 1, #c[3], 2 do
      local item, n = c[3][i], c[3][i + 1]
      local h = Held(item)
      local g = h >= n
      tip:AddDoubleLine("  " .. n .. " " .. CP.ItemName(item), h .. " held", g and 0.3 or 0.8, g and 1 or 0.8, g and 0.3 or 0.8, g and 0.3 or 0.7, g and 1 or 0.7, g and 0.3 or 0.7)
    end
    return
  end
  local used
  for _, cr in ipairs(K.list) do
    for i = 1, #cr[3], 2 do
      if cr[3][i] == id then
        used = used or {}
        used[#used + 1] = cr[3][i + 1] .. " for " .. CrateName(cr[1])
      end
    end
  end
  if used then
    tip:AddLine(" ")
    tip:AddLine("Profiteer: fills a Waylaid Crate (" .. table.concat(used, "; ") .. ")", 1, 0.82, 0, true)
  end
end

local function Crafters(name)
  local who = {}
  for key, profs in pairs((CP.db and CP.db.recipes) or {}) do
    for prof, recs in pairs(profs) do
      for _, r in ipairs(recs) do
        if r.name == name then who[#who + 1] = (CP.ShortName and CP.ShortName(key) or tostring(key)) .. " (" .. prof .. ")" break end
      end
    end
  end
  table.sort(who)
  return who
end

-- ready-made shopping lists for the auction house: { group, name, { id, want, id, want, ... } }
function K.ShoppingLists()
  local out = {}
  local function crateName(c) return CrateName(c[1]) end
  for _, lv in ipairs({ 10, 20, 35 }) do
    local want, order = {}, {}
    for _, c in ipairs(K.list) do
      if c[2] == lv then
        for i = 1, #c[3], 2 do
          local id, n = c[3][i], c[3][i + 1]
          if not want[id] then order[#order + 1] = id end
          want[id] = math.max(want[id] or 0, n)
        end
      end
    end
    local flat = {}
    for _, id in ipairs(order) do flat[#flat + 1] = id flat[#flat + 1] = want[id] end
    out[#out + 1] = { "Waylaid Crates", "All level " .. lv .. " crate materials", flat }
  end
  for _, c in ipairs(K.list) do
    out[#out + 1] = { "Waylaid Crates", crateName(c) .. " (level " .. c[2] .. ")", c[3] }
  end
  local w = {}
  for _, x in ipairs(K.writs) do w[#w + 1] = x[1] w[#w + 1] = 1 end
  out[#out + 1] = { "Crafting writs", "All Craftsman's Writs", w }
  return out
end

local mode, onlyFill = "crate", false
local function Build()
  local out = {}
  local function add(s) out[#out + 1] = s end
  if mode == "crate" then
    local last
    for _, c in ipairs(K.list) do
      local lines, any = {}, false
      for i = 1, #c[3], 2 do
        local item, n = c[3][i], c[3][i + 1]
        local h = Held(item)
        local ok = h >= n
        if ok then any = true end
        if ok or not onlyFill then
          local u = Unit(item)
          lines[#lines + 1] = ("   |cff%s%d x %s|r   |cffaaaaaa%d held|r%s"):format(ok and "55ff55" or "dddddd", n, CP.ItemName(item), h,
            u and ("   about " .. CP.Money(u * n)) or "")
        end
      end
      if #lines > 0 then
        if c[2] ~= last then add("|cff66ccffFrom level " .. c[2] .. "|r") last = c[2] end
        add(("|cffffd100%s|r%s"):format(CrateName(c[1]), any and "  |cff55ff55you can fill this one|r" or ""))
        for _, l in ipairs(lines) do add(l) end
      end
    end
  elseif mode == "writ" then
    local shown = 0
    for _, w in ipairs(K.writs) do
      local who = Crafters(w[2])
      if #who > 0 or not onlyFill then
        shown = shown + 1
        local h = Held(w[1])
        add(("|cffffd100%s|r%s"):format(w[2], h > 0 and ("  |cff55ff55you hold the writ" .. (h > 1 and (" x" .. h) or "") .. "|r") or ""))
        add("   " .. (#who > 0 and ("|cff55ff55Can craft:|r |cffdddddd" .. table.concat(who, ", ") .. "|r") or "|cffaaaaaaNo character of yours knows this recipe|r"))
      end
    end
    if shown == 0 then add("|cffaaaaaaNone yet. Open your profession windows so Profiteer learns your recipes.|r") end
  else
    local mats, order = {}, {}
    for _, c in ipairs(K.list) do
      for i = 1, #c[3], 2 do
        local item = c[3][i]
        if not mats[item] then mats[item] = {} order[#order + 1] = item end
        mats[item][#mats[item] + 1] = { n = c[3][i + 1], crate = CrateName(c[1]) }
      end
    end
    table.sort(order, function(a, b) return CP.ItemName(a) < CP.ItemName(b) end)
    for _, item in ipairs(order) do
      local h = Held(item)
      local u = Unit(item)
      local need = {}
      for _, m in ipairs(mats[item]) do need[#need + 1] = m.n .. " for " .. m.crate end
      add(("|cffffd100%s|r  |cffaaaaaa%d held|r%s"):format(CP.ItemName(item), h, u and ("   each " .. CP.Money(u)) or ""))
      add("   |cffdddddd" .. table.concat(need, ", ") .. "|r")
    end
  end
  return table.concat(out, "\n")
end

function K.Refresh()
  local f = K.frame
  if not f or not f:IsShown() then return end
  f.text:SetText(Build())
  f.child:SetHeight(math.max(10, f.text:GetStringHeight() + 8))
  f.modeBtn:SetText(mode == "crate" and "By material" or (mode == "mat" and "Crafting writs" or "By crate"))
  f.note:SetText(mode == "crate" and "A crate takes ONE bundle. Green = you hold enough. Counts are all your characters (bags and bank)."
    or (mode == "mat" and "Every trade good a crate takes, and which crates want it."
    or "Craftsman's Writ quests (level 60): craft the item named, then hand it in with the writ. Shows who of yours can make it."))
end

local function Create()
  local f = CreateFrame("Frame", "ProfiteerCratesFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  K.frame = f
  if CP.WinLook then CP.WinLook.Attach("crates", f) end
  f:SetSize(520, 460)
  f:SetPoint("CENTER", 40, 0)
  f:SetFrameStrata("DIALOG")
  f:SetToplevel(true)
  f:SetBackdrop({
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 32,
    insets = { left = 11, right = 12, top = 12, bottom = 11 },
  })
  local bg = f:CreateTexture(nil, "BACKGROUND")
  bg:SetDrawLayer("BACKGROUND", 1)
  bg:SetPoint("TOPLEFT", 8, -8)
  bg:SetPoint("BOTTOMRIGHT", -8, 8)
  bg:SetColorTexture(0.04, 0.04, 0.06, 0.96)
  f:EnableMouse(true)
  f:SetMovable(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  table.insert(UISpecialFrames, "ProfiteerCratesFrame")

  local title = f:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
  title:SetPoint("TOP", 0, -16)
  title:SetText("Waylaid Crates and Crafting Writs")
  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -6, -6)
  f.closeBtn = close

  f.modeBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  f.modeBtn:SetSize(120, 22)
  f.modeBtn:SetPoint("TOPLEFT", 24, -42)
  f.modeBtn:SetScript("OnClick", function() mode = (mode == "crate") and "mat" or (mode == "mat" and "writ" or "crate") K.Refresh() end)

  local cb = CreateFrame("CheckButton", "ProfiteerCratesOnlyFill", f, "UICheckButtonTemplate")
  cb:SetPoint("LEFT", f.modeBtn, "RIGHT", 10, 0)
  local t = _G["ProfiteerCratesOnlyFillText"] or cb.Text
  if t then pcall(function() t:SetText("Only ones I can fill/craft") end) end
  cb:SetScript("OnClick", function(self) onlyFill = self:GetChecked() and true or false K.Refresh() end)

  f.note = f:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  f.note:SetPoint("TOPLEFT", 26, -70)
  f.note:SetWidth(470)
  f.note:SetJustifyH("LEFT")

  local sc = CreateFrame("ScrollFrame", "ProfiteerCratesScroll", f, "UIPanelScrollFrameTemplate")
  sc:SetPoint("TOPLEFT", 24, -92)
  sc:SetPoint("BOTTOMRIGHT", -40, 20)
  f.child = CreateFrame("Frame", nil, sc)
  f.child:SetSize(440, 10)
  sc:SetScrollChild(f.child)
  f.text = f.child:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  f.text:SetPoint("TOPLEFT", 0, 0)
  f.text:SetWidth(440)
  f.text:SetJustifyH("LEFT")
  f.text:SetSpacing(2)
  f:HookScript("OnShow", K.Refresh)
end

function K.Toggle()
  if not K.frame then Create() end
  if K.frame:IsShown() then K.frame:Hide() else K.frame:Show() end
end

-- item names that were not loaded yet arrive later: redraw once they do
local pending
local ev = CreateFrame("Frame")
ev:RegisterEvent("GET_ITEM_INFO_RECEIVED")
ev:SetScript("OnEvent", function()
  if pending or not (K.frame and K.frame:IsShown()) then return end
  pending = true
  C_Timer.After(0.5, function() pending = nil K.Refresh() end)
end)
