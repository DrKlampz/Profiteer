local ADDON, CP = ...
-- Profiteer's tabs sit beside the game's native Buy / Sell / Auctions tabs.
-- A panel covers the AH body and holds Profiteer's window; the game's own frames underneath are left untouched.
local AHTab = {}
CP.AHTab = AHTab

local KEYS = { { "shopping", "Shopping" }, { "cancelling", "Cancelling" }, { "crafts", "Crafts" }, { "plan", "Plan" }, { "ledger", "Ledger" } }
local tabs, host, hostBg
local embedded = false
local current

local function Blizz() return { _G.AuctionHouseFrameBuyTab, _G.AuctionHouseFrameSellTab, _G.AuctionHouseFrameAuctionsTab } end

-- the game's own pages (browse, sell, auctions ...) are put away while one of ours is showing,
-- otherwise parts of them (the sell item button, Create Auction, Buyout Mode) poke through
local GAME_PAGES = { "BrowseResultsFrame", "CategoriesList", "SearchBar", "ItemBuyFrame", "CommoditiesBuyFrame", "ItemSellFrame",
  "CommoditiesSellFrame", "ItemSellList", "CommoditiesSellList", "AuctionsFrame", "WoWTokenResults", "WoWTokenSellFrame", "BuyDialog" }
local function PutAwayGamePages()
  local AH = _G.AuctionHouseFrame
  if not AH then return end
  AHTab.putAway = AHTab.putAway or {}
  AHTab.putAwayMode = AH.displayMode
  for _, k in ipairs(GAME_PAGES) do
    local f = AH[k]
    if f and f.Hide and f.IsShown and f:IsShown() then AHTab.putAway[k] = true pcall(f.Hide, f) end
  end
end

-- clicking the game tab whose page we put away (the game thinks it is still on it, so it does nothing) would leave a blank
-- window: show those pages again. If the game did switch pages itself, it already showed the right ones.
function AHTab.RestoreGamePages()
  local AH = _G.AuctionHouseFrame
  if not (AH and AHTab.putAway) then return end
  if AH.displayMode == AHTab.putAwayMode then
    for k in pairs(AHTab.putAway) do
      local f = AH[k]
      -- only pages that belong to the game's current mode come back (never the Browse categories over the Sell form)
      local dm = AH.displayMode
      local belongs = true
      if type(dm) == "table" and #dm > 0 and type(dm[1]) == "string" then belongs = false for _, n in ipairs(dm) do if n == k then belongs = true end end end
      if f and f.Show and belongs then pcall(f.Show, f) end
    end
  end
  -- and anything of the Browse page still showing while the game is on another page goes away
  do local dm = AH.displayMode
    if type(dm) == "table" and #dm > 0 and type(dm[1]) == "string" then
      local inMode = {} for _, n in ipairs(dm) do inMode[n] = true end
      if not inMode.CategoriesList then
        for _, k in ipairs({ "CategoriesList", "BrowseResultsFrame", "SearchBar" }) do
          local f = AH[k] if f and f.Hide and f.IsShown and f:IsShown() then pcall(f.Hide, f) end
        end
      end
    end
  end
  AHTab.putAway = {}
  AHTab.RelayoutGame()
end

-- the game's lists (Auctions, Bids, Browse ...) size their column headers to the width the window had when they last laid
-- out; when we widen/narrow the window the headers keep the old width and run off the edge. Make them measure again.
function AHTab.RelayoutGame()
  local function walk(f, depth)
    if not f or depth > 4 then return end
    local tb = f.tableBuilder
    if tb and f.ScrollBox and f.ScrollBox.GetWidth then
      local w = f.ScrollBox:GetWidth()
      if w and w > 0 and tb.SetTableWidth then pcall(tb.SetTableWidth, tb, w) end
      if tb.Arrange then pcall(tb.Arrange, tb) end
      if f.RefreshScrollFrame then pcall(f.RefreshScrollFrame, f) end
    end
    if f.GetChildren then for _, c in ipairs({ f:GetChildren() }) do walk(c, depth + 1) end end
  end
  local function go()
    local AH = _G.AuctionHouseFrame
    if not (AH and AH:IsShown()) then return end
    for _, k in ipairs(GAME_PAGES) do walk(AH[k], 0) end
  end
  go()
  if CP.After then CP.After(0.1, go) CP.After(0.5, go) end
