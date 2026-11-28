local ADDON, CP = ...

-- Captures every recipe you know, per character, whenever a profession window
-- opens. Uses the modern C_TradeSkillUI API (what WoW Forever runs); falls
-- back to the old GetTradeSkill* API if that's all the client has.
--
-- Each recipe: { id = output item, name, yield, reagents = { { ids = {itemID,..}, count } } }
-- A reagent slot can list several item IDs (e.g. quality tiers); the analyzer
-- prices the slot using the cheapest one.

local capturing, pending = false, false
local ignoreUntil = 0


------------------------------------------------------------------------
-- Stale-window guard. When a profession window opens, the game can still be listing the PREVIOUS profession's
-- recipes for a moment while already naming the new profession. That saved First Aid's recipes under Enchanting
-- (and the real Enchanting list was lost). A list that is the same as another profession's saved list for this
-- character is the old window's, so it is not saved; the capture is retried a moment later instead.
------------------------------------------------------------------------
local function KeyOf(r) return tostring(r.rid or r.id) .. ":" .. tostring(r.name) end

local function KeySet(...)
  local set, n = {}, 0
  for i = 1, select("#", ...) do
    for _, r in ipairs((select(i, ...)) or {}) do
      local k = KeyOf(r)
      if not set[k] then set[k] = true n = n + 1 end
    end
  end
  return set, n
end

local function Overlap(a, an, b, bn)
  if an == 0 or bn == 0 then return 0 end
  local hit = 0
  for k in pairs(a) do if b[k] then hit = hit + 1 end end
  return hit / math.max(an, bn)
end

-- the other profession this character has saved with (nearly) the same recipes as `list` (+ `others`), or nil
local function SameAsOtherProfession(prof, list, others)
  local d, ck = CP.db, CP.charKey
  local mine = d and ck and d.recipes and d.recipes[ck]
  if not mine then return nil end
  local new, nn = KeySet(list, others)
  if nn < 3 then return nil end
  for other, l in pairs(mine) do
    if other ~= prof then
      local old, on = KeySet(l, d.unlearned and d.unlearned[ck] and d.unlearned[ck][other])
      if Overlap(new, nn, old, on) >= 0.9 then return other end
    end
  end
  return nil
end

local staleTries = {}
local Capture   -- defined below

