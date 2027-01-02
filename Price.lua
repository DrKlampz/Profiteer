local ADDON, CP = ...

-- One source of truth for auction house prices. Every window, tooltip and other add-on asks here, so the same item
-- never shows different numbers in different places. Only two prices are kept per item: the last scan and the average.
-- The public bases, each with one meaning and one label:
--   last       the cheapest listing at the last scan                      "Last scan"
--   average    the average price: the median of the last scans (3 or more), else the last scan   "Average price"
--   sell       what a finished item is valued at when it is sold: the lower of the next-lowest price and the
--              average, or the next-lowest price alone when the "current prices" setting is on    "Sells for"
--   buy        what it usually costs to buy: the average, else the last scan, or the vendor price if lower   "Usually buys for"
--   cost       what buying it right now costs: the vendor price or the last scan (a lone lowball listing is
--              costed at the next-lowest price)                           "Costs now"
-- Inside Profiteer the next-lowest price ("reference") and the market median also help the maths but are not shown.
-- Everything reads the data of the realm and ruleset you are on, so PvE and PvP realms are never mixed.
local P = {}
CP.PriceSrc = P

P.LABEL = {
  last = "Last scan", average = "Average price", reference = "Next-lowest price",
  sell = "Sells for", buy = "Usually buys for", cost = "Costs now",
}

local function Entry(id)
  local d = CP.db
  return d and d.prices and id and d.prices[id] or nil
end

local function Stats(id)
  local H = CP.History
  return H and H.Stats and H.Stats(id) or nil
end

local function Market(id, p)
  local st = Stats(id)
  if st and st.median and st.samples >= 3 then return st.median end
  return p and (p.ref or p.min) or nil
end

local function Basis(id, basis, p)
  if basis == "last" then return p and p.min
  elseif basis == "average" then
    local st = Stats(id)
    if st and st.median and st.samples >= 3 then return st.median end
    return p and p.min
  elseif basis == "reference" then return p and (p.ref or p.min)
  elseif basis == "market" then return Market(id, p)
  elseif basis == "sell" then
    local cur = p and p.ref
    if not cur then return nil end
    if CP.db.settings.priceBasis == "current" then return cur end
    local st = Stats(id)
    if st and st.median and st.samples >= 3 then return math.min(cur, st.median) end
    return cur
  elseif basis == "buy" then
    local v = CP.db.vendor and CP.db.vendor[id]
    local avg = Market(id, p)
    local st = Stats(id)
    if not (st and st.median and st.samples >= 3) then avg = p and p.min end
    if v and (not avg or v <= avg) then return v end
    return avg
  elseif basis == "cost" then
    return (CP:DirectCost(id))
  elseif basis == "live" then
    local v = CP.db.vendor and CP.db.vendor[id]
    local ah = p and p.min
    if v and (not ah or v <= ah) then return v end
    return ah
  end
  return nil
end

-- copper, and when it was scanned (nil for a vendor-only price)
function P.Get(id, basis)
  if not (CP.db and id) then return nil end
  local p = Entry(id)
  local v = Basis(id, basis or "market", p)
  return v, p and p.time or nil
end

-- the first basis that has an answer
function P.First(id, ...)
  for i = 1, select("#", ...) do
    local v, t = P.Get(id, (select(i, ...)))
    if v then return v, t, (select(i, ...)) end
  end
end

function P.Label(basis) return P.LABEL[basis] or basis end

-- the public face for other add-ons
local PUBLIC = { last = true, average = true, sell = true, buy = true, cost = true }
ProfiteerAPI = {
  version = 1,
  bases = { "last", "average", "sell", "buy", "cost" },
  Price = function(itemID, basis)
    if not PUBLIC[basis] then return nil end
    local ok, v, t = pcall(P.Get, tonumber(itemID), basis)
    if ok and v and v > 0 then return v, t end
    return nil
  end,
  Age = function(itemID)
    local p = Entry(tonumber(itemID))
    return p and p.time and (time() - p.time) or nil
  end,
  Has = function(itemID)
    local p = Entry(tonumber(itemID))
    return p ~= nil and (p.min ~= nil or p.ref ~= nil)
  end,
  Any = function() return CP.db ~= nil and CP.db.prices ~= nil and next(CP.db.prices) ~= nil end,
  Label = function(basis) return PUBLIC[basis] and P.LABEL[basis] or nil end,
  -- calls fn(itemID, copper, scanTime, listings) for every item that has a price on this basis (last scan by default)
  ForEach = function(fn, basis)
    basis = PUBLIC[basis or "last"] and (basis or "last") or "last"
    local d = CP.db
    if not (d and d.prices) then return end
    for id, p in pairs(d.prices) do
      if type(id) == "number" and type(p) == "table" then
        local v = P.Get(id, basis)
        if v and v > 0 then fn(id, v, p.time, p.n) end
      end
    end
  end,
}