end

-- our tabs are drawn flat and hang from the bottom edge of the window, in the window's colors
local function TabColors()
  local a = (CP.AH and CP.AH.Accent and CP.AH.Accent()) or { 0.85, 0.65, 0.2 }
  local r, g, b = 0.07, 0.07, 0.09
  local L = CP.WinLook
  if L and L.On and L.On("ah") then
    local e = L.Effective("ah")
    if e and e.bgColor then r, g, b = e.bgColor[1], e.bgColor[2], e.bgColor[3] end
  end
  return a, r, g, b
end

local function StyleTab(t, on)
  if not t.pfTab then return end
  local a, r, g, b = TabColors()
  local k = t.pfTab
  if on then
    k.bg:SetColorTexture(math.min(1, r * 1.5 + 0.03), math.min(1, g * 1.5 + 0.03), math.min(1, b * 1.5 + 0.04), 1)
    k.top:SetColorTexture(a[1], a[2], a[3], 1)
    k.top:Show()
    if t.Text then t.Text:SetTextColor(1, 0.82, 0.2) end
  else
    k.bg:SetColorTexture(r * 0.8, g * 0.8, b * 0.8, 0.95)
    k.top:Hide()
    if t.Text then t.Text:SetTextColor(0.72, 0.72, 0.75) end
  end
  k.edge:SetColorTexture(a[1], a[2], a[3], on and 0.9 or 0.45)
end

local function InitTab(t)
  t.lookNoSkin = true
  for _, rg in ipairs({ t:GetRegions() }) do
    if rg.GetObjectType and rg:GetObjectType() == "Texture" then rg:SetAlpha(0) rg:Hide() end
  end
  for _, fn in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetDisabledTexture", "GetHighlightTexture" }) do
    local tx = t[fn] and t[fn](t)
    if tx then tx:SetAlpha(0) end
  end
  t:SetHeight(26)
  if t.SetHitRectInsets then t:SetHitRectInsets(0, 0, 0, 0) end   -- the template's own hit area is offset from where the flat tab is drawn
  t:SetFrameLevel((AuctionHouseFrame and AuctionHouseFrame:GetFrameLevel() or 1) + 600)
  if t.EnableMouse then t:EnableMouse(true) end
  local k = {}
  k.bg = t:CreateTexture(nil, "BACKGROUND")
  k.bg:SetAllPoints()
  k.edge = t:CreateTexture(nil, "BORDER")
  k.edge:SetPoint("BOTTOMLEFT") k.edge:SetPoint("BOTTOMRIGHT") k.edge:SetHeight(1)
  k.l = t:CreateTexture(nil, "BORDER") k.l:SetPoint("TOPLEFT") k.l:SetPoint("BOTTOMLEFT") k.l:SetWidth(1)
  k.r = t:CreateTexture(nil, "BORDER") k.r:SetPoint("TOPRIGHT") k.r:SetPoint("BOTTOMRIGHT") k.r:SetWidth(1)
  k.top = t:CreateTexture(nil, "ARTWORK")
  k.top:SetPoint("TOPLEFT") k.top:SetPoint("TOPRIGHT") k.top:SetHeight(2)
  k.hl = t:CreateTexture(nil, "HIGHLIGHT") k.hl:SetAllPoints() k.hl:SetColorTexture(1, 1, 1, 0.08)
  t.pfTab = k
  -- the side lines follow the bottom line's color
  hooksecurefunc(k.edge, "SetColorTexture", function(_, r2, g2, b2, a2) k.l:SetColorTexture(r2, g2, b2, a2) k.r:SetColorTexture(r2, g2, b2, a2) end)
  -- the game's template puts its own art back when the tab is shown or its label changes
  t:HookScript("OnShow", function() for _, rg in ipairs({ t:GetRegions() }) do
    if rg ~= k.bg and rg ~= k.edge and rg ~= k.l and rg ~= k.r and rg ~= k.top and rg ~= k.hl and rg.GetObjectType and rg:GetObjectType() == "Texture" then rg:SetAlpha(0) end
  end end)
end

local function SetSelected(t, on)
  if not t then return end
  if t.pfTab then StyleTab(t, on) return end
  if on then if PanelTemplates_SelectTab then pcall(PanelTemplates_SelectTab, t) end
  else if PanelTemplates_DeselectTab then pcall(PanelTemplates_DeselectTab, t) end end