local function Store(prof, list, skipped, unlearned)
  if #list == 0 then return end
  local mine = CP.db.recipes[CP.charKey]
  if not mine then mine = {}; CP.db.recipes[CP.charKey] = mine end
  local prev = mine[prof]
  mine[prof] = list
  if not prev or #prev ~= #list then
    local extra = skipped > 0 and (" (" .. skipped .. " skipped: no sellable output or item data not loaded)") or ""
    if (unlearned or 0) > 0 then extra = extra .. (" (+%d you haven't learned)"):format(unlearned) end
    CP:Print(("Captured %d %s recipes for %s%s"):format(#list, prof, CP.ShortName(CP.charKey), extra))
    CP:Refresh()
  end
end

------------------------------------------------------------------------
-- Modern API
------------------------------------------------------------------------
local function ProfessionName()
  local T = C_TradeSkillUI
  local name
  if T.GetBaseProfessionInfo then
    local info = T.GetBaseProfessionInfo()
    name = info and info.professionName
  end
  if (not name or name == "") and T.GetTradeSkillLine then
    local _, n = T.GetTradeSkillLine()
    name = n
  end
  return name
end

local function CaptureModern()
  local T = C_TradeSkillUI
  if T.IsTradeSkillLinked and T.IsTradeSkillLinked() then return end
  if T.IsTradeSkillGuild and T.IsTradeSkillGuild() then return end
  if T.IsNPCCrafting and T.IsNPCCrafting() then return end

  local prof = ProfessionName()
  if not prof or prof == "" then return end

  local ids = T.GetAllRecipeIDs()
  if not ids or #ids == 0 then return end

  local Basic = Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic
  local list, skipped = {}, 0
  local allNames = {}   -- every recipe the window lists, by name: true = learned (see Learned.lua)
  local others = {}   -- recipes the window lists that this character has not learned (kept apart, see CP.db.unlearned)

  for _, rid in ipairs(ids) do
    local info = T.GetRecipeInfo(rid)
    if info then
      local learned = info.learned and true or false
      if info.name then allNames[CP.Learned.Norm(info.name)] = learned end
      local sch = T.GetRecipeSchematic(rid, false)
      local outID = sch and sch.outputItemID
      if outID then
        local reagents = {}
        for _, slot in ipairs(sch.reagentSlotSchematics or {}) do
          -- only mandatory (basic) reagent slots count toward cost
          if Basic == nil or slot.reagentType == nil or slot.reagentType == Basic then
            local opts = {}
            for _, rg in ipairs(slot.reagents or {}) do
              if rg.itemID then opts[#opts + 1] = rg.itemID end
            end
            if #opts > 0 and (slot.quantityRequired or 0) > 0 then
              reagents[#reagents + 1] = { ids = opts, id = opts[1], count = slot.quantityRequired }
            end
          end
        end
        if #reagents > 0 then
          local lo, hi = sch.quantityMin or 1, sch.quantityMax or sch.quantityMin or 1
          -- The recipe's name is not the item's name ("Smelt Copper" makes Copper Bar).
          -- Only the game's real item name is saved as the item's name.
          local itemName = CP.RealItemName(outID)
          if itemName then CP.db.names[outID] = itemName end
          local name = itemName or info.name or ("item " .. outID)
          local entry = { rid = rid, id = outID, name = name, rname = info.name, yield = (lo + hi) / 2, reagents = reagents }
          if learned then list[#list + 1] = entry else others[#others + 1] = entry end
        else
          skipped = skipped + 1
        end
      else
        skipped = skipped + 1   -- enchants and other non-item crafts
      end
    end
  end

  local stale = SameAsOtherProfession(prof, list, others)
  if stale then
    staleTries[prof] = (staleTries[prof] or 0) + 1
    if staleTries[prof] <= 4 and not pending then
      pending = true
      CP.After(1.5, function() Capture() end)   -- the window was still showing the previous profession: look again shortly
    end
    return
  end
  staleTries[prof] = nil

  -- unlearned recipes: every profession window lists them, so a craft you could learn is just as visible
  CP.db.unlearned = CP.db.unlearned or {}
  local mineU = CP.db.unlearned[CP.charKey]
  if not mineU then mineU = {}; CP.db.unlearned[CP.charKey] = mineU end
  mineU[prof] = #others > 0 and others or nil
  if next(allNames) then CP.Learned.Note(prof, allNames) end
  Store(prof, list, skipped, #others)
end

------------------------------------------------------------------------
-- Legacy API (old GetTradeSkill* functions)
------------------------------------------------------------------------
local function CaptureLegacy()
  if IsTradeSkillLinked and IsTradeSkillLinked() then return end
  local prof = GetTradeSkillLine()
  local n = GetNumTradeSkills()
  if not prof or prof == "UNKNOWN" or not n or n == 0 then return end

  local collapsed = {}
  for i = n, 1, -1 do
    local name, kind, _, isExpanded = GetTradeSkillInfo(i)
    if kind == "header" and not isExpanded then
      collapsed[#collapsed + 1] = name
      ExpandTradeSkillSubClass(i)
    end
  end

  local list, skipped = {}, 0
  local allNames = {}
  for i = 1, GetNumTradeSkills() do
    local name, kind = GetTradeSkillInfo(i)
    if name and kind ~= "header" and kind ~= "subheader" then
      allNames[CP.Learned.Norm(name)] = true
      local outID = CP.ItemID(GetTradeSkillItemLink(i))
      if outID then
        local lo, hi = 1, 1
        if GetTradeSkillNumMade then lo, hi = GetTradeSkillNumMade(i) end
        lo = lo or 1; hi = hi or lo
        local reagents, ok = {}, true
        for r = 1, GetTradeSkillNumReagents(i) do
          local rname, _, count = GetTradeSkillReagentInfo(i, r)
          local rid = CP.ItemID(GetTradeSkillReagentItemLink(i, r))
          if rid and rname and count then
            reagents[#reagents + 1] = { ids = { rid }, id = rid, count = count }
            CP.db.names[rid] = rname
          else ok = false end
        end
        if ok and #reagents > 0 then
          local itemName = CP.RealItemName(outID)
          if itemName then CP.db.names[outID] = itemName end
          list[#list + 1] = { id = outID, name = itemName or name, rname = name, yield = (lo + hi) / 2, reagents = reagents }
        else skipped = skipped + 1 end
      end
    end
  end

  for _, hname in ipairs(collapsed) do
    for i = 1, GetNumTradeSkills() do
      local name, kind, _, isExpanded = GetTradeSkillInfo(i)
      if kind == "header" and name == hname and isExpanded then
        CollapseTradeSkillSubClass(i)
        break
      end
    end
  end

  if next(allNames) then CP.Learned.Note(prof, allNames) end
  Store(prof, list, skipped)
end

------------------------------------------------------------------------
-- Driver
------------------------------------------------------------------------
function Capture()
  pending = false
  if capturing or not CP.db or not CP.charKey then return end
  capturing = true
  local ok, err = true, nil
  if C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs and C_TradeSkillUI.GetRecipeSchematic then
    ok, err = pcall(CaptureModern)
  elseif GetNumTradeSkills then
    ok, err = pcall(CaptureLegacy)
  end
  capturing = false
  ignoreUntil = GetTime() + 2
  if not ok then CP.RecordError("recipe capture", err) end
end

local f = CreateFrame("Frame")
CP.Register(f, "TRADE_SKILL_SHOW")
CP.Register(f, "TRADE_SKILL_LIST_UPDATE")
CP.Register(f, "TRADE_SKILL_DATA_SOURCE_CHANGED")
CP.Register(f, "TRADE_SKILL_UPDATE")   -- legacy clients
f:SetScript("OnEvent", function(_, event)
  if capturing then return end
  if event ~= "TRADE_SKILL_SHOW" and GetTime() < ignoreUntil then return end
  if event == "TRADE_SKILL_SHOW" then ignoreUntil = 0 end
  if not pending then
    pending = true
    CP.After(0.6, Capture)
  end
end)

------------------------------------------------------------------------
-- Professions you no longer have: a profession you dropped keeps its saved recipes forever, so the
-- character would still be listed as a crafter for them. Compare with the professions the character has now.
------------------------------------------------------------------------
local function CurrentProfessions()
  local have, any = {}, false
  if GetProfessions and GetProfessionInfo then
    local ok, a, b, c, d, e = pcall(GetProfessions)
    if ok then
      for _, idx in ipairs({ a, b, c, d, e }) do
        if idx then
          local ok2, name = pcall(GetProfessionInfo, idx)
          if ok2 and type(name) == "string" and name ~= "" then have[name] = true any = true end
        end
      end
    end
  end
  if GetNumSkillLines and GetSkillLineInfo then
    local ok, n = pcall(GetNumSkillLines)
    if ok and type(n) == "number" then
      for i = 1, n do
        local ok2, name, header, isExpanded = pcall(GetSkillLineInfo, i)
        if ok2 and header and isExpanded == false then return nil end   -- a collapsed section hides skills: the list is not complete, so don't judge by it
        if ok2 and type(name) == "string" and not header then have[name] = true any = true end
      end
    end
  end
  return any and have or nil
end

local missingOnce = {}
local function DropOldProfessions()
  local d, ck = CP.db, CP.charKey
  if not (d and ck) then return end
  local have = CurrentProfessions()
  if not have then return end
  local dropped, missing, recheck = {}, {}, false
  for _, tbl in ipairs({ d.recipes, d.unlearned, d.rnames }) do
    local mine = tbl and tbl[ck]
    if mine then for prof in pairs(mine) do if not have[prof] then missing[prof] = true end end end
  end
  for prof in pairs(missing) do
    local key = ck .. "\1" .. prof
    if missingOnce[key] then
      dropped[prof] = true   -- missing twice in a row, 30 seconds apart: really gone
    else
      missingOnce[key] = true   -- first sighting: the game's list can be briefly wrong, so look again before deleting
      recheck = true
    end
  end
  for key in pairs(missingOnce) do
    local k, prof = key:match("^(.-)\1(.*)$")
    if k == ck and not missing[prof] then missingOnce[key] = nil end
  end
  for prof in pairs(dropped) do
    for _, tbl in ipairs({ d.recipes, d.unlearned, d.rnames }) do
      if tbl and tbl[ck] then tbl[ck][prof] = nil end
    end
  end
  if recheck then CP.After(30, function() pcall(DropOldProfessions) end) end
  if next(dropped) then
    local names = {}
    for p in pairs(dropped) do names[#names + 1] = p end
    table.sort(names)
    CP:Print(("%s no longer has %s, so those recipes were removed."):format(CP.ShortName(ck), table.concat(names, ", ")))
    CP:Refresh()
  end
end
CP.DropOldProfessions = DropOldProfessions

local g = CreateFrame("Frame")
CP.Register(g, "PLAYER_LOGIN")
CP.Register(g, "SKILL_LINES_CHANGED")
local dropPending = false
g:SetScript("OnEvent", function()
  if dropPending then return end
  dropPending = true
  CP.After(6, function() dropPending = false pcall(DropOldProfessions) end)
end)

------------------------------------------------------------------------
-- Repair: recipe lists already saved by the stale-window bug (two professions of one character holding the
-- same recipes). Both are dropped, because there is no telling which is the real one; opening each profession
-- window once saves it again correctly.
------------------------------------------------------------------------
local function RepairDuplicates()
  local d = CP.db
  if not (d and d.recipes) then return end
  for ck, profs in pairs(d.recipes) do
    local names, drop = {}, {}
    for p in pairs(profs) do names[#names + 1] = p end
    table.sort(names)
    for i = 1, #names do
      for j = i + 1, #names do
        local a, an = KeySet(profs[names[i]], d.unlearned and d.unlearned[ck] and d.unlearned[ck][names[i]])
        local b, bn = KeySet(profs[names[j]], d.unlearned and d.unlearned[ck] and d.unlearned[ck][names[j]])
        if an >= 3 and bn >= 3 and Overlap(a, an, b, bn) >= 0.9 then drop[names[i]] = true drop[names[j]] = true end
      end
    end
    local list = {}
    for p in pairs(drop) do
      list[#list + 1] = p
      profs[p] = nil
      if d.unlearned and d.unlearned[ck] then d.unlearned[ck][p] = nil end
      if d.rnames and d.rnames[ck] then d.rnames[ck][p] = nil end
    end
    if #list > 0 then
      table.sort(list)
      CP:Print(("%s had the same recipes saved under %s. Open each of those profession windows once to save them again."):format(CP.ShortName(ck), table.concat(list, " and ")))
      CP:Refresh()
    end
  end
end

local rf = CreateFrame("Frame")
CP.Register(rf, "PLAYER_LOGIN")
rf:SetScript("OnEvent", function() CP.After(8, function() pcall(RepairDuplicates) end) end)
