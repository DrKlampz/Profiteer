local ADDON, CP = ...
-- Plan tracker: a small pop-out window that follows what you still need for the crafts you are working toward,
-- across ALL your characters. Add a craft from the Plan tab ("Pop out" / "Track this"); it expands the craft into
-- its intermediates and raw materials, subtracts what every character holds, and shows who has what. It refreshes
-- when your bags change and when you switch characters, so you can craft on one, log another, and keep going.
-- Open it: Shift+right-click the minimap button, or /pf tracker.
local T = {}
CP.Tracker = T

local ROWS, ROWH = 18, 18
local offset = 0
local lines = {}

local function Name(id) return CP.ItemName and CP.ItemName(id) or ("item " .. tostring(id)) end
local function Store()
  local d = CP.db
  if not d then return nil end
  d.tracker = d.tracker or {}
  d.tracker.goals = d.tracker.goals or {}
  return d.tracker
end

-- what one character holds; the character you are playing uses the live count
local function HeldBy(charKey, id)
  if charKey == CP.charKey then return CP:HaveHere(id) end
  return CP:Have(charKey, id)
end
local function ShortChar(k) return CP.ShortName and CP.ShortName(k) or (tostring(k):match("^(.-)%-") or tostring(k)) end
local function Chars()
  local out = {}
  for k in pairs(CP.db.inventory or {}) do out[#out + 1] = k end
  if CP.charKey then
    local found
    for _, k in ipairs(out) do if k == CP.charKey then found = true end end
    if not found then out[#out + 1] = CP.charKey end
  end
  table.sort(out)
  return out
end

------------------------------------------------------------------------
-- goals
------------------------------------------------------------------------
function T.Add(g, want)
  local s = Store()
  if not (s and g and g.id) then return false end
  want = math.max(1, math.floor(tonumber(want) or 1))
  for _, e in ipairs(s.goals) do
    if e.id == g.id then e.want = want return true, e end
  end
  local reagents = {}
  for _, rg in ipairs(g.reagents or {}) do
    reagents[#reagents + 1] = { id = rg.id, ids = rg.ids, count = rg.count or 1 }
  end
  local e = { id = g.id, name = g.name or Name(g.id), yield = g.yield or 1, reagents = reagents, want = want, added = time() }
  s.goals[#s.goals + 1] = e
  return true, e
end

function T.Remove(id)
  local s = Store()
  if not s then return end
  for i, e in ipairs(s.goals) do if e.id == id then table.remove(s.goals, i) break end end
end

function T.ClearDone()
  local s = Store()
  if not s then return end
  local keep = {}
  for _, e in ipairs(s.goals) do
    if not e.done then keep[#keep + 1] = e end
  end
  s.goals = keep
end

------------------------------------------------------------------------
-- working it out
------------------------------------------------------------------------
-- returns { goals = {...}, makes = {id -> n}, makeOrder = {id...}, raw = {id -> {gross, short}}, rawOrder = {id...}, chars = {...} }
function T.Compute()
  local s = Store()
  local res = { goals = {}, makes = {}, makeOrder = {}, raw = {}, rawOrder = {}, chars = Chars() }
  if not s then return res end
  local stock, startHeld = {}, {}
  local function Stock(id)
    if stock[id] == nil then
      local n = 0
      for _, k in ipairs(res.chars) do n = n + HeldBy(k, id) end
      stock[id] = n
      startHeld[id] = n
    end
    return stock[id]
  end
  local function Expand(id, qty, depth)
    local r = res.raw[id]
    local have = Stock(id)
    local use = math.min(have, qty)
    stock[id] = have - use
    local rest = qty - use
    if depth > 0 then
      -- gross demand for materials (before what is held is taken off)
      local gr = res.raw[id]
      if not gr then gr = { gross = 0, short = 0, mid = false } res.raw[id] = gr res.rawOrder[#res.rawOrder + 1] = id end
      gr.gross = gr.gross + qty
    end
    if rest <= 1e-9 then return end
    local plan = depth < 4 and not (CP.db.vendor and CP.db.vendor[id]) and CP:MakePlan(id)
    if plan then
      local yld = math.max(1, plan.yield or 1)
      local n = math.ceil(rest / yld - 1e-9)
      if not res.makes[id] then res.makes[id] = 0 res.makeOrder[#res.makeOrder + 1] = id end
      res.makes[id] = res.makes[id] + n * yld
      res.raw[id].mid = true
      local spare = n * yld - rest
      if spare > 0 then stock[id] = (stock[id] or 0) + spare end
      for _, i in ipairs(plan.inputs) do Expand(i.id, i.count * n, depth + 1) end
    else
      res.raw[id].short = res.raw[id].short + rest
    end
  end
  for _, e in ipairs(s.goals) do
    local have = Stock(e.id)
    local use = math.min(have, e.want)
    stock[e.id] = have - use
    local need = e.want - use
    local row = { goal = e, have = use, want = e.want, need = need, done = need <= 0 }
    e.done = row.done or nil
    res.goals[#res.goals + 1] = row
    if need > 0 then
      local crafts = math.ceil(need / math.max(1, e.yield or 1) - 1e-9)
      for _, rg in ipairs(e.reagents or {}) do
        -- a slot that takes several items: use the one you hold the most of
        local pick, best = rg.id, -1
        for _, id in ipairs(rg.ids or { rg.id }) do
          local n = Stock(id)
          if n > best then pick, best = id, n end
        end
        if pick then Expand(pick, (rg.count or 1) * crafts, 1) end
      end
    end
  end
  res.startHeld = startHeld
  return res
end

-- who can craft an item: { charKey, ... } from the recipes each character has learned
local function Makers()
  local idx = {}
  for charKey, profs in pairs(CP.db.recipes or {}) do
    for _, list in pairs(profs) do
      if type(list) == "table" then
        for _, r in ipairs(list) do
          if r.id then
            idx[r.id] = idx[r.id] or {}
            local t = idx[r.id]
            if t[#t] ~= charKey then t[#t + 1] = charKey end
          end
        end
      end
    end
  end
  return idx
end

local function Elsewhere(res, id)
  local parts = {}
  for _, k in ipairs(res.chars) do
    local n = HeldBy(k, id)
    if n > 0 then
      parts[#parts + 1] = (k == CP.charKey and "|cffffffff" or "|cffbbbbbb") .. ShortChar(k) .. " " .. n .. "|r"
    end
  end
  return table.concat(parts, ", ")
end

local function Build()
  local res = T.Compute()
  T.res = res
  lines = {}
  local s = Store()
  if not s or #s.goals == 0 then
    lines[1] = { kind = "text", text = "Nothing tracked yet." }
    lines[2] = { kind = "text", text = "Open the Plan tab, pick a craft and how many you want, then press \"Track this\"." }
    lines[3] = { kind = "text", text = "It follows what you still need across all your characters, and updates when you switch." }
    return
  end
  lines[#lines + 1] = { kind = "head", text = "Crafts you are working toward", cols = { "Have", "Want" } }
  for _, g in ipairs(res.goals) do
    lines[#lines + 1] = { kind = "goal", id = g.goal.id,
      name = (g.done and "|cff55ff55" or "|cffffffff") .. g.goal.name .. "|r",
      a = tostring(g.have), b = tostring(g.want), where = g.done and "|cff55ff55done|r" or Elsewhere(res, g.goal.id) }
  end
  if #res.makeOrder > 0 then
    local mk = Makers()
    lines[#lines + 1] = { kind = "head", text = "Make these along the way", cols = { "Make", "" } }
    for _, id in ipairs(res.makeOrder) do
      local who = {}
      for _, k in ipairs(mk[id] or {}) do who[#who + 1] = (k == CP.charKey and "|cffffd100" or "|cffbbbbbb") .. ShortChar(k) .. "|r" end
      lines[#lines + 1] = { kind = "row", name = Name(id), a = tostring(res.makes[id]), b = "",
        where = #who > 0 and ("can craft: " .. table.concat(who, ", ")) or "|cff888888nobody known can craft this|r" }
    end
  end
  local any
  for _, id in ipairs(res.rawOrder) do
    local r = res.raw[id]
    if not r.mid then
      if not any then
        lines[#lines + 1] = { kind = "head", text = "Materials", cols = { "Need", "Short" } }
        any = true
      end
      local short = r.short
      lines[#lines + 1] = { kind = "row", id = id, name = Name(id), a = tostring(math.ceil(r.gross - 1e-9)),
        b = short > 0 and ("|cffff6060" .. math.ceil(short - 1e-9) .. "|r") or "|cff55ff550|r",
        where = Elsewhere(res, id) }
    end
  end
  -- characters whose bags have not been seen for a while hold numbers that may be out of date
  local old = {}
  for _, k in ipairs(res.chars) do
    local inv = CP.db.inventory and CP.db.inventory[k]
    if k ~= CP.charKey and inv and inv.time and time() - inv.time > 86400 then
      old[#old + 1] = ShortChar(k) .. " " .. math.floor((time() - inv.time) / 86400) .. "d"
    end
  end
  if #old > 0 then
    lines[#lines + 1] = { kind = "text", text = "|cff888888Bags last seen: " .. table.concat(old, ", ") .. ". Log in to refresh them.|r" }
  end
end

------------------------------------------------------------------------
-- window
------------------------------------------------------------------------
local function Draw()
  local f = T.frame
  if not f then return end
  local maxOff = math.max(0, #lines - ROWS)
  if offset > maxOff then offset = maxOff end
  if offset < 0 then offset = 0 end
  f.who:SetText("Playing: |cffffffff" .. (CP.charKey and ShortChar(CP.charKey) or "?") .. "|r")
  for i = 1, ROWS do
    local row, ln = f.rows[i], lines[offset + i]
    if ln then
      row:Show()
      row.x:Hide()
      row.name:SetText("") row.a:SetText("") row.b:SetText("") row.where:SetText("")
      if ln.kind == "text" then
        row.name:SetText(ln.text)
        row.name:SetWidth(520)
      elseif ln.kind == "head" then
        row.name:SetWidth(200)
        row.name:SetText("|cffffd100" .. ln.text .. "|r")
        row.a:SetText("|cffffd100" .. (ln.cols[1] or "") .. "|r")
        row.b:SetText("|cffffd100" .. (ln.cols[2] or "") .. "|r")
      else
        row.name:SetWidth(200)
        row.name:SetText(ln.name or "")
        row.a:SetText(ln.a or "")
        row.b:SetText(ln.b or "")
        row.where:SetText(ln.where or "")
        if ln.kind == "goal" then
          row.x:Show()
          row.x.id = ln.id
        end
      end
    else
      row:Hide()
    end
  end
end

function T.Refresh()
  if not (CP.db and CP.charKey) then return end
  local ok, err = pcall(Build)
  if not ok then
    lines = { { kind = "text", text = "Tracker error: " .. tostring(err) } }
    if CP.RecordError then CP.RecordError("tracker", err) end
  end
  Draw()
end

local function Create()
  local f = CreateFrame("Frame", "ProfiteerTrackerFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  T.frame = f
  if CP.WinLook then CP.WinLook.Attach("tracker", f) end
  f:SetSize(580, 440)
  f:SetPoint("CENTER", 260, 0)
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
  f.bgTex = bg    -- the shared look hides this plain panel when it dresses the window
  f:EnableMouse(true)
  f:SetMovable(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  table.insert(UISpecialFrames, "ProfiteerTrackerFrame")

  local title = f:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
  title:SetPoint("TOP", 0, -16)
  title:SetText("Plan tracker")
  f.title = title
  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -6, -6)
  f.closeBtn = close

  f.who = f:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  f.who:SetPoint("TOPLEFT", 24, -44)

  local clear = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  clear:SetSize(110, 20)
  clear:SetPoint("TOPRIGHT", -40, -40)
  clear:SetText("Clear finished")
  clear:SetScript("OnClick", function() T.ClearDone() T.Refresh() end)

  f.rows = {}
  for i = 1, ROWS do
    local row = CreateFrame("Frame", nil, f)
    row:SetSize(540, ROWH)
    row:SetPoint("TOPLEFT", 22, -64 - (i - 1) * ROWH)
    row.name = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", 0, 0) row.name:SetWidth(200) row.name:SetJustifyH("LEFT")
    row.a = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    row.a:SetPoint("LEFT", 204, 0) row.a:SetWidth(44) row.a:SetJustifyH("RIGHT")
    row.b = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    row.b:SetPoint("LEFT", 252, 0) row.b:SetWidth(44) row.b:SetJustifyH("RIGHT")
    row.where = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    row.where:SetPoint("LEFT", 306, 0) row.where:SetWidth(210) row.where:SetJustifyH("LEFT")
    local x = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    x:SetSize(18, 16) x:SetPoint("RIGHT", 4, 0) x:SetText("x")
    x:SetScript("OnClick", function(self) T.Remove(self.id) T.Refresh() end)
    x:Hide()
    row.x = x
    f.rows[i] = row
  end
  f:EnableMouseWheel(true)
  f:SetScript("OnMouseWheel", function(_, d) offset = offset - d * 3 Draw() end)
  f.note = f:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  f.note:SetPoint("BOTTOMLEFT", 24, 16)
  f.note:SetWidth(530) f.note:SetJustifyH("LEFT")
  f.note:SetText("|cff888888Counts are bags and bank, all characters. Scroll for more. Updates when your bags change or you switch character.|r")
  f:HookScript("OnShow", T.Refresh)
end

function T.Toggle()
  if not T.frame then Create() end
  if T.frame:IsShown() then T.frame:Hide() else T.frame:Show() end
end

function T.Open()
  if not T.frame then Create() end
  T.frame:Show()
  T.Refresh()
end

------------------------------------------------------------------------
-- keep it current
------------------------------------------------------------------------
local pending
local function Soon(delay)
  if pending or not (T.frame and T.frame:IsShown()) then return end
  pending = true
  CP.After(delay, function() pending = false T.Refresh() end)
end
local ev = CreateFrame("Frame")
for _, e in ipairs({ "BAG_UPDATE_DELAYED", "BANKFRAME_CLOSED", "MAIL_INBOX_UPDATE", "PLAYER_ENTERING_WORLD" }) do CP.Register(ev, e) end
ev:SetScript("OnEvent", function(_, event)
  Soon(event == "PLAYER_ENTERING_WORLD" and 4 or 1.6)
end)