end

-- the host's background follows the window look of the auction house, when one is switched on
-- the auction house's title keeps one fixed, stock gold whatever the window look says
function AHTab.Title()
  local AH = _G.AuctionHouseFrame
  local fs = AH and ((AH.TitleContainer and AH.TitleContainer.TitleText) or AH.TitleText)
  if not (fs and fs.SetTextColor) then return end
  fs:SetTextColor(1, 0.82, 0.2)
  -- and one fixed name: the game retitles the window for each of its pages, so keep putting ours back
  if not fs.pfTitle then
    fs.pfTitle = true
    hooksecurefunc(fs, "SetText", function(self, t)
      if self.pfSetting or t == "Auction House" then return end
      self.pfSetting = true
      self:SetText("Auction House")
      self:SetTextColor(1, 0.82, 0.2)
      self.pfSetting = nil
    end)
  end
  if fs.GetText and fs:GetText() ~= "Auction House" then fs.pfSetting = true fs:SetText("Auction House") fs.pfSetting = nil end
end

function AHTab.Restyle()
  AHTab.Title()
  for k, t in pairs(tabs or {}) do StyleTab(t, current == k) end
  if not hostBg then return end
  local r, g, b, a = 0.05, 0.05, 0.07, 1
  local L = CP.WinLook
  if L and L.On and L.On("ah") then
    local e = L.Effective("ah")
    -- the window's own background (texture, gradient, color, opacity) is drawn behind this page: let it show through
    if e and e.bgColor then r, g, b, a = e.bgColor[1], e.bgColor[2], e.bgColor[3], 0 end
  end
  hostBg:SetColorTexture(r, g, b, a)
end

-- "Profiteer tabs size": the auction house window is made wider and taller (up to 1.5x) while one of Profiteer's tabs shows,
-- and Profiteer's content is scaled up to fill it. The game's own pages get the stock size back.
local function SizeK()
  local k = tonumber(CP.db and CP.db.settings and CP.db.settings.ahScale) or 1.25
  return math.max(1, math.min(1.5, k))
end
-- how big the buttons, text boxes and lists are inside Profiteer's tabs, relative to the window they fill
local function ContentK()
  local k = tonumber(CP.db and CP.db.settings and CP.db.settings.ahContent) or 0.75
  return math.max(0.5, math.min(1.2, k))
end
local function WantH() return AHTab.origH and (AHTab.origH * (embedded and SizeK() or 1)) end

local UP = 30   -- the window's own (hidden) title strip: pulled up out of the way so there is no empty band at the top

