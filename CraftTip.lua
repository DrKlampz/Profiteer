local ADDON, CP = ...

-- Tooltip for an item you can craft: what it is made from, what each material costs (vendor or
-- auction house, whichever is how you would buy it), and what the finished item sells for at the
-- auction house and to a vendor. Uses the recipes Profiteer captured from your professions.
local T = {}
CP.CraftTip = T

local index, indexAt = nil, 0
local makers = {}   -- output item id -> { known = {charKey}, canLearn = {charKey} }

-- output item id -> recipe (a recipe a character knows wins over one it could still learn)
local function Index()
  if index and GetTime() - indexAt < 20 then return index end
  index, indexAt = {}, GetTime()
  makers = {}
  local d = CP.db
  if not d then return index end
  local function add(tbl, known)
    for ck, profs in pairs(tbl or {}) do
      for prof, list in pairs(profs) do
        for _, r in ipairs(list) do
          if r.id then
            local m = makers[r.id] or { known = {}, canLearn = {} }
            makers[r.id] = m
            local t = known and m.known or m.canLearn
            t[#t + 1] = ck
          end
          if r.id and not (index[r.id] and index[r.id].known and not known) then
            index[r.id] = { r = r, prof = prof, known = known }
          end
        end
      end
    end
  end
  add(d.unlearned, false)
  add(d.recipes, true)
  return index
end

-- "Name, Name" of the characters that know the recipe for an item (or could still learn it)
local function Who(id, which)
  Index()
  local m = makers[id]
  if not (m and m[which] and #m[which] > 0) then return nil end
  local seen, out = {}, {}
  for _, ck in ipairs(m[which]) do
    local n = CP.ShortName and CP.ShortName(ck) or ck
    if not seen[n] then seen[n] = true out[#out + 1] = n end
  end
  return table.concat(out, ", ")
end

local function Src(id)
  local c, src = CP:ReagentCost(id)
  return c, src
end

function T.Has(id) return Index()[id] ~= nil end

function T.Tip(tip, id)
  local d = CP.db
  if not d or d.settings.tooltips == false or d.settings.craftTips == false or not id then return end
  local e = Index()[id]
  if not e then return end
  local r = e.r
  local cut = tonumber(d.settings.ahCut) or 0.05

  tip:AddLine(" ")
  tip:AddLine(("Crafted with %s%s"):format(e.prof, r.yield and r.yield ~= 1 and (" (makes " .. r.yield .. ")") or ""), 0.2, 1, 0.6)

  local mine = Who(id, "known")
  if mine then
    tip:AddDoubleLine("Can make it", mine, 0.6, 0.9, 1, 0.6, 0.9, 1)
  else
    local could = Who(id, "canLearn")
    tip:AddDoubleLine("Nobody has learned it", could and ("could learn: " .. could) or "", 1, 0.5, 0.4, 0.7, 0.7, 0.7)
  end

  -- which of your characters already hold everything it takes (bags and bank, from each one's last scan)
  do
    local knows = {}
    local m = makers[id]
    for _, ck in ipairs((m and m.known) or {}) do knows[ck] = true end
    local ready, seen = {}, {}
    for ck in pairs(d.inventory or {}) do
      local ok, n = pcall(CP.CanMake, CP, ck, r.reagents)
      if ok and (n or 0) > 0 then
        local nm = CP.ShortName and CP.ShortName(ck) or ck
        if not seen[nm] then
          seen[nm] = true
          local mark = ck == CP.charKey and " (you)" or ""
          local note = knows[ck] and "|cff66ff66knows the recipe|r" or "|cff888888doesn't know the recipe|r"
          ready[#ready + 1] = { knows[ck] and 0 or 1, ("%s%s: %s, %d craft%s"):format(nm, mark, note, n, n == 1 and "" or "s") }
        end
      end
    end
    table.sort(ready, function(a, b) if a[1] ~= b[1] then return a[1] < b[1] end return a[2] < b[2] end)
    if #ready > 0 then
      tip:AddLine("Has all the materials:", 1, 0.82, 0)
      for _, x in ipairs(ready) do tip:AddLine("  " .. x[2], 1, 1, 1) end
    end
  end

  local total, complete = 0, true
  for _, rg in ipairs(r.reagents) do
    local unit, src, rid = CP:SlotCost(rg)
    local name = CP.ItemName(rid or rg.id)
    local left = ("  %dx %s"):format(rg.count, name)
    local rmk = Who(rid or rg.id, "known")
    if rmk then left = left .. "  |cff66ccff[" .. rmk .. " can make]|r" end
    if unit then
      local how = (src == "vendor" and "vendor") or (src == "made" and "made from raw") or "AH"
      tip:AddDoubleLine(left, ("%s each |cff888888(%s)|r  =  %s"):format(CP.Money(unit), how, CP.Money(unit * rg.count)), 1, 1, 1, 1, 1, 1)
      total = total + unit * rg.count
    else
      tip:AddDoubleLine(left, "|cff888888no price|r", 1, 1, 1, 1, 1, 1)
      complete = false
    end
  end
  if complete then
    local per = total / (r.yield or 1)
    tip:AddDoubleLine("Materials" .. ((r.yield or 1) ~= 1 and " (each)" or ""), CP.Money(per), 1, 0.82, 0, 1, 1, 1)
  else
    tip:AddDoubleLine("Materials", "|cff888888some have no price|r", 1, 0.82, 0, 1, 1, 1)
  end

  local PS = CP.PriceSrc
  local sellAt = PS.Get(id, "sell")
  local lowest = PS.Get(id, "last")
  if sellAt then
    tip:AddDoubleLine(PS.Label("sell"), CP.Money(sellAt) .. "  |cff888888(" .. CP.Money(math.floor(sellAt * (1 - cut) + 0.5)) .. " after the cut)|r", 1, 1, 1, 1, 1, 1)
    if lowest and lowest ~= sellAt then tip:AddDoubleLine("  " .. PS.Label("last"), CP.Money(lowest), 0.7, 0.7, 0.7, 0.7, 0.7, 0.7) end
  elseif lowest then
    tip:AddDoubleLine(PS.Label("last"), CP.Money(lowest) .. "  |cff888888(" .. CP.Money(math.floor(lowest * (1 - cut) + 0.5)) .. " after the cut)|r", 1, 1, 1, 1, 1, 1)
  else
    tip:AddDoubleLine(PS.Label("sell"), "|cff888888none listed|r", 1, 1, 1, 1, 1, 1)
  end
  local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local sell = fn and select(11, fn(id))
  if type(sell) == "number" and sell > 0 then
    tip:AddDoubleLine("Sells to a vendor", CP.Money(sell), 1, 1, 1, 1, 1, 1)
  end
  if d.vendor[id] then
    tip:AddDoubleLine("Vendor sells it for", CP.Money(d.vendor[id]), 1, 1, 1, 1, 1, 1)
  end
  local basisSell = sellAt or lowest
  if complete and basisSell then
    local net = basisSell * (1 - cut) * (r.yield or 1)
    tip:AddDoubleLine("Profit per craft", CP.Money(net - total), 1, 1, 1, 1, 1, 1)
    -- the same craft with every material bought as it is (no making the middle steps yourself), and with the
    -- materials gathered yourself (free, except what only a vendor sells)
    local bought, gathered, okB = 0, 0, true
    for _, rg in ipairs(r.reagents) do
      local bu, vu
      for _, rid in ipairs(rg.ids or { rg.id }) do
        local c = CP.DirectCost and CP:DirectCost(rid)
        if c and (not bu or c < bu) then bu = c end
        local v = d.vendor and d.vendor[rid]
        if v and (not vu or v < vu) then vu = v end
      end
      if bu then bought = bought + bu * rg.count else okB = false end
      gathered = gathered + (vu or 0) * rg.count
    end
    if okB then tip:AddDoubleLine("  Profit if the materials are bought", CP.Money(net - bought), 1, 1, 1, 1, 1, 1) end
    tip:AddDoubleLine("  Profit if the materials are gathered", CP.Money(net - gathered), 1, 1, 1, 1, 1, 1)
  end
end
