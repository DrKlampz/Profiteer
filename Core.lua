local ADDON, CP = ...
_G.Profiteer = CP

CP.version = "0.6.3"

------------------------------------------------------------------------
-- Saved variables (account-wide, so every alt sees the same data)
------------------------------------------------------------------------
local DEFAULTS = {
  tracker = {},    -- { goals = { {id,name,yield,reagents,want} } }: the Plan tracker window
  recipes = {},    -- [charKey][profession] = { recipe, ... }
  prices = {},     -- [itemID] = { min, ref, qty, n, time }
  vendor = {},     -- [itemID] = copper price per unit (seen at a vendor)
  names = {},      -- [itemID] = item name
  inventory = {},  -- [charKey] = { bags = {[id]=n}, bank = {[id]=n}, time }
  chars = {},      -- [charKey] = { class, seen }
  history = {},    -- [itemID] = { snapshot, ... }  (see History.lua)
  ledger = {},     -- [YYYY-MM-DD][category] = copper (see Ledger.lua)
  ledgerChars = {},-- [charKey][category] = copper, all time
  ledgerItems = {},-- [day][item name] = { n sold, g gross, c fees }
  worth = {},      -- [day][charKey] = { s = gold at first sight that day, e = latest }
  myAuctions = {}, -- [charKey] = { t, items = { {name, n, ask, sold} } }  what each character has listed
  listings = {},   -- [itemID] = { t, sigs }  last scan's listings, for sales tracking
  liveLadder = {}, -- [itemID] = { t, steps = { {unit price, listing size, how many} } }  the listings the last live price check saw
  lastScan = 0,
  sessions = 0,    -- how many times this file has been loaded (persistence check)
  settings = {
    ahCut = 0.05,          -- AH cut on a sale
    minProfit = 0,         -- copper
    levelResale = false,   -- Level up: rank crafts by materials only (true) counts what the finished item sells for
    minRoi = 20,           -- percent: "Buy up to" and the plan stop where the next craft returns less than this
    minListed = 3,         -- hide outputs with fewer units listed than this (one listing isn't a market)
    craftableOnly = false,
    learnedOnly = true,     -- true hides recipes no character has learned
    showUnlearned = true,   -- also list profitable recipes no character has learned yet
    hideLosses = false,     -- true hides crafts whose profit is below minProfit
    sortKey = "ratio",
    sortDesc = true,
    minimapHide = false,
    minimapAngle = 215,
    minimapOffset = 12,    -- pixels beyond the minimap edge
    minimapFree = false,   -- true after a Shift+drag (free placement)
    ahAutoOpen = false,    -- open the Profiteer panel automatically with the AH
    tracked = {},          -- [prof:itemID] = true, crafts pinned to the top
    priceBasis = "safe",   -- "safe" = min(current, 14-day median), or "current"
    minSales = 0,          -- hide crafts estimated to sell fewer than this per day
    tooltips = true,
    shiftTips = true,      -- item tooltips show one hint line until Shift is held
    deTips = true,         -- disenchant odds on weapon and armor tooltips
    deAdvice = true,       -- say on the tooltip whether to disenchant or sell on the auction house
    openTips = true,       -- what clams, crates, lockboxes and scrolls gave you before, on their tooltips
    recipeTips = true,     -- recipe item tooltips list which characters know the recipe
    autoOpenScan = true,   -- every time the AH opens: try a full scan, else price the starred crafts
    autoScanOpt = false,   -- scan when the AH opens (if data is older than 15 min); off by default, it made the game stutter
    autoLive = true,       -- run Live prices once when the Crafts tab is first shown after the AH opens
    rollOpt = false,       -- opt-in: while the AH is open, keep re-checking the prices that matter, oldest first (uses up auction house searches)
    scanAll = true,         -- keep price history for every item in the auction house, not just recipe items
    replicateUnit = "total",-- "total": scanned buyout is the whole stack's price; "unit": per unit
  },
}

local function CopyDefaults(dst, src)
  for k, v in pairs(src) do
    if type(v) == "table" then
      if type(dst[k]) ~= "table" then dst[k] = {} end
      CopyDefaults(dst[k], v)
    elseif dst[k] == nil then
      dst[k] = v
    end
  end
end

------------------------------------------------------------------------
-- Helpers
------------------------------------------------------------------------
function CP:Print(msg)
  DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99Profiteer:|r " .. tostring(msg))
end

function CP.ItemID(link)
  if not link or type(link) ~= "string" then return nil end
  return tonumber(link:match("item:(%d+)"))
end

-- The game's own name for an item (nil until the client has the item data).
function CP.RealItemName(id)
  local n
  if C_Item and C_Item.GetItemNameByID then n = C_Item.GetItemNameByID(id) end
  if not n and GetItemInfo then n = GetItemInfo(id) end
  if type(n) ~= "string" or n == "" then return nil end
  return n
end

-- Prefer the real item name. A recipe name ("Smelt Copper") is not an item name ("Copper Bar").
function CP.ItemName(id)
  local n = CP.RealItemName(id)
  if n then
    if CP.db and CP.db.names[id] ~= n then CP.db.names[id] = n end
    return n
  end
  n = CP.db and CP.db.names[id]
  if not n and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
  return n or ("item " .. id)
end

-- Record the real name for an item and rename any saved craft that produces it.
function CP.ApplyItemName(id, real)
  if not (CP.db and real) then return end
  CP.db.names[id] = real
  for _, profs in pairs(CP.db.recipes) do
    for _, recs in pairs(profs) do
      for _, r in ipairs(recs) do
        if r.id == id and r.name ~= real then
          r.rname = r.rname or r.name
          r.name = real
        end
      end
    end
  end
end

-- Make sure every item we care about has its real name, and ask the client for any it lacks.
function CP.WarmNames()
  if not CP.db then return end
  local want = {}
  for _, profs in pairs(CP.db.recipes) do
    for _, recs in pairs(profs) do
      for _, r in ipairs(recs) do
        want[r.id] = true
        for _, rg in ipairs(r.reagents or {}) do
          for _, id in ipairs(rg.ids or { rg.id }) do want[id] = true end
        end
      end
    end
  end
  for id in pairs(want) do
    local real = CP.RealItemName(id)
    if real then
      CP.ApplyItemName(id, real)
    elseif C_Item and C_Item.RequestLoadItemDataByID then
      pcall(C_Item.RequestLoadItemDataByID, id)
    end
  end
end

-- Match a saved recipe against a search string: 2 = exact, 1 = partial, 0 = none.
-- Matches the item name and the recipe's own name ("Smelt Copper" finds Copper Bar).
function CP.RecipeMatch(r, query)
  local a = (r.name or ""):lower()
  local b = (r.rname or ""):lower()
  if a == query or b == query then return 2 end
  if a:find(query, 1, true) or b:find(query, 1, true) then return 1 end
  return 0
end

function CP.ShortName(charKey)
  return (charKey:match("^(.-)%-") or charKey)
end

function CP.Money(copper)
  if not copper then return "|cff888888--|r" end
  local neg = copper < 0
  local c = math.abs(math.floor(copper + 0.5))
  local g = math.floor(c / 10000)
  local s = math.floor((c % 10000) / 100)
  local cc = c % 100
  local t = ""
  if g > 0 then t = t .. g .. "|cffffd700g|r " end
  if g > 0 or s > 0 then t = t .. s .. "|cffc7c7cfs|r " end
  t = t .. cc .. "|cffeda55fc|r"
  if neg then t = "|cffff4040-|r" .. t end
  return t
end

-- Money as plain text (no colour codes), for copyable windows
function CP.MoneyPlain(copper)
  if not copper then return "?" end
  local neg = copper < 0
  local c = math.abs(math.floor(copper + 0.5))
  local g = math.floor(c / 10000)
  local s = math.floor((c % 10000) / 100)
  local cc = c % 100
  local t = ""
  if g > 0 then t = g .. "g " end
  if g > 0 or s > 0 then t = t .. s .. "s " end
  t = t .. cc .. "c"
  return (neg and "-" or "") .. t
end

function CP.Age(t)
  if not t or t == 0 then return "never" end
  local d = time() - t
  if d < 90 then return "just now" end
  if d < 3600 then return math.floor(d / 60) .. "m ago" end
  if d < 86400 then return math.floor(d / 3600) .. "h ago" end
  return math.floor(d / 86400) .. "d ago"
end

-- Register an event without dying if this client doesn't know it
function CP.Register(frame, event)
  return pcall(frame.RegisterEvent, frame, event)
end

-- Error capture: a failing handler never spams the default error popup;
-- it is stored for /pf errors so it can be pasted for debugging.
CP.errors = {}
function CP.RecordError(label, err)
  if CP.Issue then CP.Issue("lua", label, err) end
  table.insert(CP.errors, 1, label .. ": " .. tostring(err))
  while #CP.errors > 10 do table.remove(CP.errors) end
  if not CP.errorAnnounced then
    CP.errorAnnounced = true
    CP:Print("Something failed in " .. label .. ". Type /pf errors to see details.")
  end
end

function CP.Safe(label, fn)
  return function(...)
    local ok, err = pcall(fn, ...)
    if not ok then CP.RecordError(label, err) end
  end
end

-- Watchdog: run fn as usual; when one call takes longer than 120 ms, note it in the health log (which step, how long),
-- so a game stall leaves something to look at
local slowAt = {}
function CP.Slow(label, fn)
  return function(...)
    local t0 = debugprofilestop()
    local a, b, c, d = fn(...)
    local ms = debugprofilestop() - t0
    if ms > 120 and CP.Issue then
      local now = time()
      if not slowAt[label] or now - slowAt[label] > 60 then
        slowAt[label] = now
        CP.Issue("note", "slow step", ("%s took %d ms"):format(label, ms))
      end
    end
    return a, b, c, d
  end
end

-- Tiny timer (doesn't rely on C_Timer)
local timers = {}
local timerFrame = CreateFrame("Frame")
timerFrame:SetScript("OnUpdate", function(_, elapsed)
  for i = #timers, 1, -1 do
    local t = timers[i]
    t.left = t.left - elapsed
    if t.left <= 0 then
      table.remove(timers, i)
      local ok, err = pcall(t.fn)
      if not ok then CP.RecordError("timer", err) end
    end
  end
end)
function CP.After(delay, fn)
  timers[#timers + 1] = { left = delay, fn = fn }
end

------------------------------------------------------------------------
-- Separate data sets per realm (so a PvP realm and a PvE realm never mix prices or characters)
------------------------------------------------------------------------
-- Everything about the auction house and your characters is kept per realm, inside ProfiteerDB.sets[realm].
-- Settings, the look, item names and vendor prices stay shared. CP.db is a thin view onto the right set,
-- so the rest of the add-on keeps reading CP.db.prices, CP.db.chars and so on unchanged.
local REALM_KEYS = {
  tracker = true, recipes = true, unlearned = true, prices = true, inventory = true, chars = true, history = true,
  ledger = true, ledgerChars = true, ledgerItems = true, ledgerDC = true, worth = true,
  myAuctions = true, mailGold = true, rnames = true, listings = true, liveLadder = true, lastScan = true, lastReplicate = true, lastScanAH = true,
}
local CHAR_KEYED = { "recipes", "unlearned", "inventory", "chars", "myAuctions", "mailGold", "ledgerChars", "rnames" }
local DAY_KEYED_BY_CHAR = { "worth", "ledgerDC" }   -- [day][charKey]

local function RealmOf(charKey) return type(charKey) == "string" and charKey:match("^[^%-]*%-(.+)$") or nil end

function CP.RealmMode(realm)
  realm = realm or CP.realm or ""
  if realm:find("PvP", 1, true) then return "PvP" end
  if realm:find("PvE", 1, true) then return "PvE" end
  return nil
end

-- Older versions saved a character with a first and last name (like "Dr Flamel") under just the first
-- word ("Dr"). The full name was remembered in rosterNames, so fold the short entry into the real one.
local function MergeInto(dst, src)
  if type(dst) ~= "table" or type(src) ~= "table" then return dst end
  for k, v in pairs(src) do if dst[k] == nil then dst[k] = v end end
  return dst
end

local function FixSplitNames(raw)
  local names = raw.setsDone and type(raw.rosterNames) == "table" and raw.rosterNames or nil
  if not names then return end
  local fixes = {}
  for old, full in pairs(names) do
    if type(old) == "string" and type(full) == "string" then
      local first, realm = old:match("^(.-)%-(.+)$")
      if first and first ~= full and full:sub(1, #first + 1) == first .. " " then fixes[old] = full .. "-" .. realm end
    end
  end
  if next(fixes) == nil then return end
  for _, set in pairs(raw.sets or {}) do
    if type(set) == "table" then
      for _, key in ipairs(CHAR_KEYED) do
        local t = set[key]
        if type(t) == "table" then
          for old, new in pairs(fixes) do
            if t[old] ~= nil then
              if t[new] == nil then t[new] = t[old] else t[new] = MergeInto(t[new], t[old]) end
              t[old] = nil
            end
          end
        end
      end
      for _, key in ipairs(DAY_KEYED_BY_CHAR) do
        local t = set[key]
        if type(t) == "table" then
          for _, row in pairs(t) do
            if type(row) == "table" then
              for old, new in pairs(fixes) do
                if row[old] ~= nil then
                  if row[new] == nil then row[new] = row[old] end
                  row[old] = nil
                end
              end
            end
          end
        end
      end
    end
  end
  for old in pairs(fixes) do names[old] = nil end
end

-- The realm the game reports right now, or nil while it still reports nothing (which it does early after login
-- on some realms). Unlike RealmFallback this never guesses.
local function KnownRealm()
  -- only the real realm name counts: the normalized name has no spaces, and the second value of
  -- UnitName/UnitFullName is the rest of a two-part character name (Garblauhn Deez), not a realm
  local r = GetRealmName and GetRealmName()
  if type(r) == "string" and r ~= "" then return r end
  return nil
end

-- Realm names the game has really reported (GetRealmName), remembered across sessions. A data set only counts as a
-- real realm if it is in this list; stray one-word sets made from part of a character name never are.
local function SeenRealms(raw)
  if type(raw.realmsSeen) ~= "table" then
    local seen = {}
    -- first time: the realms with spaces in their names (CAMWOW US2 Realm 1 PvE) are real, character-name leftovers never have them
    for k in pairs(type(raw.sets) == "table" and raw.sets or {}) do
      if type(k) == "string" and k:find(" ", 1, true) and not k:find("^Unknown") then seen[k] = true end
    end
    raw.realmsSeen = seen
  end
  return raw.realmsSeen
end

local function RealmFallback(raw)
  local seen = SeenRealms(raw)
  local r = GetRealmName and GetRealmName()
  if type(r) == "string" and r ~= "" then raw.lastRealm = r seen[r] = true return r end
  -- the game doesn't know the realm yet: use the one remembered from last time, but only if it is a real one
  local lr = raw.lastRealm
  if type(lr) == "string" and seen[lr] then return lr end
  local best
  for k, v in pairs(raw.sets or {}) do
    if type(k) == "string" and seen[k] and type(v) == "table" and next(v) ~= nil then
      if not best or (type(v.prices) == "table" and next(v.prices) ~= nil) then best = k end
    end
  end
  return best or "Unknown realm"
end

local function BindRealm(raw)
  raw.sets = raw.sets or {}
  local realm = RealmFallback(raw)
  local sets = raw.sets
  local function Set(r) sets[r] = sets[r] or {} return sets[r] end

  -- one-time move of the older single data set into per-realm sets
  if not raw.setsDone then
    local count = {}
    for k in pairs(type(raw.chars) == "table" and raw.chars or {}) do local r = RealmOf(k) if r then count[r] = (count[r] or 0) + 1 end end
    if next(count) == nil then for k in pairs(type(raw.recipes) == "table" and raw.recipes or {}) do local r = RealmOf(k) if r then count[r] = (count[r] or 0) + 1 end end end
    local home, best = realm, -1
    for r, n in pairs(count) do if n > best then home, best = r, n end end   -- prices and totals had no realm: they go to the realm you used most
    for _, key in ipairs(CHAR_KEYED) do
      local old = raw[key]
      if type(old) == "table" then
        for ck, v in pairs(old) do local t = Set(RealmOf(ck) or home) t[key] = t[key] or {} t[key][ck] = v end
        raw[key] = nil
      end
    end
    for _, key in ipairs(DAY_KEYED_BY_CHAR) do
      local old = raw[key]
      if type(old) == "table" then
        for day, row in pairs(old) do
          if type(row) == "table" then
            for ck, v in pairs(row) do
              local t = Set(RealmOf(ck) or home) t[key] = t[key] or {} t[key][day] = t[key][day] or {} t[key][day][ck] = v
            end
          end
        end
        raw[key] = nil
      end
    end
    for key in pairs(REALM_KEYS) do
      if raw[key] ~= nil then
        local t = Set(home)
        if t[key] == nil then t[key] = raw[key] end
        raw[key] = nil
      end
    end
    raw.setsDone = true
    CP.splitNote = home
  end

  local set
  local function Use(r)
    set = Set(r)
    CP.realm, CP.mode = r, CP.RealmMode(r)
    for k, v in pairs(DEFAULTS) do
      if REALM_KEYS[k] then
        if set[k] == nil then if type(v) == "table" then set[k] = {} else set[k] = v end end
      end
    end
  end
  Use(realm)
  CP.rawdb = raw
  -- the data set is picked when the add-on loads, but the game may not know the realm yet then and a guess can be
  -- the wrong realm (a PvE character landing in the PvP data). Called again once the realm is known.
  function CP.CheckRealm()
    local r = KnownRealm()
    if not r then return false end
    raw.lastRealm = r
    SeenRealms(raw)[r] = true
    if r ~= CP.realm then
      local from = CP.realm
      Use(r)
      return true, from
    end
    return false
  end
  return setmetatable({}, {
    __index = function(_, k) if REALM_KEYS[k] then return set[k] end return raw[k] end,
    __newindex = function(_, k, v) if REALM_KEYS[k] then set[k] = v else raw[k] = v end end,
  })
end


------------------------------------------------------------------------
-- Init
------------------------------------------------------------------------
local f = CreateFrame("Frame")
CP.Register(f, "ADDON_LOADED")
CP.Register(f, "PLAYER_LOGIN")
CP.Register(f, "PLAYER_ENTERING_WORLD")
CP.Register(f, "ITEM_DATA_LOAD_RESULT")
f:SetScript("OnEvent", CP.Safe("init", function(_, event, arg1, arg2)
  if event == "ADDON_LOADED" and arg1 == ADDON then
    ProfiteerDB = ProfiteerDB or {}
    do
      local shared = {}
      for k, v in pairs(DEFAULTS) do if not REALM_KEYS[k] then shared[k] = v end end
      pcall(FixSplitNames, ProfiteerDB)
      CP.db = BindRealm(ProfiteerDB)
      CopyDefaults(ProfiteerDB, shared)
    end
    CP.db.sessions = (CP.db.sessions or 0) + 1
    CP.db.created = CP.db.created or time()
    -- schema 2: earlier versions read scanned prices as per-unit when they are
    -- per-stack totals, so stored prices, history and sales data are wrong.
    if (CP.db.schema or 0) < 2 then
      CP.db.settings.replicateUnit = "total"
      CP.db.prices, CP.db.history, CP.db.listings, CP.db.liveLadder = {}, {}, {}, {}
      CP.db.lastScan, CP.db.lastReplicate = 0, 0
      CP.db.schema = 2
      CP.migrated = true
    end
    -- schema 3: a single listing is not a market price, so the default filter is 3 units
    if (CP.db.schema or 0) < 3 then
      if CP.db.settings.minListed == 1 then CP.db.settings.minListed = 3 end
      CP.db.schema = 3
    end
    -- the default for "only advise buying while each craft returns at least" is 20% now; a saved 10% was the old default
    if not CP.db.settings.roi20 then
      CP.db.settings.roi20 = true
      if CP.db.settings.minRoi == 10 then CP.db.settings.minRoi = 20 end
    end
    -- only the last scan and the average are kept per item now: drop the saved highest price and listing average
    if not CP.db.priceTrim then
      CP.db.priceTrim = true
      for _, e in pairs(CP.db.prices or {}) do
        if type(e) == "table" then e.max = nil e.avg = nil end
      end
    end
    -- schema 4: earlier versions saved recipe names as item names ("Smelt Copper" for Copper Bar).
    -- Drop the saved names; WarmNames rebuilds them from the game's real item names.
    if (CP.db.schema or 0) < 4 then
      CP.db.names = {}
      CP.db.schema = 4
    end
  elseif event == "ITEM_DATA_LOAD_RESULT" then
    if CP.db and arg1 and arg2 ~= false then
      -- every add-on's item requests land here, so this runs constantly; do the recipe walk once per item
      -- and only re-rank every craft while something that shows the ranking is open (it redraws when opened)
      CP.namesApplied = CP.namesApplied or {}
      local real = not CP.namesApplied[arg1] and CP.RealItemName(arg1)
      if real then
        CP.namesApplied[arg1] = true
        CP.ApplyItemName(arg1, real)
        if not CP.nameRefreshQueued then
          CP.nameRefreshQueued = true
          CP.After(3, function()
            CP.nameRefreshQueued = false
            local open = (CP.UI and CP.UI.frame and CP.UI.frame:IsShown()) or (AuctionHouseFrame and AuctionHouseFrame:IsShown())
            if open then CP:Refresh() else CP.invStale = true end
          end)
        end
      end
    end
  elseif event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
    if event == "PLAYER_ENTERING_WORLD" and not (CP.db and CP.charKey) then return end
    local switched = CP.CheckRealm and CP.CheckRealm()
    if event == "PLAYER_ENTERING_WORLD" and not switched then return end
    do
      local first, second = UnitName("player")
      local name = first
      if type(second) == "string" and second ~= "" and not first:find(" ", 1, true) and second ~= GetRealmName() and second ~= (GetNormalizedRealmName and GetNormalizedRealmName()) then
        name = first .. " " .. second
      end
      CP.charKey = name .. "-" .. (CP.realm or RealmFallback(CP.rawdb or {}))
    end
    local _, class = UnitClass("player")
    CP.db.chars[CP.charKey] = { class = class, seen = time() }
    if CP.splitNote then
      CP:Print(("Prices and characters are now kept separately for each realm (%s). Your existing data went to %s; other realms start fresh."):format(CP.mode or CP.realm, CP.splitNote))
    end
    if CP.migrated then
      CP:Print("Earlier versions misread AH prices, so old price data was cleared. Open the Auction House to rescan.")
    end
    CP.After(3, CP.WarmNames)
    if switched and CP.Refresh then pcall(CP.Refresh, CP) end
  end
end))

------------------------------------------------------------------------
-- Diagnostics
------------------------------------------------------------------------
local function Count(t) local n = 0; for _ in pairs(t) do n = n + 1 end; return n end

local function Debug(arg)
  if arg == "rows" then
    if not (C_AuctionHouse and C_AuctionHouse.GetNumReplicateItems) then CP:Print("No replicate API."); return end
    local n = C_AuctionHouse.GetNumReplicateItems() or 0
    CP:Print("Replicate rows held by the client: " .. n .. " (run a scan first)")
    for i = 0, math.min(n - 1, 5) do
      local name, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, id = C_AuctionHouse.GetReplicateItemInfo(i)
      CP:Print(("  [%d] item %s count=%s buyout=%s"):format(i, tostring(id), tostring(count), tostring(buyout)))
    end
    CP:Print("Buyout is the stack's total price; Profiteer divides by count to get the per-unit price.")
    return
  end

  local version, build, _, iface = GetBuildInfo()
  CP:Print(("Profiteer %s | client %s (%s) interface %s"):format(CP.version, tostring(version), tostring(build), tostring(iface)))
  local function has(label, ok) CP:Print(("  %-34s %s"):format(label, ok and "yes" or "MISSING")) end
  has("C_TradeSkillUI.GetAllRecipeIDs", C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs)
  has("C_TradeSkillUI.GetRecipeSchematic", C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic)
  has("C_AuctionHouse.ReplicateItems", C_AuctionHouse and C_AuctionHouse.ReplicateItems)
  has("C_AuctionHouse.GetReplicateItemInfo", C_AuctionHouse and C_AuctionHouse.GetReplicateItemInfo)
  has("C_Container", C_Container)
  has("TooltipDataProcessor", TooltipDataProcessor)
  has("AuctionHouseFrame", AuctionHouseFrame)
  CP:Print(("Data: %d characters, %d priced items, %d items with history, last scan %s"):format(
    Count(CP.db.chars), Count(CP.db.prices), Count(CP.db.history), CP.Age(CP.db.lastScan)))
  CP:Print(("Saved data loaded %d time(s) since %s. If this stays at 1 after relogging, the client isn't restoring SavedVariables."):format(
    CP.db.sessions or 0, date and date("%Y-%m-%d %H:%M", CP.db.created) or "?"))
  CP:Print("/pf debug rows prints raw AH scan rows. /pf errors lists captured errors.")
end

------------------------------------------------------------------------
-- /pf why <craft>: shows exactly how one craft's numbers are built
------------------------------------------------------------------------
local function Explain(query)
  query = (query or ""):lower()
  if query == "" then CP:Print("usage: /pf why <craft name>   e.g. /pf why bolt of linen cloth"); return end

  local best, bestChar, bestProf, exact
  for charKey, profs in pairs(CP.db.recipes) do
    for prof, recs in pairs(profs) do
      for _, r in ipairs(recs) do
        local m = CP.RecipeMatch(r, query)
        if m == 2 then best, bestChar, bestProf, exact = r, charKey, prof, true; break end
        if m == 1 and not best then best, bestChar, bestProf = r, charKey, prof end
      end
      if exact then break end
    end
    if exact then break end
  end
  if not best then CP:Print("No captured recipe matches '" .. query .. "'. Try /pf chars.") return end

  local L = {}
  local function add(s) L[#L + 1] = s end
  local M = CP.MoneyPlain
  local p = CP.db.prices[best.id]
  add(("%s (item %d), makes %s, known by %s (%s)"):format(best.name, best.id, tostring(best.yield), CP.ShortName(bestChar), bestProf))
  add(("  sells: lowest %s | reference %s | %s units in %s listings | price used %s"):format(
    p and p.min and M(p.min) or "none", p and p.ref and M(p.ref) or "none", tostring(p and p.qty or 0), tostring(p and p.n or 0),
    CP:SellPrice(best.id) and M(CP:SellPrice(best.id)) or "none"))
  local total = 0
  for _, rg in ipairs(best.reagents) do
    local ids = rg.ids or { rg.id }
    add(("  reagent: %dx, %d item option(s)"):format(rg.count, #ids))
    for _, id in ipairs(ids) do
      local ip = CP.db.prices[id]
      add(("    item %d %s: AH lowest %s | ref %s | %s units in %s listings | vendor %s"):format(
        id, CP.ItemName(id), ip and ip.min and M(ip.min) or "none", ip and ip.ref and M(ip.ref) or "none",
        tostring(ip and ip.qty or 0), tostring(ip and ip.n or 0), CP.db.vendor[id] and M(CP.db.vendor[id]) or "none"))
    end
    local c, src, id = CP:SlotCost(rg)
    if c then total = total + c * rg.count end
    add(("    -> counted: %s at %s each (%s)"):format(CP.ItemName(id), c and M(c) or "no price", src or "no price"))
  end
  add("  total material cost: " .. M(total))
  CP.Report.Open("Why: " .. best.name, L, "Ctrl+C copies this. Scroll with the mouse wheel.")
end

------------------------------------------------------------------------
-- Slash commands
------------------------------------------------------------------------
local function PrintHelp()
  local s = CP.db.settings
  CP:Print("commands:")
  CP:Print("  /pf                  toggle the results window")
  CP:Print("  /pf scan             full AH scan (AH must be open; limited to about one per 15 min, /pf scan force overrides)")
  CP:Print("  /pf top              print the top 10 crafts to chat")
  CP:Print("  /pf chars            every character Profiteer knows, with recipes and bag age")
  CP:Print("  /pf forget <name>    remove a deleted or unwanted character's data")
  CP:Print("  /pf cut <percent>    AH cut (now " .. (s.ahCut * 100) .. "%)")
  CP:Print("  /pf minprofit <gold> hide crafts below this profit")
  CP:Print("  /pf minlisted <n>    hide outputs with fewer than n units listed (now " .. s.minListed .. ")")
  CP:Print("  /pf minsales <n>     hide crafts estimated to sell fewer than n per day")
  CP:Print("  /pf basis safe|current  price basis for sales (now " .. s.priceBasis .. ")")
  CP:Print("  /pf rolling on|off   keep re-checking prices while the AH is open (now " .. ((s.rollOpt == true) and "on" or "off") .. ")")
  CP:Print("  /pf autoscan manual|open|2|4|8|16  when to scan on opening the AH: by hand, every time, or when the last scan is that many hours old (now " .. tostring(CP.Scanner and CP.Scanner.ScanMode and CP.Scanner.ScanMode() or "open") .. ")")
  CP:Print("  /pf unit total|unit  is a scanned buyout the whole stack's price (normal) or per unit? (now " .. s.replicateUnit .. ")")
  CP:Print("  /pf tooltip          toggle AH info on item tooltips")
  CP:Print("  /pf ahopen on|off    open the Profiteer panel automatically with the AH (now " .. (s.ahAutoOpen and "on" or "off") .. ")")
  CP:Print("  /pf ahbutton         reset the AH window button to its default spot (drag it to move it)")
  CP:Print("  /pf minimap          show / hide the minimap button")
  CP:Print("  /pf minimap radius <n>  push the button further out (now " .. (s.minimapOffset or 12) .. ")   /pf minimap reset")
  CP:Print("  /pf shop [tracked]   send the materials for the top 10 (or your tracked) crafts to the AH search")
  CP:Print("  /pf tracker          open the plan tracker (what you still need across all characters)")
  CP:Print("  /pf track <craft>    pin / unpin a craft at the top of the list (or right-click its row)")
  CP:Print("  /pf ledger [today|week|month|all]  open the Ledger tab (gold in and out)   /pf ledger text  copyable version   /pf ledger log  last recorded changes   /pf ledger reset")
  CP:Print("  /pf missing          list the crafts left out for lack of prices, and why")
  CP:Print("  /pf why <craft>      show how one craft's cost and price were worked out")
  CP:Print("  /pf report           copyable diagnostic report (use this when something's wrong)")
  CP:Print("  /pf postdebug        copyable details from the last failed auction post")
  CP:Print("  /pf debug [rows]     client/API diagnostics   /pf errors   captured errors")
  CP:Print("  /pf reset prices     wipe price data and history")
end

SLASH_PROFITEER1 = "/profiteer"
SLASH_PROFITEER2 = "/pf"
SlashCmdList["PROFITEER"] = function(msg)
  if not CP.db then return end
  local cmd, arg = (msg or ""):match("^(%S*)%s*(.-)$")
  cmd = cmd:lower()
  arg = arg:lower()
  local s = CP.db.settings

  if cmd == "" then
    CP.UI.Toggle()
  elseif cmd == "tracker" then
    CP.Tracker.Toggle()
  elseif cmd == "level" then
    CP.Leveling.Toggle()
  elseif cmd == "scan" then
    CP.Scanner:Start(arg == "force")
  elseif cmd == "top" then
    local results = CP:BuildResults()
    local lines = {}
    if #results == 0 then
      lines[1] = "No results yet. Capture recipes and scan the AH first."
    else
      local n = math.min(25, #results)
      lines[1] = ("Top %d of %d crafts, sorted by %s:"):format(n, #results, s.sortKey)
      lines[2] = ""
      for i = 1, n do
        local g = results[i]
        local who = {}
        for _, k in ipairs(g.chars) do who[#who + 1] = CP.ShortName(k) end
        lines[#lines + 1] = ("%d. %s | %s | cost %s | sells %s net | profit %s | ROI %d%% | listed %d | sold/day %s"):format(
          i, g.name, table.concat(who, ", "), CP.MoneyPlain(g.cost), CP.MoneyPlain(g.revenue),
          CP.MoneyPlain(g.profit), math.floor(g.ratio * 100 + 0.5), g.listed,
          g.perDay and ("%.1f"):format(g.perDay) or "?")
      end
    end
    CP.Report.Open("Top crafts", lines, "Ctrl+C copies the list. Scroll with the mouse wheel.")
  elseif cmd == "chars" then
    -- every character Profiteer has seen, with what it knows about each
    local seen = {}
    for k in pairs(CP.db.chars) do seen[k] = true end
    for k in pairs(CP.db.recipes) do seen[k] = true end
    local lines = {}
    for charKey in pairs(seen) do
      local parts = {}
      for prof, list in pairs(CP.db.recipes[charKey] or {}) do parts[#parts + 1] = prof .. " " .. #list end
      table.sort(parts)
      local inv = CP.db.inventory[charKey]
      lines[#lines + 1] = ("%s: %s | bags seen %s"):format(CP.ShortName(charKey),
        #parts > 0 and table.concat(parts, ", ") or "no recipes yet (open its profession windows)",
        inv and CP.Age(inv.time) or "never")
    end
    table.sort(lines)
    if #lines == 0 then lines[1] = "No characters yet." end
    CP.Report.Open("Characters", lines, "Ctrl+C copies the list. Scroll with the mouse wheel.")
  elseif cmd == "shop" then
    CP.Shop.Command(arg)
  elseif cmd == "track" then
    CP.Shop.TrackByName(msg:match("^%S*%s*(.-)$"))
  elseif cmd == "forget" then
    local target, removed = arg, 0
    if target == "" then CP:Print("usage: /pf forget <character name>") else
      for _, tbl in ipairs({ CP.db.recipes, CP.db.unlearned or {}, CP.db.inventory, CP.db.chars, CP.db.rnames or {} }) do
        for k in pairs(tbl) do
          if CP.ShortName(k):lower() == target then tbl[k] = nil; removed = removed + 1 end
        end
      end
      CP:Print(removed > 0 and ("Removed " .. target .. " from Profiteer.") or ("No saved data for " .. target .. "."))
      CP:Refresh()
    end
  elseif cmd == "cut" then
    local v = tonumber(arg)
    if v and v >= 0 and v < 100 then s.ahCut = v / 100; CP:Print("AH cut set to " .. v .. "%"); CP:Refresh()
    else CP:Print("usage: /pf cut 5") end
  elseif cmd == "minprofit" then
    local v = tonumber(arg)
    if v then s.minProfit = v * 10000; s.hideLosses = true; CP:Print("Min profit set to " .. v .. "g"); CP:Refresh()
    else CP:Print("usage: /pf minprofit 2") end
  elseif cmd == "minlisted" then
    local v = tonumber(arg)
    if v then s.minListed = v; CP:Print("Min listings set to " .. v); CP:Refresh()
    else CP:Print("usage: /pf minlisted 3") end
  elseif cmd == "minsales" then
    local v = tonumber(arg)
    if v then s.minSales = v; CP:Print("Min sales/day set to " .. v .. " (unknown rates always shown)"); CP:Refresh()
    else CP:Print("usage: /pf minsales 2") end
  elseif cmd == "basis" then
    if arg == "safe" or arg == "current" then s.priceBasis = arg; CP:Print("Price basis: " .. arg); CP:Refresh()
    else CP:Print("usage: /pf basis safe|current (now " .. s.priceBasis .. ")") end
  elseif cmd == "sound" then
    if CP.Kaching then CP.Kaching.Command(arg) end
  elseif cmd == "scantest" then
    if CP.Scanner and CP.Scanner.RawTest then CP.Scanner.RawTest() end
  elseif cmd == "scanall" then
    if arg == "on" or arg == "off" then s.scanAll = (arg == "on"); CP:Print("Whole-AH history " .. arg .. ". Applies from the next scan.")
    else CP:Print("usage: /pf scanall on|off  (now " .. (s.scanAll ~= false and "on" or "off") .. ")") end
  elseif cmd == "rolling" then
    if arg == "on" or arg == "off" then s.rollOpt = (arg == "on"); CP:Print("Rolling price refresh " .. arg); if s.rollOpt and CP.Live then CP.Live.RollStart() end
    else CP:Print("usage: /pf rolling on|off (now " .. ((s.rollOpt == true) and "on" or "off") .. "; refreshed so far this session: " .. ((CP.Live and CP.Live.roll and CP.Live.roll.count) or 0) .. ")") end
  elseif cmd == "autoscan" then
    if arg == "on" then arg = "open" elseif arg == "off" then arg = "manual" end
    if arg == "manual" or arg == "open" or arg == "2" or arg == "4" or arg == "8" or arg == "16" then s.scanEvery = tonumber(arg) or arg; CP:Print("Auto-scan: " .. arg)
    else CP:Print("usage: /pf autoscan manual|open|2|4|8|16") end
  elseif cmd == "unit" then
    if arg == "unit" or arg == "total" then s.replicateUnit = arg; CP:Print("Scanned buyout treated as " .. (arg == "unit" and "per unit" or "the stack's total") .. ". Rescan to apply.")
    else CP:Print("usage: /pf unit total|unit (now " .. s.replicateUnit .. ")") end
  elseif cmd == "tooltip" then
    s.tooltips = not s.tooltips
    CP:Print("Item tooltips " .. (s.tooltips and "on" or "off") .. ".")
  elseif cmd == "ahopen" then
    if arg == "on" or arg == "off" then s.ahAutoOpen = (arg == "on"); CP:Print("Open with the AH: " .. arg)
    else CP:Print("usage: /pf ahopen on|off (now " .. (s.ahAutoOpen and "on" or "off") .. ")") end
  elseif cmd == "ahbutton" then
    CP.UI.ResetAHButton(); CP.UI.ResetWindow()
    CP:Print("AH button moved back to its default spot. Drag it to place it elsewhere.")
  elseif cmd == "minimap" then
    CP.Minimap.Command(arg)
  elseif cmd == "debug" then
    Debug(arg)
  elseif cmd == "postdebug" then
    if CP.AHSelling and CP.AHSelling.PostDebug then CP.AHSelling.PostDebug()
    else CP:Print("Auction selling diagnostics are unavailable.") end
  elseif cmd == "report" then
    CP.Report.Show()
  elseif cmd == "missing" then
    CP:BuildResults()
    local list = CP.skippedList or {}
    local lines = {}
    if #list == 0 then
      lines[1] = "Every captured craft has prices."
    else
      lines[1] = #list .. " craft(s) left out of the ranking for lack of prices:"
      lines[2] = ""
      for _, l in ipairs(list) do lines[#lines + 1] = l end
    end
    CP.Report.Open("Crafts left out", lines, "Ctrl+C copies the list. Scroll with the mouse wheel.")
  elseif cmd == "why" then
    Explain(msg:match("^%S*%s*(.-)$"))
  elseif cmd == "errors" then
    if #CP.errors == 0 then CP:Print("No errors captured this session.") end
    for i, e in ipairs(CP.errors) do CP:Print(i .. ". " .. e) end
  elseif cmd == "ledger" or cmd == "gold" then
    local sub, rest = arg:match("^(%S*)%s*(.-)$")
    if sub == "reset" then CP.Ledger.Reset() CP:Print("Gold ledger cleared.")
    elseif sub == "text" then CP.Ledger.Show(rest)
    elseif sub == "log" then CP.Report.Open("Ledger log", CP.Ledger.LogLines(), "Column 3 is the category, column 4 is what you were doing (ah, mail, merchant...). Ctrl+C copies this.")
    else
      -- open the Profiteer window on its Ledger tab
      if sub == "today" or sub == "week" or sub == "month" or sub == "all" then CP.Ledger.period = sub end
      CP.UI.Create()
      CP.UI.SetTab("ledger")
      CP.UI.frame:Show()
    end
  elseif cmd == "reset" and arg == "prices" then
    CP.db.prices = {}
    CP.db.history = {}
    CP.db.listings = {}
    CP.db.liveLadder = {}
    CP.db.lastScan = 0
    CP:Print("Price data and history cleared.")
    CP:Refresh()
  else
    PrintHelp()
  end
end