local function Embed()
  local UI = CP.UI
  UI.Create()
  local f = UI.frame
  if not f then return end
  if embedded then return end
  if f:IsShown() then f:Hide() end
  f.docked = false
  f:SetParent(host)
  f:ClearAllPoints()
  f:SetPoint("TOPLEFT", host, "TOPLEFT", 0, 0)
  f:SetFrameStrata(host:GetFrameStrata())
  f:SetFrameLevel(host:GetFrameLevel() + 2)
  f:SetToplevel(false)
  f:SetMovable(false)
  -- shrink to fit if the AH is narrower or shorter than the window; never grow
  -- (the window look's own size setting multiplies on top of this, see LookSetup)
  local function Fit()
    if not embedded then return end
    local hw, hh, fw, fh = host:GetWidth(), host:GetHeight(), f:GetWidth(), f:GetHeight()
    local sc = 1
    local shrink = CP.db.settings.ahShrink ~= false
    local AH = _G.AuctionHouseFrame
    if AH and not AHTab.origH then AHTab.origH = math.max(AH:GetHeight() or 0, 538) end
    if AH and not AHTab.origW then AHTab.origW = AH:GetWidth() end
    local K = SizeK()
    local cs = ContentK()
    local fw0 = CP.UI.baseW or fw   -- the table's own width (the window's frame itself is widened below)
    if K > 1 and fw0 and fw0 > 0 and AH and AHTab.origW then
      -- widen the window itself (not just scale): wide enough for the whole table at K times its size
      local wantW = math.max(AHTab.origW, math.ceil(fw0 * K) + 12)
      local wantH = (AHTab.origH or 538) * K
      pcall(AH.SetWidth, AH, wantW)
      pcall(AH.SetHeight, AH, wantH)
      -- use the room the window really has once the game has laid it out (it settles a moment after the resize),
      -- so the content fills it exactly with no dead space
      local rw, rh = host:GetWidth() or 0, host:GetHeight() or 0
      local settled = rw >= wantW - 40 and rh >= wantH * 0.6
      if settled and not AHTab.centered and not InCombatLockdown() then
        -- the window was widened from its left edge, so it ended up pushed to the right: put it back in the middle of the screen once per opening
        AHTab.centered = true
        local aw, top = AH:GetWidth() or 0, AH:GetTop()
        local es, us = AH:GetEffectiveScale(), UIParent:GetEffectiveScale()
        if aw > 0 and top and es and us and es > 0 then
          local left = (UIParent:GetWidth() * us / es - aw) / 2
          if left < 0 then left = 0 end
          pcall(function() AH:ClearAllPoints() AH:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left * es / us, top * es / us) end)
        end
      end
      if settled then AHTab.refitTries = 0
      else
        AHTab.refitTries = (AHTab.refitTries or 0) + 1
        if AHTab.refitTries <= 6 then CP.After(0.05, AHTab.Refit) end
      end
      hw = settled and rw or (wantW - 8)
      hh = settled and rh or (wantH - 26 - 28)
      sc = math.min(1.6, math.max(1, (hw - 4) / fw0)) * cs
    elseif hw and hh and fw and fh and hw > 50 and hh > 50 and fw > 0 and fh > 0 then
      if shrink then
        sc = math.min(1, (hw - 4) / fw0) * cs
      else sc = math.min(1, (hw - 4) / fw0, (hh - 4) / fh) * cs end
    end
    sc = math.max(0.4, sc)
    -- the content is smaller than the window: give the extra room to the table instead of leaving it empty
    if hw and hw > 50 and CP.UI.SetWidth then CP.UI.SetWidth(math.floor((hw - 4) / sc)) end
    -- no dead space: the auction house window itself is made just tall enough for the tab
    if AH then
      if shrink and fh and fh > 0 then
        if not AHTab.origH then AHTab.origH = math.max(AH:GetHeight() or 0, 538) end
        local need = math.ceil((fh - UP) * sc + 14 + 26 + 28)
        -- same height as the game's own page, so the window never bounces between tabs
        if AHTab.origH then pcall(AH.SetHeight, AH, WantH()) end
      elseif AHTab.origH then pcall(AH.SetHeight, AH, WantH()) end
    end
    -- every tab gets the whole height of the host, so there is no dead space below the content
    if shrink and hh and hh > 50 and CP.UI.SetHeight then CP.UI.SetHeight(math.floor(hh / sc + UP)) end
    f.fitScale = sc
    f:SetScale(sc)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", host, "TOPLEFT", 0, UP / sc)
    if AHTab.PlaceTabs then CP.After(0.1, AHTab.PlaceTabs) end
    if CP.WinLook and CP.WinLook.Apply then CP.WinLook.Apply() end
    if CP.AH and CP.AH.ApplyDividers then CP.AH.ApplyDividers() end
  end
  AHTab.Fit = Fit
  if f.SetBackdropColor then f:SetBackdropColor(0, 0, 0, 0) f:SetBackdropBorderColor(0, 0, 0, 0) end
  if f.bgTex then f.bgTex:Hide() end
  if f.closeBtn then f.closeBtn:Hide() end
  if f.titleFS then f.titleFS:Hide() end
  for _, t in pairs(UI.tabs or {}) do t:Hide() end   -- the AH's bottom tabs do the navigation now
  embedded = true
  Fit()
  f:Show()
  -- the page keeps its own look background (it used to be hidden here, so it only flashed up when you switched tabs)
  CP.After(0.05, function() Fit() end)
end

