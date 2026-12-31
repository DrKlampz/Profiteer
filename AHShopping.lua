local ADDON, CP = ...
-- Shopping pane: a list of items to buy (usually the materials for a craft), live AH results for the
-- selected one, and a two-click buy (the game needs a click to start and a click to confirm).
local H = CP.AH
local S = {}
CP.AHShopping = S

local MAXROWS = 40
local list = {}            -- { { id=, want= } }
local sel = 1
local pane
local state = { results = {}, kind = nil, pending = false }
local W = {}

local function Name(id) return CP.ItemName and CP.ItemName(id) or ("item " .. tostring(id)) end
local function Have(id)
  -- what this character holds; other characters' items are not counted (they are not here until mailed over)
  return CP:HaveHere(id)
end

-- what the other characters hold of an item: { {name, count}, ... }
local function Others(id)
  local list = {}
  if CP.db and CP.db.inventory then
    for key in pairs(CP.db.inventory) do
      if key ~= CP.charKey then
        local c = CP:Have(key, id)
        if c and c > 0 then list[#list + 1] = { (tostring(key):match("^(.-)%-") or tostring(key)), c } end
      end
    end
  end
  table.sort(list, function(x, y) return x[1] < y[1] end)
  return list
end
S.Others = Others
local function Need(e)
  -- when the list comes with a plan, the amount to buy is the plan's (what it works out after crafting the cheapest way);
  -- the other rows are alternatives and show what is still missing
  local plan = S.context and type(S.context.plan) == "table" and S.context.plan
  if plan and plan.buys and not e.hdr and plan.buys[e.id] then return plan.buys[e.id] end
  return math.max(0, (e.want or 1) - Have(e.id))
end

local function SetStatus(t) if W.status then W.status:SetText(t or "") end end

------------------------------------------------------------------------
-- search
------------------------------------------------------------------------
local function Cancel()
  if state.buying and C_AuctionHouse and C_AuctionHouse.CancelCommoditiesPurchase then pcall(C_AuctionHouse.CancelCommoditiesPurchase) end
  state.buying, state.confirm, state.total = nil, nil, nil
end

local function Draw() if S.Draw then S.Draw() end end

function S.Search()
  local e = list[sel]
  Cancel()
  state.results, state.kind = {}, nil
  Draw()
  if not e then return end
  if W.qty and not e.hdr then W.qty:SetText(tostring(Need(e) > 0 and Need(e) or (e.want or 1))) end
  if not (C_AuctionHouse and H.IsOpen()) then SetStatus("Open the auction house to search.") return end
  if not H.Ready() then state.pending = true SetStatus("Waiting for the auction house...") return end
  state.pending = false
  state.searchId = e.id
  SetStatus("Searching for " .. Name(e.id) .. "...")
  local key = C_AuctionHouse.MakeItemKey(e.id)
  local sorts = { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } }
  local ok, err = pcall(C_AuctionHouse.SendSearchQuery, key, sorts, true)
  if not ok then CP.RecordError("shopping search", err) SetStatus("The search failed. See /pf errors.") end
end

