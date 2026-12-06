local ADDON, CP = ...
-- Plan tab: pick a craft (click it in the Crafts tab), type how many you want to make, and it works out
-- what to buy (in stacks), what to smelt or craft along the way, and what it costs against your gold.
local H = CP.AH
local P = {}
CP.AHPlan = P

local pane, W = nil, {}
local cur, want = nil, 1

local function Name(id) return CP.ItemName and CP.ItemName(id) or ("item " .. tostring(id)) end
local function StackSize(id)
  local n = GetItemInfo and select(8, GetItemInfo(id))
  return (type(n) == "number" and n > 0) and n or nil
end
local function Stacks(id, qty)
  local ss = StackSize(id)
  if not ss or ss <= 1 then return "" end
  local full, rest = math.floor(qty / ss), qty % ss
  if full == 0 then return "" end
  return ("  |cff888888(%d stack%s of %d%s)|r"):format(full, full == 1 and "" or "s", ss, rest > 0 and (" + " .. rest) or "")
end

-- the nearest amount (in crafts) that leaves nothing over: a recipe that makes 2 is only needed in even numbers, and so on
local function CleanCrafts(g, crafts)
  local S = CP.AHShopping
  local function spareOf(c)
    local ok, plan = pcall(S.MakePlanFor, g, c)
    return ok and type(plan) == "table" and (plan.spare or 0) or nil
  end
  for d = 0, 60 do
    local lower = crafts - d
    if lower >= 1 and spareOf(lower) == 0 then return lower end
    if d > 0 and spareOf(crafts + d) == 0 then return crafts + d end
  end
  return nil
end
P.CleanCrafts = CleanCrafts