local function Unembed()
  if not embedded then return end
  embedded = false
  local f = CP.UI.frame
  if not f then return end
  f:Hide()
  f:SetParent(UIParent)
  f.fitScale = nil
  f:SetScale(1)
  if CP.UI.SetHeight then CP.UI.SetHeight(470) end
  f:SetMovable(true)
  f:SetToplevel(true)
  f:SetFrameStrata("HIGH")
  if f.SetBackdropColor then f:SetBackdropColor(1, 1, 1, 1) f:SetBackdropBorderColor(1, 1, 1, 1) end
  if f.bgTex then f.bgTex:Show() end
  if f.closeBtn then f.closeBtn:Show() end
  if f.titleFS then f.titleFS:Show() end
  if CP.UI.LayoutTabs then CP.UI.LayoutTabs() end
  f:ClearAllPoints()
  f:SetPoint("CENTER")
  if CP.WinLook and CP.WinLook.Apply then CP.WinLook.Apply() end
end

local function Mark(key)
  for k, t in pairs(tabs or {}) do SetSelected(t, k == key) end
end

function AHTab.Current() return current end
function AHTab.IsEmbedded() return embedded end
function AHTab.IsReady() return tabs ~= nil and host ~= nil end

function AHTab.Leave()
  if embedded or (host and host:IsShown()) then
    Unembed()
    if host then host:Hide() end
    current = nil
    Mark(nil)
  end
  local AH = _G.AuctionHouseFrame
  if AH and AHTab.origH then pcall(AH.SetHeight, AH, AHTab.origH) end
  if AH and AHTab.origW then pcall(AH.SetWidth, AH, AHTab.origW) end
end

function AHTab.Refit() if embedded and AHTab.Fit then AHTab.Fit() end end

-- open one of Profiteer's tabs inside the AH
function AHTab.Go(key)
  if CP.db.settings.traceTabs then CP:Print("TAB " .. tostring(key) .. " " .. ((debugstack and debugstack(2, 4, 0)) or ""):gsub("\n", " | "):gsub("Interface\\AddOns\\", "")) end   -- (tracing: /run, set traceTabs)
  if not (tabs and host and AuctionHouseFrame and AuctionHouseFrame:IsShown()) then return false end
  key = key or current or "shopping"
  for _, t in ipairs(Blizz()) do SetSelected(t, false) end
  AHTab.Restyle()
  PutAwayGamePages()
  host:Show()
  Embed()
  current = key
  if CP.db and CP.db.settings then CP.db.settings.ahLastTab = key end
  Mark(key)
  CP.UI.SetTab(key)
  if AHTab.PlaceTabs then AHTab.PlaceTabs() CP.After(0.15, AHTab.PlaceTabs) end
  return true
end

-- tint the game's own Browse page with the window look so it matches the rest (its art is grey, so a multiply recolors it)
function AHTab.StyleGame()
  -- the game's Browse page stays as the game draws it; undo any tint an earlier version left behind
  local AH = _G.AuctionHouseFrame
  if not AH then return end
  local function walk(f, depth)
    if not f or depth > 5 then return end
    if f.GetRegions then
      for _, t in ipairs({ f:GetRegions() }) do
        if t.pfTinted and t.SetVertexColor then pcall(t.SetVertexColor, t, 1, 1, 1) t.pfTinted = nil end
      end
    end
    if f.GetChildren then for _, c in ipairs({ f:GetChildren() }) do walk(c, depth + 1) end end
  end
  for _, k in ipairs({ "CategoriesList", "BrowseResultsFrame", "SearchBar" }) do if AH[k] then walk(AH[k], 0) end end
end

