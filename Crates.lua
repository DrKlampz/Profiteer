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
  f.modeBtn:SetText(mode == "crate" and "By material" or "By crate")
  f.note:SetText(mode == "crate" and "A crate takes ONE bundle. Green = you hold enough. Counts are all your characters (bags and bank)."
    or "Every trade good a crate takes, and which crates want it.")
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
  title:SetText("Waylaid Crates")
  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -6, -6)
  f.closeBtn = close

  f.modeBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  f.modeBtn:SetSize(110, 22)
  f.modeBtn:SetPoint("TOPLEFT", 24, -42)
  f.modeBtn:SetScript("OnClick", function() mode = (mode == "crate") and "mat" or "crate" K.Refresh() end)

  local cb = CreateFrame("CheckButton", "ProfiteerCratesOnlyFill", f, "UICheckButtonTemplate")
  cb:SetPoint("LEFT", f.modeBtn, "RIGHT", 10, 0)
  local t = _G["ProfiteerCratesOnlyFillText"] or cb.Text
  if t then pcall(function() t:SetText("Only bundles I can fill") end) end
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