local function Render()
  if not (W.out and W.title) then return end
  local g = cur
  if not g then
    W.title:SetText("Plan")
    W.out:SetText("Click a craft in the Crafts tab and it shows up here.\n\nThen type how many you want to make and this works out what to buy (in stacks), what to smelt or craft along the way, and what it all costs.")
    return
  end
  local S = CP.AHShopping
  local yield = g.yield or 1
  local crafts = math.max(1, math.ceil(want / yield))
  W.title:SetText(g.name)
  local ok, plan = pcall(S.MakePlanFor, g, crafts)
  if not ok or type(plan) ~= "table" then W.out:SetText("Couldn't work out a plan for this one.") P.plan = nil return end
  P.plan = plan
  local L = {}
  local outCount = crafts * yield
  if yield > 1 and outCount ~= want then
    -- crafts come in whole numbers: ask for 5 of something made 2 at a time and 6 are made
    L[#L + 1] = ("You want |cffffffff%d|r %s  |cffffd100rounded up to %d|r  |cff888888(%d crafts, each makes %d)|r"):format(want, g.name, outCount, crafts, yield)
  else
    L[#L + 1] = ("You want |cffffffff%d|r %s%s"):format(want, g.name, yield > 1 and ("  |cff888888(%d crafts, each makes %d)|r"):format(crafts, yield) or "")
  end
  L[#L + 1] = ""
  -- what this character already holds is used first, so less is bought; what other characters hold is not counted
  local heldLines, otherLines = {}, {}
  for id, qty in pairs(plan.held or {}) do
    if qty > 0 then heldLines[#heldLines + 1] = ("      |cffffffff%d|r %s"):format(qty, Name(id)) end
  end
  table.sort(heldLines)
  local seenO = {}
  local function NoteOthers(id)
    if seenO[id] then return end
    seenO[id] = true
    local list = S.Others and S.Others(id) or {}
    if #list > 0 then
      local parts = {}
      for _, o in ipairs(list) do parts[#parts + 1] = ("%s %d"):format(o[1], o[2]) end
      otherLines[#otherLines + 1] = ("      %s  |cff888888(%s)|r"):format(Name(id), table.concat(parts, ", "))
    end
  end
  for id in pairs(plan.buys or {}) do NoteOthers(id) end
  table.sort(otherLines)
  if #heldLines > 0 then
    L[#L + 1] = "|cffffd100Using what you already hold (so this much less is bought):|r"
    for _, ln in ipairs(heldLines) do L[#L + 1] = ln end
    L[#L + 1] = ""
  end
  if #otherLines > 0 then
    L[#L + 1] = "|cffffd100Your other characters hold some of what you are buying (not counted; mail it over to buy less):|r"
    for _, ln in ipairs(otherLines) do L[#L + 1] = ln end
    L[#L + 1] = ""
  end
  local buys = {}
  for id, qty in pairs(plan.buys) do buys[#buys + 1] = { id = id, qty = qty } end
  table.sort(buys, function(a, b) return a.qty > b.qty end)
  local n = 0
  if #buys > 0 then
    n = n + 1
    L[#L + 1] = ("|cffffd100%d. Buy at the auction house|r"):format(n)
    for _, b in ipairs(buys) do L[#L + 1] = ("      |cffffffff%d|r %s%s"):format(b.qty, Name(b.id), Stacks(b.id, b.qty)) end
  else
    L[#L + 1] = "Nothing to buy: you already have everything."
  end
  local okU, demand = pcall(S.Usage, { g = g, crafts = crafts })
  if not okU or type(demand) ~= "table" then demand = {} end
  for _, id in ipairs(plan.order) do
    local mp = CP:MakePlan(id)
    local from = {}
    for _, i in ipairs(mp and mp.inputs or {}) do from[#from + 1] = Name(i.id) end
    n = n + 1
    local made = plan.makes[id]
    local yl = math.max(1, (mp and mp.yield) or 1)
    local shown = math.ceil(made / yl - 1e-9) * yl           -- whole crafts: needing 5 of something made 2 at a time makes 6
    L[#L + 1] = ("|cffffd100%d. Make|r |cffffffff%d|r %s  |cff888888from %s|r"):format(n, shown, Name(id), table.concat(from, " and "))
    if shown > made then
      L[#L + 1] = ("      |cffffd100you need %d, but it only comes in %ds, so %d is made:|r |cff888888%d extra|r"):format(made, yl, shown, shown - made)
    end
    local need = math.ceil((demand[id] or plan.makes[id]) - 1e-9)
    if need > made then
      L[#L + 1] = ("      |cff888888you need %d %s in all, and you already have %d%s|r"):format(need, Name(id), need - made, "")
    end
  end
  n = n + 1
  L[#L + 1] = ("|cffffd100%d. Make|r |cffffffff%d|r %s"):format(n, crafts, g.name)
  if yield > 1 and outCount ~= want then
    L[#L + 1] = ("      |cffffd100that gives %d %s, %d more than the %d you asked for (each craft makes %d)|r"):format(outCount, g.name, outCount - want, want, yield)
  end
  local per = {}
  for _, rg in ipairs(g.reagents or {}) do
    local _, _, rid = CP:SlotCost(rg)
    rid = rid or rg.id
    if rid then per[#per + 1] = ("%d %s"):format(rg.count or 1, Name(rid)) end
  end
  if #per > 0 then L[#L + 1] = ("      |cff888888each one uses %s|r"):format(table.concat(per, ", ")) end
  L[#L + 1] = ""
  -- anything left over after all the crafting, and the nearest amount that leaves nothing
  if (plan.spare or 0) > 0 then
    local parts = {}
    for id, n in pairs(plan.left or {}) do if n > 0 then parts[#parts + 1] = ("%d %s"):format(n, Name(id)) end end
    table.sort(parts)
    local clean = CleanCrafts(g, crafts)
    L[#L + 1] = ("|cffffd100Left over:|r %s"):format(table.concat(parts, ", "))
    if clean and clean ~= crafts then
      L[#L + 1] = ("|cffffd100To use everything up, make %d instead.|r"):format(clean * yield)
    end
  end
  local gold = GetMoney and GetMoney() or 0
  local total = math.floor(plan.total or 0)
  local col = total <= gold and "|cff40ff40" or "|cffff6040"
  L[#L + 1] = ("Cost to buy: %s%s|r   You have: %s"):format(col, H.Money(total), H.Money(gold))
  if total > gold then L[#L + 1] = "|cffff6040That is more than you have. Lower the number.|r" end
  -- what you get back, and where buying more stops paying
  local minRoi = (CP.db.settings.minRoi or 0)
  if g.revenue and total > 0 then
    local profit = math.floor(crafts * g.revenue - total)
    local roi = profit / total * 100
    local okR, dd = pcall(CP.BuyDepth, CP, g, math.huge)
    local depth = okR and dd and dd.crafts or 0
    if profit > 0 and roi >= minRoi then
      L[#L + 1] = ("Return if it all sells at today's price: |cff40ff40%s|r  (|cff40ff40%d%%|r back on what you spend)"):format(H.Money(profit), math.floor(roi + 0.5))
    else
      L[#L + 1] = ("Return if it all sells at today's price: |cffff6040%s|r  (|cffff6040%d%%|r)"):format((profit < 0 and "-" or "") .. H.Money(math.abs(profit)), math.floor(roi + 0.5))
    end
    if crafts > depth then
      if depth > 0 then
        L[#L + 1] = ("|cffff6040Buying this many pushes the price up until the return drops below %d%%. Past %d crafts it stops paying; make %d instead.|r"):format(minRoi, depth, depth * yield)
      else
        L[#L + 1] = ("|cffff6040At today's prices this does not return %d%% even for one craft.|r"):format(minRoi)
      end
    end
  end
  W.out:SetText(table.concat(L, "\n"))
end

-- the most you can make with the gold you have, by the cheapest plan (everything you hold is used first)
function P.MaxAffordable(g)
  local S, gold = CP.AHShopping, GetMoney and GetMoney() or 0
  local yield = g.yield or 1
  local okd, d = pcall(CP.BuyDepth, CP, g)
  -- never advise more than the number of crafts that still return what "Only advise buying while each craft returns at least" asks
  local profitable = okd and d and d.crafts or 0
  if profitable < 1 then return yield end
  local cap = math.min(profitable, 5000)
  local function cost(c)
    local ok, plan = pcall(S.MakePlanFor, g, c)
    return ok and type(plan) == "table" and plan.total or nil
  end
  local lo, hi = 0, cap
  while lo < hi do
    local mid = math.ceil((lo + hi) / 2)
    local c = cost(mid)
    if c and c <= gold then lo = mid else hi = mid - 1 end
  end
  -- prefer an amount that leaves no materials over, when one is close
  local best = math.max(1, lo)
  if best > 1 then
    local ok, plan = pcall(S.MakePlanFor, g, best)
    if ok and type(plan) == "table" and (plan.spare or 0) > 0 then
      for d = 1, 60 do
        local c = best - d
        if c < 1 then break end
        local ok2, p2 = pcall(S.MakePlanFor, g, c)
        if ok2 and type(p2) == "table" and (p2.spare or 0) == 0 then best = c break end
      end
    end
  end
  return best * yield
end

function P.Open(g, n)
  cur = g
  if not n then
    local ok, m = pcall(P.MaxAffordable, g)
    n = ok and m or 1
  end
  want = n or want or 1
  if want < 1 then want = 1 end
  if W.qty then W.qty:SetText(tostring(want)) end
  Render()
  return true
end

function P.Build(parent, w, h)
  pane = CreateFrame("Frame", nil, parent)
  pane:SetSize(w, h)
  pane:Hide()
  P.pane = pane
  W.title = H.Text(pane, "GameFontNormalLarge") W.title:SetPoint("TOPLEFT", 4, -2) W.title:SetWidth(w - 20) W.title:SetJustifyH("LEFT")
  local lbl = H.Text(pane, "GameFontNormal") lbl:SetPoint("TOPLEFT", 4, -34) lbl:SetText("How many do you want to make?")
  W.qty = H.Edit(pane, 70, true) W.qty:SetPoint("LEFT", lbl, "RIGHT", 12, 0) W.qty:SetText("1")
  W.qty:SetScript("OnTextChanged", function(self, user)
    if not user then return end
    local v = tonumber(self:GetText())
    if v and v >= 1 then want = math.floor(v) Render() end
  end)
  local function Step(d) return function() want = math.max(1, want + d) W.qty:SetText(tostring(want)) Render() end end
  local b1 = H.Button(pane, "-10", 40, 22) b1:SetPoint("LEFT", W.qty, "RIGHT", 10, 0) b1:SetScript("OnClick", Step(-10))
  local b2 = H.Button(pane, "+10", 40, 22) b2:SetPoint("LEFT", b1, "RIGHT", 4, 0) b2:SetScript("OnClick", Step(10))
  local b3 = H.Button(pane, "+100", 46, 22) b3:SetPoint("LEFT", b2, "RIGHT", 4, 0) b3:SetScript("OnClick", Step(100))
  local shop = H.Button(pane, "Shop for these", 130, 24) shop:SetPoint("LEFT", b3, "RIGHT", 16, 0)
  shop:SetScript("OnClick", function()
    local plan, S = P.plan, CP.AHShopping
    if not (plan and cur and S) then return end
    local entries = {}
    for id, qty in pairs(plan.buys) do entries[#entries + 1] = { id = id, want = qty } end
    table.sort(entries, function(a, b) return a.want > b.want end)
    if #entries == 0 then return end
    S.SetList(entries, "Buying for " .. want .. " " .. cur.name, { g = cur, crafts = plan.crafts, plan = plan })
    if CP.AHTab and CP.AHTab.IsReady and CP.AHTab.IsReady() and CP.AH.IsOpen() then CP.AHTab.Go("shopping") else CP.UI.SetTab("shopping") end
  end)
  local trk = H.Button(pane, "Track this", 100, 24) trk:SetPoint("LEFT", shop, "RIGHT", 8, 0)
  trk:SetScript("OnClick", function()
    if not (cur and CP.Tracker) then return end
    CP.Tracker.Add(cur, want)
    CP.Tracker.Open()
  end)
  local pop = H.Button(pane, "Pop out", 70, 24) pop:SetPoint("LEFT", trk, "RIGHT", 6, 0)
  pop:SetScript("OnClick", function() if CP.Tracker then CP.Tracker.Open() end end)
  W.out = H.Text(pane, "GameFontHighlight") W.out:SetPoint("TOPLEFT", 4, -70) W.out:SetWidth(w - 30) W.out:SetJustifyH("LEFT") W.out:SetJustifyV("TOP")
  Render()
  return pane
end

function P.Resize(w, h)
  if pane then pane:SetSize(w, h) end
  if W.out then W.out:SetWidth(w - 30) end
  if W.title then W.title:SetWidth(w - 20) end
end