-- the game's own Browse page, for searching the auction house the usual way
function AHTab.Game()
  if not (tabs and AuctionHouseFrame and AuctionHouseFrame:IsShown()) then return end
  AHTab.Leave()
  -- the game's own page needs the window's full height (its list and scroll arrows reach the bottom edge)
  -- (never below the game's own 538: a smaller remembered height would cut the list and categories off)
  pcall(AuctionHouseFrame.SetHeight, AuctionHouseFrame, math.max(AHTab.origH or 0, 538))
  local AH = AuctionHouseFrame
  local modes = _G.AuctionHouseFrameDisplayMode
  local done = false
  if AH.SetDisplayMode and modes and modes.Buy then done = pcall(AH.SetDisplayMode, AH, modes.Buy) end
  if not done and _G.AuctionHouseFrameBuyTab then pcall(_G.AuctionHouseFrameBuyTab.Click, _G.AuctionHouseFrameBuyTab) end
  for _, k in ipairs({ "BrowseResultsFrame", "CategoriesList", "SearchBar" }) do
    local f = AH[k]
    if f and f.Show then pcall(f.Show, f) end
  end
  Mark("game")
  AHTab.RelayoutGame()
  AHTab.Title()
  if AHTab.PlaceTabs then CP.After(0.15, AHTab.PlaceTabs) end
  if CP.db and CP.db.settings then CP.db.settings.ahLastTab = "game" end
  if CP.WinLook and CP.WinLook.Apply then CP.WinLook.Apply() end
  CP.After(0.1, function() if CP.WinLook and CP.WinLook.Apply then CP.WinLook.Apply() end AHTab.StyleGame() end)
  CP.After(0.6, function() if CP.WinLook and CP.WinLook.Apply then CP.WinLook.Apply() end AHTab.StyleGame() end)
end

-- one window size for every tab (the game's own page included), so nothing bounces when you switch:
-- the height Profiteer's tabs need, fitted to the width of the auction house
function AHTab.Size()
  local AH = _G.AuctionHouseFrame
  if not (AH and CP.UI and CP.UI.Create) then return end
  if CP.db.settings.ahShrink == false then
    if AHTab.origH then pcall(AH.SetHeight, AH, WantH()) end
    return
  end
  CP.UI.Create()
  local f = CP.UI.frame
  if not f then return end
  local fw, fh = f:GetWidth(), f:GetHeight()
  if not (fw and fh and fw > 0 and fh > 0) then return end
  if not AHTab.origH then AHTab.origH = math.max(AH:GetHeight() or 0, 538) end
  local hw = (AH:GetWidth() or 0) - 8
  local sc = math.min(1, (hw - 4) / fw)
  if AHTab.origH then sc = math.min(sc, math.max(0.4, (AHTab.origH - 26 - 28 - 14) / (fh - UP))) end
  if AHTab.origH then pcall(AH.SetHeight, AH, WantH()) end
end

-- the tab the auction house opens on (Options: "Open the auction house on")
function AHTab.Start()
  AHTab.started = true
  local st = CP.db.settings
  local pick = st.ahStartTab or "game"
  if pick == "last" then pick = st.ahLastTab or "game" end
  if pick ~= "game" and not tabs[pick] then pick = "game" end
  if pick == "game" then AHTab.Game() else AHTab.Go(pick) end
end


function AHTab.Select() return AHTab.Go(current or "shopping") end

-- the game's own page (categories list, results and their scroll arrows) can hang lower than the window's edge:
-- the tabs go below whichever is lowest, so they never cover the up and down arrows
local function PlaceTabs()
  if not tabs then return end
  local AH = _G.AuctionHouseFrame
  local nativeTabs = Blizz()
  local lastNative = nativeTabs[#nativeTabs]
  local right, nativeRight = AH and AH:GetRight(), lastNative and lastNative:GetRight()
  if not (right and nativeRight) then return end
  local gap, inset = 3, 4
  local width = math.floor((right - nativeRight - 6 - inset - gap * (#KEYS - 1)) / #KEYS)
  if width < 1 then return end
  local previous = lastNative
  for i, entry in ipairs(KEYS) do
    local tab = tabs[entry[1]]
    if tab then
      tab:ClearAllPoints()
      tab:SetPoint("TOPLEFT", previous, "TOPRIGHT", i == 1 and 6 or gap, 0)
      tab:SetWidth(width)
      if tab.Text and tab.Text.SetWidth then tab.Text:SetWidth(width - 16) end
      previous = tab
    end
  end
end
AHTab.PlaceTabs = PlaceTabs

local function Create()
  if tabs or not AuctionHouseFrame then return end
  local buy = _G.AuctionHouseFrameBuyTab
  local last = _G.AuctionHouseFrameAuctionsTab
  if not (buy and last) then return end

  host = CreateFrame("Frame", "ProfiteerAHHost", AuctionHouseFrame)
  host:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPLEFT", 4, -26)
  host:SetPoint("BOTTOMRIGHT", AuctionHouseFrame, "BOTTOMRIGHT", -4, 28)
  host:SetFrameLevel((AuctionHouseFrame:GetFrameLevel() or 1) + 400)
  host:EnableMouse(true)
  hostBg = host:CreateTexture(nil, "BACKGROUND")
  hostBg:SetAllPoints()
  host:Hide()
  AHTab.Restyle()

  local made = {}
  local prev
  for i, k in ipairs(KEYS) do
    local ok, t = pcall(CreateFrame, "Button", "AuctionHouseFrameProfiteerTab" .. k[1], AuctionHouseFrame, "AuctionHouseFrameDisplayModeTabTemplate")
    if not ok or not t then ok, t = pcall(CreateFrame, "Button", "AuctionHouseFrameProfiteerTab" .. k[1], AuctionHouseFrame, "PanelTopTabButtonTemplate") end
    if not ok or not t then CP:Print("Could not create the Profiteer tabs in the auction house.") return end
    t:SetText(k[2])
    InitTab(t)
    local tw = (t.Text and t.Text.GetStringWidth and t.Text:GetStringWidth()) or 60
    if t.Text and t.Text.SetWidth then t.Text:SetWidth(tw + 12) if t.Text.SetWordWrap then t.Text:SetWordWrap(false) end end
    local tabW = math.max(112, math.floor(tw * 1.25 + 50))
    t:SetWidth(tabW)
    if t.Text and t.Text.SetWidth then
      if t.Text.GetNumPoints and t.Text:GetNumPoints() > 1 then
        t.Text:ClearAllPoints()
        t.Text:SetPoint("CENTER", t, "CENTER", 0, 0)
      end
      t.Text:SetWidth(tabW - 16)
      t:HookScript("OnShow", function() CP.After(0.1, PlaceTabs) end)
    end
    if i == 1 then
      t:SetPoint("TOPLEFT", last, "TOPRIGHT", 6, 0)
    else
      t:SetPoint("TOPLEFT", prev, "TOPRIGHT", 3, 0)
    end
    t:SetScript("OnClick", function() AHTab.Go(k[1]) end)
    SetSelected(t, false)
    made[k[1]] = t
    prev = t
  end
  tabs = made
  -- right-clicking a bag item in the AH puts it into the game's sell form; if one of our tabs is up, jump to the Sell tab
  -- instead of leaving the item sitting behind our window
  if AuctionHouseFrame.SetPostItem and not AHTab.postHooked then
    AHTab.postHooked = true
    hooksecurefunc(AuctionHouseFrame, "SetPostItem", function()
      if not current then return end
      C_Timer.After(0, function()
        if not current then return end
        pcall(AHTab.Leave)
        local sell = _G.AuctionHouseFrameSellTab
        if sell and sell.Click then pcall(sell.Click, sell) end
        if AHTab.RestoreGamePages then pcall(AHTab.RestoreGamePages) end
      end)
    end)
  end
  CP.After(0.2, PlaceTabs)
  AuctionHouseFrame:HookScript("OnShow", function() AHTab.centered = false CP.After(0.2, PlaceTabs) end)
  AuctionHouseFrame:HookScript("OnSizeChanged", function() CP.After(0.1, PlaceTabs) end)
  for _, bt in ipairs(Blizz()) do
    if bt then
      bt:Show()
      if bt.HookScript then bt:HookScript("OnClick", function() AHTab.Leave() CP.After(0.05, AHTab.RestoreGamePages) end) end
    end
  end
  AuctionHouseFrame:HookScript("OnHide", AHTab.Leave)
  if CP.UI.ahButton then CP.UI.ahButton:Hide() end
  if CP.WinLook then CP.WinLook.Attach("ah", AuctionHouseFrame) end
end

local ev = CreateFrame("Frame")
CP.Register(ev, "AUCTION_HOUSE_SHOW")
ev:SetScript("OnEvent", CP.Safe("ah-tab", function()
  if not CP.db then return end
  if CP.AHSource then
    CP.AHSource.here = CP.AHSource.Current()
    if CP.AHSource.IsCross() then
      CP:Print(("You are at the %s auction house, the other faction's (you are %s). Prices here are separate from your own faction's."):format(CP.AHSource.here, CP.AHSource.Primary()))
    else
      local m = CP.AHSource.Mismatch()
      if m then CP:Print(m) end
    end
  end
  AHTab.started = false
  current = nil   -- every visit starts fresh, on the tab chosen in the options (not wherever the last visit ended)
  AHTab.Size()
  CP.After(0.2, CP.Safe("ah-tab-create", function()
    Create()
    if CP.UI.ahButton then CP.UI.ahButton:Hide() end
    if tabs and not current then AHTab.Start() end
  end))
end))