local function ReadCommodity(id)
  local out = {}
  local n = C_AuctionHouse.GetNumCommoditySearchResults(id) or 0
  for i = 1, n do
    local r = C_AuctionHouse.GetCommoditySearchResultInfo(id, i)
    if r then out[#out + 1] = { price = r.unitPrice, qty = r.quantity, mine = (r.numOwnerItems or 0) > 0 } end
  end
  return out
end

local function ReadItems(key)
  local out = {}
  local n = C_AuctionHouse.GetNumItemSearchResults(key) or 0
  for i = 1, n do
    local r = C_AuctionHouse.GetItemSearchResultInfo(key, i)
    if r and r.buyoutAmount then
      out[#out + 1] = { price = r.buyoutAmount, qty = r.quantity or 1, auctionID = r.auctionID, link = r.itemLink, mine = r.containsOwnerItem }
    end
  end
  return out
end

------------------------------------------------------------------------
-- the list
------------------------------------------------------------------------
function S.SetList(entries, title, ctx)
  S.context = ctx
  list = {}
  sel = 0
  for _, e in ipairs(entries) do
    list[#list + 1] = { id = e.id, want = e.want, hdr = e.hdr, lvl = e.lvl, cost = e.cost, sub = e.sub, max = e.max }
    if sel == 0 and not e.hdr then sel = #list end
  end
  if sel == 0 then sel = 1 end
  S.title = title
  if W.list then W.list.offset = 0 end
  Draw()
  if H.IsOpen() then S.Search() end
end

-- Where each material goes for the craft on screen: how much of an ore is smelted into the bars the bolts need,
-- how much into the bars the craft uses directly, and so on. Things you already have are used first.
local function Usage(ctx)
  ctx = ctx or S.context
  if not (ctx and ctx.g and ctx.g.reagents) then return nil end
  -- sources[id] = ordered { {label =, amt =} }: how much of `id` each part of the craft needs, where a part is one of the
  -- craft's own materials (the bars it uses directly, the bolts, and so on)
  local sources, demand, order, seen = {}, {}, {}, {}
  local function Add(id, label, amt)
    if amt <= 1e-9 then return end
    demand[id] = (demand[id] or 0) + amt
    local list = sources[id]
    if not list then list = {} sources[id] = list end
    for _, x in ipairs(list) do if x.label == label then x.amt = x.amt + amt return end end
    if label == id then table.insert(list, 1, { label = label, amt = amt }) else list[#list + 1] = { label = label, amt = amt } end
  end
  local function Visit(id)
    if seen[id] then return end
    seen[id] = true
    local plan = CP:MakePlan(id)
    if plan then for _, i in ipairs(plan.inputs) do Visit(i.id) end end
    order[#order + 1] = id
  end
  for _, rg in ipairs(ctx.g.reagents) do
    local _, src, id = CP:SlotCost(rg)
    id = id or rg.id
    if id and src ~= "vendor" then
      Add(id, id, (rg.count or 1) * ctx.crafts)
      Visit(id)
    end
  end
  local shown = {}
  for k = #order, 1, -1 do
    local id = order[k]
    shown[id] = {}
    for _, x in ipairs(sources[id] or {}) do shown[id][#shown[id] + 1] = { label = x.label, amt = x.amt } end
    local plan = demand[id] and CP:MakePlan(id)
    if plan then
      -- what you already hold covers the direct use first, then the rest
      local stock = Have(id)
      for _, x in ipairs(sources[id]) do
        local cover = math.min(stock, x.amt)
        stock = stock - cover
        local remaining = x.amt - cover
        if remaining > 1e-9 then
          for _, i in ipairs(plan.inputs) do Add(i.id, x.label, i.count * remaining / (plan.yield or 1)) end
        end
      end
    end
  end
  return demand, shown
end

S.Usage = Usage
S.Have = Have

local function UsageText(e)
  local demand, shown = Usage()
  if not (demand and shown and shown[e.id]) then return "" end
  local list = shown[e.id]
  if #list < 2 then return "" end                    -- one use: nothing to split
  local lines = { "|cffffd100Where the " .. Name(e.id) .. " goes|r" }
  for _, x in ipairs(list) do
    local amt = math.ceil(x.amt - 1e-9)
    if x.label == e.id then
      lines[#lines + 1] = ("  |cffffffff%d|r used in the craft itself"):format(amt)
    else
      lines[#lines + 1] = ("  |cffffffff%d|r to make %s"):format(amt, Name(x.label))
    end
  end
  local total = math.ceil(demand[e.id] - 1e-9)
  local have = Have(e.id)
  lines[#lines + 1] = ("  Total |cffffffff%d|r, you have |cffffffff%d|r, buy |cff40ff40%d|r"):format(total, have, math.max(0, total - have))
  return table.concat(lines, "\n")
end

function S.Add(id, want)
  for _, e in ipairs(list) do if e.id == id then e.want = (e.want or 0) + (want or 1) Draw() return end end
  list[#list + 1] = { id = id, want = want or 1 }
  sel = #list
  Draw()
  S.Search()
end

-- The cheapest way to cover the whole craft: for each material that can be made, whether buying it or buying what it is
-- made from costs less, with what you already hold used first. The list shows both ways; this says which one adds up.
local function LadderCost(id, qty)
  if qty <= 0 then return 0 end
  local ladder = CP:Ladder(id)
  if not ladder then
    local c = CP:DirectCost(id)
    return c and c * qty or nil
  end
  -- commodities are bought by the exact amount (the buy button asks for a quantity), so walk up the price ladder unit by unit
  local total, left, last = 0, qty, 0
  for _, step in ipairs(ladder) do
    if left <= 0 then break end
    local take = math.min(left, step[2])
    total = total + take * step[1]
    left = left - take
    last = step[1]
  end
  if left > 0 then total = total + left * last end        -- past what is listed: assume the last price
  return total, qty
end

local function CopyTable(t) local o = {} for k, v in pairs(t) do o[k] = v end return o end

-- how many tries the "buy some, make some" search may spend in one plan (it nests, so it is capped)
local splitBudget = 0

local function Eval(id, qty, stock, out, depth)
  local have = stock[id]
  if have == nil then have = Have(id) end
  local use = math.min(have, qty)
  if use > 0 and out.held then out.held[id] = (out.held[id] or 0) + use end
  stock[id] = have - use
  qty = qty - use
  if qty <= 1e-9 then return 0 end
  local vendor = CP.db.vendor[id]
  if vendor then
    -- a vendor sells it, but the auction house may be cheaper for this many: then it is bought there
    local ahC = CP:Ladder(id) and LadderCost(id, math.ceil(qty - 1e-9))
    if not (ahC and ahC < vendor * qty) then out.vendor = out.vendor + vendor * qty return vendor * qty end
  end
  local plan = depth < 4 and CP:MakePlan(id)
  local need = math.ceil(qty - 1e-9)
  local buyC, units = LadderCost(id, need)
  local mixedBuy = 0                      -- how many of the item are bought (the rest are made) when the cheapest mix is chosen
  if plan then
    local yld = math.max(1, plan.yield or 1)
    -- make m of the item from its materials, on copies of the state. Crafts come in whole numbers: a recipe that makes 2
    -- and is needed 5 times is made 3 times (6 come out, 1 is left).
    local function Attempt(m)
      local order2 = {}
      for k, v in ipairs(out.order) do order2[k] = v end
      local stock2 = CopyTable(stock)
      local out2 = { buys = CopyTable(out.buys), vendor = out.vendor, makes = CopyTable(out.makes), order = order2, left = CopyTable(out.left), held = CopyTable(out.held or {}) }
      local nCrafts = math.ceil(m / yld - 1e-9)
      local mk = 0
      for _, i in ipairs(plan.inputs) do mk = mk + Eval(i.id, i.count * nCrafts, stock2, out2, depth + 1) end
      return mk, stock2, out2, nCrafts * yld - m
    end
    local mkAll, stockAll, outAll, spareAll = Attempt(need)
    local bestK, bestCost = 0, mkAll                  -- k = how many are bought; need - k are made
    if buyC and buyC < bestCost then bestK, bestCost = need, buyC end
    -- Buying part and making part: when the auction prices differ, buying some of the item and making the rest from its
    -- materials can cost less than either way alone (the ladders rise as you buy more of anything).
    if buyC and need >= 2 and splitBudget > 0 then
      local tried, cands = {}, {}
      local function Try(k)
        k = math.max(0, math.min(need, math.floor(k + 0.5)))
        if tried[k] or splitBudget <= 0 then return end
        tried[k] = true
        local c
        if k == 0 then c = mkAll
        elseif k == need then c = buyC
        else
          splitBudget = splitBudget - 1
          local mk = Attempt(need - k)
          c = (LadderCost(id, k) or 0) + mk
        end
        if c < bestCost - 1e-6 then bestK, bestCost = k, c end
        return c
      end
      local ladder = CP:Ladder(id)
      if ladder then
        local cum = 0
        for _, step in ipairs(ladder) do cum = cum + step[2] if cum >= need then break end cands[#cands + 1] = cum end
      end
      for i = 1, 11 do cands[#cands + 1] = need * i / 12 end
      table.sort(cands)
      for _, k in ipairs(cands) do Try(k) end
      -- narrow in around the best one
      local step = math.max(1, need / 12)
      for _ = 1, 8 do
        step = math.max(1, step / 2)
        Try(bestK - step) Try(bestK + step)
        if step <= 1 then break end
      end
    end
    if bestK < need then
      -- make need - bestK of it (all of it when bestK is 0), buy bestK
      local m = need - bestK
      local mk, stock2, out2, spare = mkAll, stockAll, outAll, spareAll
      if m ~= need then mk, stock2, out2, spare = Attempt(m) end
      for k, v in pairs(stock2) do stock[k] = v end
      out.buys, out.vendor, out.makes, out.order = out2.buys, out2.vendor, out2.makes, out2.order
      out.left = out2.left
      out.held = out2.held
      if not out.makes[id] then out.order[#out.order + 1] = id end
      out.makes[id] = (out.makes[id] or 0) + m
      if spare > 0 then
        out.left[id] = (out.left[id] or 0) + spare
        stock[id] = (stock[id] or 0) + spare       -- the spare ones can cover the next need for this item
      end
      if bestK == 0 then return mk end
      out.buys[id] = (out.buys[id] or 0) + bestK
      return mk + (LadderCost(id, bestK) or 0)
    end
  end
  if buyC then
    local bought = math.max(units or 0, need)
    out.buys[id] = (out.buys[id] or 0) + bought
    local extra = bought - need
    if extra > 0 then                               -- a whole listing was bought: the rest is left over
      out.left[id] = (out.left[id] or 0) + extra
      stock[id] = (stock[id] or 0) + extra
    end
    return buyC
  end
  return 0
end

S.LadderCost = LadderCost

function S.MakePlanFor(g, crafts)
  splitBudget = 300
  local stock, out = {}, { buys = {}, vendor = 0, makes = {}, order = {}, left = {}, held = {} }
  for _, rg in ipairs(g.reagents or {}) do
    local _, _, id = CP:SlotCost(rg)
    id = id or rg.id
    if id then Eval(id, (rg.count or 1) * crafts, stock, out, 0) end
  end
  -- the real price: everything bought of one item is one walk up its price ladder
  local total = out.vendor
  for id, qty in pairs(out.buys) do total = total + (LadderCost(id, qty) or 0) end
  local spare = 0
  for _, n in pairs(out.left) do spare = spare + n end
  return { buys = out.buys, total = total, crafts = crafts, makes = out.makes, order = out.order, left = out.left, held = out.held, spare = spare, g = g }
end

function S.StepsText(plan)
  local lines = { "|cffffd100What to do|r" }
  local n = 0
  local buys = {}
  for id, qty in pairs(plan.buys) do buys[#buys + 1] = { id = id, qty = qty } end
  table.sort(buys, function(a, b) return a.qty > b.qty end)
  if #buys > 0 then
    local parts = {}
    for _, b in ipairs(buys) do parts[#parts + 1] = ("|cffffffff%d|r %s"):format(b.qty, Name(b.id)) end
    n = n + 1
    lines[#lines + 1] = ("%d. Buy %s"):format(n, table.concat(parts, ", "))
  end
  for _, id in ipairs(plan.order) do
    local mp = CP:MakePlan(id)
    local from = {}
    for _, i in ipairs(mp and mp.inputs or {}) do from[#from + 1] = Name(i.id) end
    n = n + 1
    lines[#lines + 1] = ("%d. Make |cffffffff%d|r %s  |cff888888from %s|r"):format(n, plan.makes[id], Name(id), table.concat(from, " and "))
  end
  n = n + 1
  lines[#lines + 1] = ("%d. Make |cffffffff%d|r %s"):format(n, plan.crafts, plan.g and plan.g.name or "the craft")
  -- what is not being bought, and why
  local skip = {}
  for id in pairs(plan.makes) do
    local on = Have(id)
    if on > 0 then skip[#skip + 1] = ("your %d %s are used first"):format(on, Name(id)) end
  end
  if #skip > 0 then lines[#lines + 1] = "|cff888888Note: " .. table.concat(skip, "; ") .. ".|r" end
  return table.concat(lines, "\n")
end

-- The most one unit of each material can cost before the craft loses money: what the crafted item sells for after the
-- auction house cut (g.revenue already has it taken off), minus what the other materials cost, shared out over how many
-- of this material the craft uses. A material that is itself made from raw materials passes its ceiling down to them.
local function Ceilings(g)
  local out = {}
  if not (g and g.revenue and g.reagents) then return out end
  local unit = {}
  for i, rg in ipairs(g.reagents) do
    local c, src, id = CP:SlotCost(rg)
    if not c then return out end
    unit[i] = { c = c, id = id or rg.id, count = rg.count or 1, made = src == "made" }
  end
  for i, u in ipairs(unit) do
    local others = 0
    for j, o in ipairs(unit) do if j ~= i then others = others + o.c * o.count end end
    local ceil = (g.revenue - others) / u.count
    if ceil > 0 then
      out[u.id] = math.floor(ceil)
      if u.made then
        local raws = CP:RawMaterials(u.id)
        for _, raw in ipairs(raws) do
          local rest = 0
          for _, o in ipairs(raws) do
            if o ~= raw then local oc = CP:ReagentCost(o.id) rest = rest + (oc or 0) * o.count end
          end
          local rc = (ceil - rest) / raw.count
          if rc > 0 then out[raw.id] = math.floor(rc) end
        end
      end
    else
      out[u.id] = 0           -- the other materials alone already cost more than the craft sells for
    end
  end
  return out
end

local function MatsOf(g)
  -- what to buy for a craft: the AH materials, as many crafts as the gold allows
  local out = {}
  local d = CP:BuyDepth(g)
  if d and d.crafts and d.crafts > 0 then
    local seenId = {}
    for _, sl in ipairs(d.mats) do
      if not sl.flat and sl.units > 0 then
        local prev = seenId[sl.id]
        if prev then
          if prev.want < sl.units then prev.want = sl.units end   -- the same item twice is one row, not two
        else
          local e = { id = sl.id, want = sl.units }
          out[#out + 1] = e
          seenId[sl.id] = e
        end
      end
    end
  else
    for _, rg in ipairs(g.reagents or {}) do
      local _, src, id = CP:SlotCost(rg)
      id = id or rg.id
      if src ~= "vendor" and id then out[#out + 1] = { id = id, want = rg.count } end
    end
  end
  -- Any material that can itself be crafted (a bar from ore, a bolt from cloth, anything a character has captured)
  -- is listed both ways, the made item and its raw materials, so you can buy whichever is cheaper.
  local crafts = (d and d.crafts and d.crafts > 0) and d.crafts or 1
  local have = {}
  for _, e in ipairs(out) do have[e.id] = e end
  local function Put(id, want, parent)
    if not id or want <= 0 then return end
    if have[id] then
      if have[id].want < want then have[id].want = want end
    else
      local e = { id = id, want = want, sub = parent }
      out[#out + 1] = e
      have[id] = e
    end
  end
  CP:IndexMakers()
  for _, rg in ipairs(g.reagents or {}) do
    local _, src, id = CP:SlotCost(rg)
    id = id or rg.id
    if src ~= "vendor" and id and CP:MakePlan(id) then
      local need = (rg.count or 1) * crafts
      Put(id, need)
      for _, raw in ipairs(CP:RawMaterials(id)) do
        if not CP:VendorBest(raw.id) then Put(raw.id, math.ceil(raw.count * (rg.count or 1) * crafts), id) end
      end
    end
  end
  -- the same material needed by several parts of the craft (ore for the bars and for the bolts) adds up: take each
  -- row's amount from the full breakdown, with what you already hold used first
  local ok, demand = pcall(Usage, { g = g, crafts = crafts })
  if ok and demand then
    for _, e in ipairs(out) do
      if demand[e.id] then e.want = math.max(1, math.ceil(demand[e.id] - 1e-9)) end
    end
  end
  local ceil = Ceilings(g)
  for _, e in ipairs(out) do e.max = ceil[e.id] end
  return out, d
end

function S.ForCraft(g)
  local mats, d = MatsOf(g)
  if #mats == 0 then CP:Print("Nothing to buy at the auction house for " .. g.name .. " (vendor items or no price data).") return false end
  S.SetList(mats, "Materials for " .. g.name .. (d and d.crafts and d.crafts > 0 and (" (" .. d.crafts .. " crafts)") or ""),
    { g = g, crafts = (d and d.crafts and d.crafts > 0) and d.crafts or 1,
      plan = select(2, pcall(S.MakePlanFor, g, (d and d.crafts and d.crafts > 0) and d.crafts or 1)) })
  return true
end

function S.ForOutput(g)
  S.SetList({ { id = g.id, want = 1 } }, g.name)
  return true
end

function S.ForList(results, label)
  -- each end product gets its own heading with its own materials underneath
  local entries, items = {}, 0
  -- one shared budget: what's in your pocket has to cover every craft listed, best sellers first
  local budget, skipped = GetMoney and GetMoney() or nil, 0
  for gi, g in ipairs(results) do
    -- each craft gets an even share of what's left, so one cheap item can't swallow the whole budget
    local d
    if budget then
      d = CP:BuyDepth(g, budget / math.max(1, #results - (gi - 1)))
      if not (d and d.crafts > 0) then d = CP:BuyDepth(g, budget, 1) end
    else
      d = CP:BuyDepth(g)
    end
    local crafts = d and d.crafts or 0
    if budget and crafts < 1 then skipped = skipped + 1 end
    if crafts < 1 and not budget then crafts = 1 end
    if budget and d and crafts > 0 then budget = budget - d.cost end
    local rows = {}
    local ceil = Ceilings(g)
    CP:IndexMakers()
    for _, rg in ipairs(crafts > 0 and g.reagents or {}) do
      local _, src, id = CP:SlotCost(rg)
      id = id or rg.id
      if src ~= "vendor" and id then
        local need = (rg.count or 1) * crafts
        rows[#rows + 1] = { id = id, want = need, max = ceil[id] }
        if CP:MakePlan(id) then
          for _, raw in ipairs(CP:RawMaterials(id)) do
            if not CP:VendorBest(raw.id) then
              rows[#rows + 1] = { id = raw.id, want = math.ceil(raw.count * need - 1e-9), lvl = 1, max = ceil[raw.id] }
            end
          end
        end
      end
    end
    if #rows > 0 then
      local k = d and d.crafts and d.crafts > 0 and ("  x" .. d.crafts) or ""
      entries[#entries + 1] = { hdr = (g.name or "?") .. k, cost = d and d.cost or nil }
      for _, r in ipairs(rows) do entries[#entries + 1] = r items = items + 1 end
    end
  end
  if skipped > 0 then CP:Print(skipped .. " craft(s) left out: not enough gold left for even one.") end
  if items == 0 then entries = {} end
  if #entries == 0 then CP:Print("Nothing to buy for " .. label .. ".") return false end
  S.SetList(entries, "Materials for " .. label)
  return true
end

------------------------------------------------------------------------
-- buying
------------------------------------------------------------------------
local function WantQty()
  local n = tonumber(W.qty and W.qty:GetText()) or 0
  return math.max(0, math.floor(n))
end

local function BuyClick()
  local e = list[sel]
  if not e then return end
  if state.kind == "commodity" then
    local n = WantQty()
    if n <= 0 then SetStatus("Enter how many to buy.") return end
    if state.confirm and state.buying and state.buying.n == n then
      local ok, err = pcall(C_AuctionHouse.ConfirmCommoditiesPurchase, e.id, n)
      if not ok then CP.RecordError("confirm purchase", err) end
      state.confirm = false
      SetStatus("Buying...")
      Draw()
      -- no answer from the server: don't sit on "Buying..." forever
      local who = e.id
      CP.After(8, function()
        if state.buying and state.buying.id == who and not state.confirm then
          SetStatus("No answer from the auction house. Click Refresh and check your bags.")
          Cancel()
          Draw()
        end
      end)
    else
      -- warn once when the units about to be bought cost more than the craft can afford
      if e.max and not e.hdr then
        local left, over, worst = n, 0, 0
        for _, x in ipairs(state.results or {}) do
          if left <= 0 then break end
          local take = math.min(left, x.qty)
          if x.price > e.max then over = over + take if x.price > worst then worst = x.price end end
          left = left - take
        end
        local key = e.id .. ":" .. n
        if over > 0 and state.warned ~= key then
          state.warned = key
          local msg = ("%d of these %d cost more than your max of %s each (up to %s). Above that this craft loses money. Click Buy again to go ahead."):format(over, n, H.Money(e.max), H.Money(worst))
          SetStatus("|cffff6040" .. msg .. "|r")
          CP:Print(Name(e.id) .. ": " .. msg)
          return
        end
      end
      Cancel()
      local ok, err = pcall(C_AuctionHouse.StartCommoditiesPurchase, e.id, n)
      if not ok then CP.RecordError("start purchase", err) SetStatus("Could not start the purchase.") return end
      state.buying = { id = e.id, n = n }
      SetStatus("Getting the price...")
    end
  elseif state.kind == "item" then
    local r = state.results[state.pick or 1]
    if not r then SetStatus("Pick a listing first.") return end
    if e.max and not e.hdr and r.price > e.max then
      local key = "item:" .. tostring(r.auctionID)
      if state.warned ~= key then
        state.warned = key
        local msg = ("This listing costs %s, over your max of %s. Above that this craft loses money. Click again to buy it anyway."):format(H.Money(r.price), H.Money(e.max))
        SetStatus("|cffff6040" .. msg .. "|r")
        CP:Print(Name(e.id) .. ": " .. msg)
        return
      end
    end
    local ok, err = pcall(C_AuctionHouse.PlaceBid, r.auctionID, r.price)
    if not ok then CP.RecordError("buyout", err) SetStatus("Could not buy that listing.") return end
    SetStatus("Buying...")
    CP.After(1.0, function() S.Search() end)
  else
    SetStatus("Nothing to buy yet.")
  end
end

------------------------------------------------------------------------
-- drawing
------------------------------------------------------------------------
local GOLD = { 1, 0.82, 0 }
local function Accent()
  local L = CP.WinLook
  if L and L.On and L.On("main") then local e = L.Effective("main") if e and e.edgeColor then return e.edgeColor end end
  return { 0.85, 0.65, 0.2 }
end

local function QualityColor(id)
  local q
  if C_Item and C_Item.GetItemQualityByID then local ok, v = pcall(C_Item.GetItemQualityByID, id) if ok then q = v end end
  if not q and GetItemInfo then q = select(3, GetItemInfo(id)) end
  local c = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
  if c then return c.r, c.g, c.b end
  return 1, 1, 1
end

local function Panel(parent, w, h)
  local f = CreateFrame("Frame", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  f:SetSize(w, h)
  if f.SetBackdrop then
    f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    f:SetBackdropColor(0.02, 0.02, 0.04, 0.55)
    local a = Accent()
    f:SetBackdropBorderColor(a[1], a[2], a[3], 0.55)
  end
  return f
end

function S.Draw()
  if not pane then return end
  local e = list[sel]
  local acc = Accent()
  W.accentLine:SetColorTexture(acc[1], acc[2], acc[3], 0.9)
  W.lp:SetBackdropBorderColor(acc[1], acc[2], acc[3], 0.55)
  W.rp:SetBackdropBorderColor(acc[1], acc[2], acc[3], 0.55)
  W.ab:SetBackdropBorderColor(acc[1], acc[2], acc[3], 0.55)
  W.title:SetText(S.title or "Shopping list")
  if W.plan then
    local plan = S.context and type(S.context.plan) == "table" and S.context.plan
    if plan then
      local names = {}
      for id, qty in pairs(plan.buys) do names[#names + 1] = { id = id, qty = qty } end
      table.sort(names, function(a, b) return a.qty > b.qty end)
      local parts = {}
      for i = 1, math.min(4, #names) do parts[#parts + 1] = names[i].qty .. " " .. Name(names[i].id) end
      local gold = GetMoney and GetMoney() or 0
      local total = math.floor(plan.total)
      local col = total <= gold and "|cff40ff40" or "|cffff6040"
      W.plan:SetText(("Cheapest way for all %d crafts: %s  =  %s%s|r  |cff888888(you have %s)|r  |cff777777The other rows are alternatives, not extra.|r")
        :format(plan.crafts, table.concat(parts, ", "), col, H.Money(total), H.Money(gold)))
    else
      W.plan:SetText("")
    end
  end
  if W.gold then W.gold:SetText("Your gold: |cffffd100" .. H.Money(GetMoney and GetMoney() or 0) .. "|r") end
  do
    local sum, known = 0, 0
    local n = 0
    local function Est(it) return it.estCost and it.estFor == math.max(0, (it.want or 1) - Have(it.id)) and it.estCost or nil end
    for _, it in ipairs(list) do if not it.hdr then n = n + 1 end end
    local top = 0
    for _, it in ipairs(list) do
      if not it.hdr and not it.sub and not it.lvl then
        top = top + 1
        local own = Est(it)
        -- a craftable material is bought either as itself or as its raw materials: count the cheaper way, never both
        local kids, ok = 0, true
        for _, k in ipairs(list) do if k.sub == it.id then local e = Est(k) if e then kids = kids + e else ok = false end end end
        if own and ok and kids > 0 then own = math.min(own, kids) elseif not own and ok and kids > 0 then own = kids end
        if own then sum = sum + own known = known + 1 end
      end
    end
    n = top
    local txt = n > 0 and (n .. (n == 1 and " item" or " items")) or ""
    local plan, hdrs = 0, 0
    for _, it in ipairs(list) do if it.hdr and it.cost then plan = plan + it.cost hdrs = hdrs + 1 end end
    if hdrs > 0 then
      txt = txt .. "   |cffffd100planned spend: " .. H.Money(plan) .. "|r"
    elseif n > 1 and known == n then txt = txt .. "   |cffffd100all together: " .. H.Money(sum) .. "|r" end
    W.count:SetText(txt)
  end
  -- left list
  W.list.n = #list
  local maxOff = math.max(0, #list - W.list.vis)
  if W.list.offset > maxOff then W.list.offset = maxOff end
  for i, r in ipairs(W.list.rows) do
    local idx = i + W.list.offset
    local it = list[idx]
    r.idx = idx
    if it and i <= W.list.vis and it.hdr then
      r.icon:SetTexture(nil)
      r.icon:ClearAllPoints() r.icon:SetPoint("LEFT", 3, 0)
      r.name:SetWidth(300)
      r.name:SetText(it.hdr)
      r.name:SetTextColor(1, 0.82, 0)
      r.low:SetText(it.cost and ("|cffffd100" .. H.Money(it.cost) .. "|r") or "") r.need:SetText("")
      r.bar:Hide()
      r.stripe:SetShown(true)
      r.sel:Hide()
      r:Show()
    elseif it and i <= W.list.vis then
      local ind = (it.lvl or 0) * 14
      r.icon:ClearAllPoints() r.icon:SetPoint("LEFT", 3 + ind, 0)
      r.name:SetWidth(122 - ind)
      r.icon:SetTexture(H.Icon(it.id))
      r.name:SetText(Name(it.id))
      r.name:SetTextColor(QualityColor(it.id))
      local have, want = Have(it.id), it.want or 1
      local need = Need(it)
      local scanned = CP.db.prices[it.id]
      local low = scanned and scanned.min
      if idx == sel and state.results and state.results[1] and state.results[1].price then low = state.results[1].price end
      r.low:SetText(low and low > 0 and H.Money(low) or "|cff555555-|r")
      local plan = S.context and type(S.context.plan) == "table" and S.context.plan
      if need == 0 then
        r.need:SetText("|cff40ff40done|r")
      elseif plan and not it.hdr and not plan.buys[it.id] then
        r.need:SetText("|cff777777" .. need .. " or skip|r")        -- the cheaper way is the other rows
      else
        r.need:SetText("|cffffd100" .. need .. "|r |cff888888to buy|r")
      end
      r.bar:SetWidth(math.max(0.01, math.min(1, have / math.max(1, want))) * (r:GetWidth() > 0 and r:GetWidth() or 240))
      r.bar:SetShown(have > 0)
      r.stripe:SetShown(idx % 2 == 0)
      r.sel:SetShown(idx == sel)
      r:Show()
    else
      r:Hide()
    end
  end
  W.empty:SetShown(#list == 0)
  W.rp:SetShown(#list > 0)
  W.ab:SetShown(#list > 0)
  if not e then return end

  -- hero header
  W.heroIcon:SetTexture(H.Icon(e.id))
  W.heroName:SetText(Name(e.id))
  W.heroName:SetTextColor(QualityColor(e.id))
  local have, want = Have(e.id), e.want or 1
  W.heroSub:SetText(("You have |cffffd100%d|r of |cffffd100%d|r"):format(have, want))
  W.heroBar:SetMinMaxValues(0, math.max(1, want))
  W.heroBar:SetValue(math.min(have, want))
  if W.heroUse then W.heroUse:SetText(e.hdr and "" or UsageText(e)) end
  local scan = CP.db.prices[e.id]
  local res = state.results or {}
  if res[1] and scan and scan.ref and scan.ref > 0 then
    local pct = (res[1].price / scan.ref - 1) * 100
    local col = pct <= -1 and "|cff40ff40" or (pct >= 5 and "|cffff6040" or "|cffffd100")
    W.heroMkt:SetText(("Cheapest now %s  %s%+.0f%%|r |cff888888vs usual %s|r"):format(H.Money(res[1].price), col, pct, H.Money(scan.ref)))
  else
    W.heroMkt:SetText(scan and scan.ref and ("|cff888888usual price " .. H.Money(scan.ref) .. "|r") or "")
  end

  if W.heroMax then
    if e.max and not e.hdr then
      if e.max > 0 then
        W.heroMax:SetText(("|cffffd100Max buy price %s each|r |cff888888(above it this craft loses money)|r"):format(H.Money(e.max)))
      else
        W.heroMax:SetText("|cffff6040No price works: the other materials already cost more than the craft sells for|r")
      end
    else
      W.heroMax:SetText("")
    end
  end

  W.res.n = #res
  local maxR = math.max(0, #res - W.res.vis)
  if W.res.offset > maxR then W.res.offset = maxR end
  local want = (state.kind == "commodity") and WantQty() or 0
  local cumQ, cumC = 0, 0
  for i = 1, W.res.offset do cumQ = cumQ + (res[i].qty or 0) cumC = cumC + (res[i].qty or 0) * res[i].price end
  for i, r in ipairs(W.res.rows) do
    local idx = i + W.res.offset
    local x = res[idx]
    if x and i <= W.res.vis then
      local before = cumQ
      cumQ = cumQ + (x.qty or 0)
      cumC = cumC + (x.qty or 0) * x.price
      r.price:SetText(H.Money(x.price))
      if e.max and not e.hdr and x.price > e.max then r.price:SetTextColor(1, 0.35, 0.25) else r.price:SetTextColor(1, 1, 1) end
      r.qty:SetText(tostring(x.qty or 1))
      r.cumq:SetText(tostring(cumQ))
      r.cumc:SetText(H.Money(cumC))
      local picked = state.kind == "item" and (state.pick or 1) == idx
      local covered = state.kind == "commodity" and want > 0 and before < want
      r.sel:SetShown(picked)
      r.cover:SetShown(covered)
      r.stripe:SetShown(idx % 2 == 0)
      r.name:SetText(x.mine and "|cff40c0ffyours|r" or (idx == 1 and "|cff40ff40cheapest|r" or ""))
      r.idx = idx
      r:Show()
    else
      r:Hide()
    end
  end
  -- buy button + total
  if state.kind == "commodity" then
    local n = WantQty()
    local cost, left = 0, n
    for _, x in ipairs(res) do
      if left <= 0 then break end
      local take = math.min(left, x.qty)
      cost = cost + take * x.price
      left = left - take
    end
    if n == 0 then W.total:SetText("")
    elseif left > 0 then W.total:SetText("|cffff6040Only " .. (n - left) .. " listed|r")
    else
      local overN = 0
      if e.max then
        local l2 = n
        for _, x in ipairs(res) do
          if l2 <= 0 then break end
          local take = math.min(l2, x.qty)
          if x.price > e.max then overN = overN + take end
          l2 = l2 - take
        end
      end
      W.total:SetText("|cff888888This item:|r " .. H.Money(cost) .. "\n|cff888888for " .. n .. "|r" .. (overN > 0 and ("\n|cffff6040" .. overN .. " over your max|r") or ""))
      local it = list[sel]
      if it then it.estCost, it.estFor = cost, n end
    end
    W.buy:SetText((state.confirm and state.total) and ("Confirm  " .. H.Money(state.total)) or ("Buy " .. n))
    do   -- the button grows to hold its text ("Confirm 15g 82s 15c" is wider than a plain Buy)
      local fs = W.buy.GetFontString and W.buy:GetFontString()
      local tw = fs and fs:GetStringWidth() or 0
      W.buy:SetWidth(math.max(150, math.ceil(tw) + 40))
    end
    W.buy:SetEnabled(n > 0 and #res > 0 and H.IsOpen())
    W.qty:Show() W.qtyLabel:Show()
  elseif state.kind == "item" then
    local x = res[state.pick or 1]
    W.total:SetText(x and ("Buyout " .. H.Money(x.price)) or "")
    W.buy:SetText("Buy this listing")
    W.buy:SetEnabled(x ~= nil and H.IsOpen())
    W.qty:Hide() W.qtyLabel:Hide()
  else
    W.total:SetText("")
    W.buy:SetText("Buy")
    W.buy:Disable()
  end
end

------------------------------------------------------------------------
-- Crafts: every product of every profession, one drop-down section per profession
------------------------------------------------------------------------
local cm = { open = {}, offset = 0, rows = {}, view = {} }
local CM_ROWS, CM_H = 22, 20

local function CraftsClose() if cm.frame then cm.frame:Hide() end if cm.catcher then cm.catcher:Hide() end end

local function CraftsData()
  local groups = {}
  -- every craft there is, whatever the Crafts tab filters are set to (learned only, hide money-losing, craftable now)
  local all = {}
  local st = CP.db and CP.db.settings
  if st and CP.BuildResults then
    local keep = { learnedOnly = st.learnedOnly, hideLosses = st.hideLosses, craftableOnly = st.craftableOnly, showUnlearned = st.showUnlearned }
    local oldUn, oldSkip = CP.unpriced, CP.skippedList
    st.learnedOnly, st.hideLosses, st.craftableOnly, st.showUnlearned = false, false, false, true
    local ok, results = pcall(CP.BuildResults, CP)
    for k, v in pairs(keep) do st[k] = v end
    if ok and results then
      for _, g in ipairs(results) do all[#all + 1] = g end
      for _, g in ipairs(CP.unpriced or {}) do all[#all + 1] = g end
    end
    CP.unpriced, CP.skippedList = oldUn, oldSkip
  end
  -- the full catalog: every craft of every profession, even ones whose window was never opened
  local haveId = {}
  for _, g in ipairs(all) do if g.id then haveId[g.id] = true end end
  local PROF = { FirstAid = "First Aid" }
  for prof, recs in pairs(CP.AllCrafts or {}) do
    for _, rec in ipairs(recs) do
      local iid = rec[2]
      if iid and iid > 0 and not haveId[iid] then
        haveId[iid] = true
        local nm = CP.ItemName and CP.ItemName(iid)
        if not nm or tostring(nm):find("^item %d") then
          local sn = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(rec[1])
          if not sn and GetSpellInfo then sn = GetSpellInfo(rec[1]) end
          nm = sn or ("item " .. iid)
        end
        all[#all + 1] = { name = nm, id = iid, prof = PROF[prof] or prof, catalog = true, unpriced = true }
      end
    end
  end
  local byProf, seen = {}, {}
  for _, g in ipairs(all) do
    local prof = g.prof or "Other"
    local k = prof .. "\0" .. tostring(g.name)
    if not seen[k] then
      seen[k] = true
      byProf[prof] = byProf[prof] or {}
      table.insert(byProf[prof], g)
    end
  end
  for prof, list2 in pairs(byProf) do
    table.sort(list2, function(a, b) return tostring(a.name):lower() < tostring(b.name):lower() end)
    groups[#groups + 1] = { prof = prof, crafts = list2 }
  end
  table.sort(groups, function(a, b) return a.prof < b.prof end)
  return groups
end

local function CraftsFill()
  local q = (cm.filter:GetText() or ""):lower()
  local view = {}
  for _, grp in ipairs(cm.groups) do
    local shown = {}
    for _, g in ipairs(grp.crafts) do
      if q == "" or tostring(g.name):lower():find(q, 1, true) then shown[#shown + 1] = g end
    end
    if #shown > 0 then
      local open = cm.open[grp.prof] or q ~= ""
      view[#view + 1] = { hdr = grp.prof, n = #shown, open = open }
      if open then for _, g in ipairs(shown) do view[#view + 1] = { g = g } end end
    end
  end
  cm.view = view
  local maxOff = math.max(0, #view - CM_ROWS)
  if cm.offset > maxOff then cm.offset = maxOff end
  for i = 1, CM_ROWS do
    local r, it = cm.rows[i], view[cm.offset + i]
    if it then
      if it.hdr then
        r.fs:SetText(("|cffffd100%s %s|r  |cff888888(%d)|r"):format(it.open and "-" or "+", it.hdr, it.n))
        r.fs:SetPoint("LEFT", 6, 0)
      else
        local g = it.g
        local name = tostring(g.name)
        if g.unpriced then name = "|cff9a9a9a" .. name .. "|r" end
        r.fs:SetText(name)
        r.fs:SetPoint("LEFT", 20, 0)
      end
      r.it = it
      r:Show()
    else
      r.it = nil
      r:Hide()
    end
  end
end

function S.OpenCrafts(anchor)
  if not cm.frame then
    local c = CreateFrame("Button", nil, UIParent)
    c:SetAllPoints(UIParent)
    c:SetFrameStrata("FULLSCREEN")
    c:SetScript("OnClick", CraftsClose)
    c:Hide()
    cm.catcher = c
    local f = CreateFrame("Frame", nil, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetSize(330, 30 + CM_ROWS * CM_H + 24)
    f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    f:SetBackdropColor(0.05, 0.05, 0.07, 0.97)
    f:SetBackdropBorderColor(0.6, 0.5, 0.2, 1)
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, d)
      cm.offset = math.max(0, math.min(math.max(0, #cm.view - CM_ROWS), cm.offset - d * 3))
      CraftsFill()
    end)
    local t = H.Text(f, "GameFontNormal") t:SetPoint("TOPLEFT", 10, -9) t:SetText("Crafts by profession")
    cm.filter = H.Edit(f, 110)
    cm.filter:SetPoint("TOPRIGHT", -10, -5)
    cm.filter:SetScript("OnTextChanged", function(_, user) if user then cm.offset = 0 CraftsFill() end end)
    local foot = H.Text(f, "GameFontDisableSmall") foot:SetPoint("BOTTOMLEFT", 10, 6)
    foot:SetText("Click a profession to open it, a craft to shop for it. Grey = no data yet.")
    for i = 1, CM_ROWS do
      local r = CreateFrame("Button", nil, f)
      r:SetHeight(CM_H)
      r:SetPoint("TOPLEFT", 6, -30 - (i - 1) * CM_H)
      r:SetPoint("TOPRIGHT", -6, -30 - (i - 1) * CM_H)
      r.hl = r:CreateTexture(nil, "HIGHLIGHT") r.hl:SetAllPoints() r.hl:SetColorTexture(1, 1, 1, 0.10)
      r.fs = H.Text(r, "GameFontHighlightSmall") r.fs:SetPoint("RIGHT", -6, 0) r.fs:SetJustifyH("LEFT")
      r:SetScript("OnClick", function(self)
        local it = self.it
        if not it then return end
        if it.hdr then
          cm.open[it.hdr] = not cm.open[it.hdr]
          CraftsFill()
        else
          CraftsClose()
          if it.g.catalog then S.ForOutput(it.g) else S.ForCraft(it.g) end
        end
      end)
      cm.rows[i] = r
    end
    f:Hide()
    cm.frame = f
  end
  local pane = anchor and anchor:GetParent()
  if pane then
    cm.frame:SetParent(pane)
    cm.catcher:SetParent(pane)
    if not pane.pfCraftsHooked then pane.pfCraftsHooked = true pane:HookScript("OnHide", CraftsClose) end
  end
  cm.frame:SetFrameStrata("FULLSCREEN_DIALOG")
  cm.frame:ClearAllPoints()
  cm.frame:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -2)
  cm.groups = CraftsData()
  cm.filter:SetText("")
  cm.offset = 0
  CraftsFill()
  cm.catcher:Show()
  cm.frame:Show()
end

function S.Build(parent, w, h)
  pane = CreateFrame("Frame", nil, parent)
  pane:SetSize(w, h)
  pane:Hide()
  S.pane = pane

  local leftW = 350
  local barH = 50

  -- header strip
  W.title = H.Text(pane, "GameFontNormalLarge")
  W.title:SetPoint("TOPLEFT", 4, -2)
  W.title:SetWidth(w - 400)
  W.title:SetJustifyH("LEFT")
  W.plan = H.Text(pane, "GameFontHighlightSmall")
  W.plan:SetPoint("TOPLEFT", 4, -24) W.plan:SetWidth(w - 300) W.plan:SetJustifyH("LEFT")
  W.count = H.Text(pane, "GameFontDisableSmall")
  W.count:SetPoint("TOPRIGHT", -262, -8)
  W.craftsBtn = H.Button(pane, "Crafts  v", 78, 20)
  W.craftsBtn:SetPoint("TOPRIGHT", -174, -2)
  W.craftsBtn:SetScript("OnClick", function(self) S.OpenCrafts(self) end)
  W.listsBtn = H.Button(pane, "Lists  v", 78, 20)
  W.listsBtn:SetPoint("TOPRIGHT", -88, -2)
  W.listsBtn:SetScript("OnClick", function(self)
    CP.AHLists.Open(self, function(entries, name) S.SetList(entries, name) end)
  end)
  W.saveBtn = H.Button(pane, "Save list", 78, 20)
  W.saveBtn:SetPoint("TOPRIGHT", -6, -2)
  W.saveBtn:SetScript("OnClick", function(self)
    if #list == 0 then SetStatus("Nothing on the list to save.") return end
    CP.AHLists.AskSave(self, function()
      local t = {}
      for _, x in ipairs(list) do if not x.hdr then t[#t + 1] = x end end
      return t
    end, S.title and tostring(S.title):gsub("^Materials for ", "") or "My list",
      function(name) S.title = name SetStatus("Saved the list as " .. name .. ".") Draw() end)
  end)
  W.accentLine = pane:CreateTexture(nil, "ARTWORK")
  W.accentLine:SetPoint("TOPLEFT", 0, -24)
  W.accentLine:SetPoint("TOPRIGHT", 0, -24)
  W.accentLine:SetHeight(2)

  -- left panel: the list
  W.lp = Panel(pane, leftW, 15 * 20 + 12)
  W.lp:SetPoint("TOPLEFT", 0, -32)
  local lf = CreateFrame("Frame", nil, W.lp)
  lf:SetPoint("TOPLEFT", 4, -4)
  lf:SetSize(leftW - 8, 15 * 20)
  W.lf = lf
  W.list = H.RowList(lf, MAXROWS, 20, function(r, i)
    r.stripe = r:CreateTexture(nil, "BACKGROUND") r.stripe:SetAllPoints() r.stripe:SetColorTexture(1, 1, 1, 0.035)
    r.bar = r:CreateTexture(nil, "BACKGROUND", nil, 1) r.bar:SetPoint("TOPLEFT") r.bar:SetPoint("BOTTOMLEFT") r.bar:SetColorTexture(0.2, 0.7, 0.25, 0.22)
    r.icon = r:CreateTexture(nil, "ARTWORK") r.icon:SetSize(18, 18) r.icon:SetPoint("LEFT", 3, 0)
    r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    r.name = H.Text(r, "GameFontHighlightSmall") r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0) r.name:SetWidth(122) r.name:SetJustifyH("LEFT")
    r.need = H.Text(r) r.need:SetPoint("RIGHT", -6, 0) r.need:SetWidth(62) r.need:SetJustifyH("RIGHT")
    r.low = H.Text(r) r.low:SetPoint("RIGHT", -72, 0) r.low:SetWidth(90) r.low:SetJustifyH("RIGHT")
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r:SetScript("OnClick", function(self, btn)
      if not (self.idx and list[self.idx]) or list[self.idx].hdr then return end
      if btn == "RightButton" then
        table.remove(list, self.idx)
        if sel > #list then sel = #list end
        if sel < 1 then sel = 1 end
        local s = sel
        while list[s] and list[s].hdr do s = s + 1 end
        if not list[s] then s = sel while list[s] and list[s].hdr do s = s - 1 end end
        if list[s] then sel = s end
        S.Draw() S.Search() return
      end
      sel = self.idx S.Draw() S.Search()
    end)
  end)
  W.list.refresh = S.Draw
  for _, r in ipairs(W.list.rows) do
    r:HookScript("OnEnter", function(self)
      local e = self.idx and list[self.idx]
      if e and not e.hdr and e.id and H.ItemTip(self, "ANCHOR_RIGHT", e.id) then GameTooltip:Show() end
    end)
    r:HookScript("OnLeave", function() GameTooltip:Hide() end)
  end

  -- add / clear under the list
  local add = H.Edit(pane, 150)
  add:SetPoint("TOPLEFT", W.lp, "BOTTOMLEFT", 8, -8)
  local addBtn = H.Button(pane, "Add", 50, 22)
  addBtn:SetPoint("LEFT", add, "RIGHT", 6, 0)
  local clear = H.Button(pane, "Clear", 50, 22)
  clear:SetPoint("LEFT", addBtn, "RIGHT", 4, 0)
  local function DoAdd()
    local t = add:GetText() or ""
    local id = tonumber(t) or tonumber(t:match("item:(%d+)"))
    if not id and GetItemInfoInstant and t ~= "" then local ok, v = pcall(GetItemInfoInstant, t) if ok then id = v end end
    if not id and t ~= "" then
      local lower = t:lower()
      for iid, n in pairs(CP.db.names or {}) do if n:lower() == lower then id = iid break end end
    end
    if not id and t ~= "" then
      -- part of a name: add every known item that matches (up to 15)
      local lower, found = t:lower(), {}
      for iid, n in pairs(CP.db.names or {}) do
        if type(n) == "string" and n:lower():find(lower, 1, true) then found[#found + 1] = iid end
      end
      table.sort(found, function(a, b) return (CP.db.names[a] or "") < (CP.db.names[b] or "") end)
      if #found > 0 then
        add:SetText("")
        for i = 1, math.min(15, #found) do
          local dup = false
          for _, e in ipairs(list) do if e.id == found[i] then dup = true break end end
          if not dup then list[#list + 1] = { id = found[i], want = 20 } end
        end
        sel = math.max(1, math.min(sel, #list))
        Draw() S.Search()
        SetStatus(#found .. " item(s) match \"" .. t .. "\"" .. (#found > 15 and ", added the first 15." or "."))
        return
      end
    end
    if id then add:SetText("") S.Add(id, 1) else SetStatus("No known item matches that. Try an ID, an item link, or part of a name.") end
  end
  addBtn:SetScript("OnClick", DoAdd)
  add:SetScript("OnEnterPressed", function(self) self:ClearFocus() DoAdd() end)
  clear:SetScript("OnClick", function() list = {} sel = 1 S.title = nil Cancel() state.results = {} S.Draw() end)
  W.gold = H.Text(pane, "GameFontHighlightSmall")
  W.gold:SetPoint("BOTTOMLEFT", 4, 2)
  local hint = H.Text(pane, "GameFontDisableSmall")
  hint:SetPoint("TOPLEFT", add, "BOTTOMLEFT", -2, -5)
  hint:SetText("Add by ID, link or part of a name. Right-click a row to remove it.")

  -- empty state
  W.empty = CreateFrame("Frame", nil, pane)
  W.empty:SetPoint("TOPLEFT", leftW + 16, -40)
  W.empty:SetPoint("BOTTOMRIGHT", 0, 0)
  local eIcon = W.empty:CreateTexture(nil, "ARTWORK") eIcon:SetSize(64, 64) eIcon:SetPoint("TOP", 0, -60) eIcon:SetTexture(134400)
  eIcon:SetDesaturated(true) eIcon:SetAlpha(0.6)
  local eT = H.Text(W.empty, "GameFontNormalLarge") eT:SetPoint("TOP", eIcon, "BOTTOM", 0, -14) eT:SetText("Nothing on your list yet")
  local eS = H.Text(W.empty, "GameFontHighlight") eS:SetPoint("TOP", eT, "BOTTOM", 0, -10) eS:SetWidth(380) eS:SetJustifyH("CENTER")
  eS:SetText("Open the Crafts tab and click a craft: its materials land here, sized to the gold you have.\nOr pick a ready-made list (herbs, ores, bars...) from Lists, or add items by name.")

  -- right panel: item hero + results
  local rx = leftW + 12
  W.rx = rx
  W.rp = Panel(pane, w - rx, 300)
  W.rp:SetPoint("TOPLEFT", rx, -32)
  W.heroIcon = W.rp:CreateTexture(nil, "ARTWORK") W.heroIcon:SetSize(40, 40) W.heroIcon:SetPoint("TOPLEFT", 12, -10)
  W.heroIcon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  W.heroName = H.Text(W.rp, "GameFontNormalHuge") W.heroName:SetPoint("TOPLEFT", W.heroIcon, "TOPRIGHT", 10, -1) W.heroName:SetWidth(w - rx - 80) W.heroName:SetJustifyH("LEFT")
  W.heroSub = H.Text(W.rp, "GameFontHighlightSmall") W.heroSub:SetPoint("TOPLEFT", W.heroName, "BOTTOMLEFT", 0, -4)
  W.heroBar = CreateFrame("StatusBar", nil, W.rp)
  W.heroBar:SetSize(160, 8)
  W.heroBar:SetPoint("LEFT", W.heroSub, "RIGHT", 10, 0)
  W.heroBar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
  W.heroBar:SetStatusBarColor(0.25, 0.75, 0.3, 0.9)
  local hbBg = W.heroBar:CreateTexture(nil, "BACKGROUND") hbBg:SetAllPoints() hbBg:SetColorTexture(1, 1, 1, 0.12)
  W.heroMkt = H.Text(W.rp, "GameFontHighlightSmall") W.heroMkt:SetPoint("TOPLEFT", W.heroIcon, "BOTTOMLEFT", 0, -6)
  W.heroMax = H.Text(W.rp, "GameFontHighlightSmall") W.heroMax:SetPoint("TOPLEFT", W.heroMkt, "BOTTOMLEFT", 0, -2)
  W.heroUse = H.Text(W.rp, "GameFontHighlightSmall")
  W.heroUse:SetPoint("TOPRIGHT", -14, -8) W.heroUse:SetWidth(430) W.heroUse:SetJustifyH("LEFT") W.heroUse:SetJustifyV("TOP")

  local hdr = { { "Price each", 8, 120 }, { "Listed", 130, 56 }, { "Total so far", 196, 70 }, { "Cost so far", 276, 130 } }
  for _, c in ipairs(hdr) do
    local fs = H.Text(W.rp, "GameFontNormalSmall")
    fs:SetPoint("TOPLEFT", c[2] + 6, -82)
    fs:SetText(c[1])
  end
  local ln = W.rp:CreateTexture(nil, "ARTWORK") ln:SetPoint("TOPLEFT", 6, -96) ln:SetPoint("TOPRIGHT", -6, -96) ln:SetHeight(1) ln:SetColorTexture(1, 1, 1, 0.15)
  local rf = CreateFrame("Frame", nil, W.rp)
  rf:SetPoint("TOPLEFT", 6, -98)
  rf:SetSize(w - rx - 12, 10 * 20)
  W.rf = rf
  W.res = H.RowList(rf, MAXROWS, 20, function(r)
    r.stripe = r:CreateTexture(nil, "BACKGROUND") r.stripe:SetAllPoints() r.stripe:SetColorTexture(1, 1, 1, 0.035)
    r.cover = r:CreateTexture(nil, "BACKGROUND", nil, 1) r.cover:SetAllPoints() r.cover:SetColorTexture(1, 0.82, 0, 0.12)
    r.price = H.Text(r) r.price:SetPoint("LEFT", 8, 0) r.price:SetWidth(120) r.price:SetJustifyH("LEFT")
    r.qty = H.Text(r) r.qty:SetPoint("LEFT", 130, 0) r.qty:SetWidth(56) r.qty:SetJustifyH("LEFT")
    r.cumq = H.Text(r) r.cumq:SetPoint("LEFT", 196, 0) r.cumq:SetWidth(70) r.cumq:SetJustifyH("LEFT")
    r.cumc = H.Text(r) r.cumc:SetPoint("LEFT", 276, 0) r.cumc:SetWidth(130) r.cumc:SetJustifyH("LEFT")
    r.name = H.Text(r) r.name:SetPoint("RIGHT", -8, 0)
    r:SetScript("OnClick", function(self)
      if state.kind == "item" then state.pick = self.idx S.Draw()
      elseif state.kind == "commodity" and self.idx and state.results then
        -- click a price: set How many to everything up to and including that price
        local q = 0
        for i = 1, self.idx do q = q + (state.results[i] and state.results[i].qty or 0) end
        if q > 0 and H.IsOpen() then
          -- one click: set the amount and ask the game for the price, so only the Confirm click is left
          W.qty:SetText(tostring(q))
          BuyClick()
        end
      end
    end)
    r:HookScript("OnEnter", function(self)
      if not self.idx or not state.kind then return end
      local res = state.results and state.results[self.idx]
      local e = list[sel]
      local what = (res and res.link) or (e and not e.hdr and e.id)
      local real = what and H.ItemTip(self, "ANCHOR_LEFT", what)
      if state.kind == "commodity" then
        if real then GameTooltip:AddLine(" ") else GameTooltip:SetOwner(self, "ANCHOR_LEFT") end
        GameTooltip:AddLine("Click to buy everything up to this price", 1, 0.82, 0)
        GameTooltip:AddLine("Then press Confirm to pay.", 0.7, 0.7, 0.7)
        GameTooltip:Show()
      elseif real then
        GameTooltip:Show()
      end
    end)
    r:HookScript("OnLeave", function() GameTooltip:Hide() end)
  end)
  W.res.refresh = S.Draw

  -- action bar along the bottom
  W.ab = Panel(pane, w - rx, barH)
  W.ab:SetPoint("BOTTOMRIGHT", pane, "BOTTOMRIGHT", 0, 0)
  W.qtyLabel = H.Text(W.ab, "GameFontNormalSmall") W.qtyLabel:SetPoint("TOPLEFT", 14, -6) W.qtyLabel:SetText("How many")
  W.qty = H.Edit(W.ab, 64, true)
  W.qty:SetPoint("BOTTOMLEFT", 18, 7)
  W.qty:SetScript("OnTextChanged", function(self, user) if user then Cancel() S.Draw() end end)
  W.buy = H.Button(W.ab, "Buy", 150, 34)
  W.buy:SetPoint("LEFT", W.qty, "RIGHT", 14, 0)
  local fnt = W.buy:GetFontString() if fnt and fnt.SetFontObject then fnt:SetFontObject("GameFontNormalLarge") end
  W.buy:SetScript("OnClick", BuyClick)
  local refresh = H.Button(W.ab, "Refresh", 80, 24)
  refresh:SetPoint("LEFT", W.buy, "RIGHT", 8, 0)
  refresh:SetScript("OnClick", function() S.Search() end)
  W.total = H.Text(W.ab, "GameFontHighlight")
  W.total:SetPoint("LEFT", refresh, "RIGHT", 10, 0)
  W.total:SetPoint("RIGHT", W.ab, "RIGHT", -6, 0)
  W.total:SetJustifyH("LEFT")
  if W.total.SetWordWrap then W.total:SetWordWrap(true) end
  W.status = H.Text(pane, "GameFontHighlightSmall")
  W.status:SetPoint("BOTTOMLEFT", W.ab, "TOPLEFT", 6, 4)
  W.status:SetWidth(w - rx - 12)
  W.status:SetJustifyH("LEFT")

  pane:SetScript("OnShow", function()
    local e = list[sel]
    if e then
      W.qty:SetText(tostring(Need(e) > 0 and Need(e) or (e.want or 1)))
      S.Search()
    end
    S.Draw()
  end)
  S.Resize(w, h)
  return pane
end

-- as many rows as the pane is tall, so the lists fill the window
function S.Resize(w, h)
  if not (pane and W.list) then return end
  pane:SetSize(w, h)
  if W.rx and W.rp then
    W.rp:SetWidth(w - W.rx)
    if W.heroName then W.heroName:SetWidth(w - W.rx - 80) end
  end
  if W.title then W.title:SetWidth(math.max(100, w - 300)) end
  local lpH = h - 32 - 62
  W.list.vis = math.max(5, math.min(MAXROWS, math.floor((lpH - 12) / 20)))
  W.lp:SetHeight(W.list.vis * 20 + 12)
  W.lf:SetSize(W.lf:GetWidth(), W.list.vis * 20)
  local rpH = h - 32 - 50 - 20
  W.rp:SetHeight(rpH)
  W.res.vis = math.max(3, math.min(MAXROWS, math.floor((rpH - 104) / 20)))
  W.rf:SetSize(W.rf:GetWidth(), W.res.vis * 20)
  S.Draw()
end

------------------------------------------------------------------------
-- events
------------------------------------------------------------------------
local ev = CreateFrame("Frame")
for _, e in ipairs({ "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED", "COMMODITY_PRICE_UPDATED",
  "COMMODITY_PRICE_UNAVAILABLE", "COMMODITY_PURCHASE_SUCCEEDED", "COMMODITY_PURCHASE_FAILED",
  "AUCTION_HOUSE_THROTTLED_SYSTEM_READY", "BAG_UPDATE_DELAYED", "GET_ITEM_INFO_RECEIVED", "PLAYER_MONEY" }) do ev:RegisterEvent(e) end
ev:SetScript("OnEvent", CP.Safe("shopping-event", function(_, event, a, b)
  if not pane or not pane:IsShown() then return end
  if event == "PLAYER_MONEY" then if W.gold then W.gold:SetText("Your gold: |cffffd100" .. H.Money(GetMoney()) .. "|r") end return end
  local e = list[sel]
  if event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
    if not e or a ~= e.id then return end
    state.kind = "commodity"
    state.results = ReadCommodity(e.id)
    if C_AuctionHouse.HasFullCommoditySearchResults and not C_AuctionHouse.HasFullCommoditySearchResults(e.id) and #state.results < 150 then
      pcall(C_AuctionHouse.RequestMoreCommoditySearchResults, e.id)
    end
    SetStatus(#state.results == 0 and "Nobody is selling this right now." or "")
    S.Draw()
  elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
    if not e then return end
    if type(a) == "table" and a.itemID and a.itemID ~= e.id then return end   -- another item's search (Live prices): not ours
    state.kind = "item"
    local key = a
    state.results = ReadItems(key)
    state.pick = state.pick and math.min(state.pick, math.max(1, #state.results)) or 1
    SetStatus(#state.results == 0 and "Nobody is selling this right now." or "Pick a listing, then Buy.")
    S.Draw()
  elseif event == "COMMODITY_PRICE_UPDATED" then
    if state.buying and b and GetMoney and b > GetMoney() then
      SetStatus("Not enough gold: this costs " .. H.Money(b) .. " and you have " .. H.Money(GetMoney()) .. ". Lower the amount.")
      Cancel()
      S.Draw()
    elseif state.buying then
      state.total = b
      state.confirm = true
      SetStatus("Price is " .. H.Money(a) .. " each. Click again to confirm.")
      S.Draw()
    end
  elseif event == "COMMODITY_PRICE_UNAVAILABLE" then
    SetStatus("Those items are no longer available at that price.")
    Cancel()
    S.Search()
  elseif event == "COMMODITY_PURCHASE_SUCCEEDED" then
    SetStatus("Bought.")
    Cancel()
    CP.After(0.5, function() S.Search() end)
  elseif event == "COMMODITY_PURCHASE_FAILED" then
    SetStatus("The purchase failed.")
    Cancel()
    S.Draw()
  elseif event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
    if state.pending then S.Search() end
  elseif event == "GET_ITEM_INFO_RECEIVED" then
    -- names arrive a few at a time; redraw once they settle
    if not S.namePending then
      S.namePending = true
      C_Timer.After(0.2, function() S.namePending = nil if pane and pane:IsShown() then S.Draw() end end)
    end
  elseif event == "BAG_UPDATE_DELAYED" then
    S.Draw()
  end
end))
