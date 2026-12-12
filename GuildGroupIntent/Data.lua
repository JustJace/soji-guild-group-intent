-- Static data: roles and the dungeon list.
-- The dungeon list is a best-effort seed (WoW: Forever's list could not be verified
-- from outside the game). Guild members can extend it with /ggi add <name>.
local _, ns = ...
local Data = {}
ns.Data = Data

Data.ROLES = {
  { key = "T", name = "Tank",   color = { 0.35, 0.60, 1.00 } },
  { key = "H", name = "Healer", color = { 0.30, 0.85, 0.50 } },
  { key = "D", name = "DPS",    color = { 0.95, 0.40, 0.40 } },
}

-- min/max = level range used by the "only show dungeons in range" filter.
-- key must be short and stable: it is what travels over the wire.
-- abbr = what guildies actually type in LFG chat (shown on the buttons).
-- Forever-specific abbreviations are best guesses (no community consensus found yet);
-- change `abbr` freely - the wire `key` is what must stay stable.
Data.BUILTIN = {
  -- WoW: Forever dungeons
  { key = "KS", min = 40, max = 47,  abbr = "KDS",    name = "Krol'dok Stronghold" },
  { key = "RL", min = 15, max = 22,  abbr = "RoL",    name = "Ruins of Lordaeron" },
  { key = "HOT", min = 13, max = 20, abbr = "HoT",    name = "Hall of Thanes" },
  { key = "ESW", min = 24, max = 33, abbr = "ESW",    name = "Excavation Site: Wetlands" },
  { key = "COD", min = 28, max = 35, abbr = "CoD",    name = "City of Dalaran" },
  { key = "TDC", min = 35, max = 42, abbr = "TDC",    name = "The Drowned City" },
  { key = "ALC", min = 48, max = 55, abbr = "Alcaz",  name = "Alcaz Prison" },
  { key = "BMH", min = 55, max = 60, abbr = "BMH",    name = "Blackmaw Hold" },
  { key = "SHT", min = 58, max = 60, abbr = "Shaper", name = "Shaper's Terrace" },
  -- Classic-era dungeons
  { key = "RFC", min = 13, max = 18, abbr = "RFC",    name = "Ragefire Chasm" },
  { key = "WC", min = 15, max = 24,  abbr = "WC",     name = "Wailing Caverns" },
  { key = "DM", min = 17, max = 26,  abbr = "DM",     name = "The Deadmines" },
  { key = "SFK", min = 20, max = 30, abbr = "SFK",    name = "Shadowfang Keep" },
  { key = "BFD", min = 24, max = 32, abbr = "BFD",    name = "Blackfathom Deeps" },
  { key = "STK", min = 22, max = 30, abbr = "Stocks", name = "The Stockade" },
  { key = "GNO", min = 29, max = 38, abbr = "Gnomer", name = "Gnomeregan" },
  { key = "RFK", min = 30, max = 40, abbr = "RFK",    name = "Razorfen Kraul" },
  { key = "SM", min = 28, max = 45,  abbr = "SM",     name = "Scarlet Monastery" },
  { key = "RFD", min = 40, max = 50, abbr = "RFD",    name = "Razorfen Downs" },
  { key = "ULD", min = 35, max = 45, abbr = "Ulda",   name = "Uldaman" },
  { key = "ZF", min = 44, max = 54,  abbr = "ZF",     name = "Zul'Farrak" },
  { key = "MAR", min = 45, max = 55, abbr = "Mara",   name = "Maraudon" },
  { key = "ST", min = 50, max = 60,  abbr = "ST",     name = "Sunken Temple" },
  { key = "BRD", min = 52, max = 60, abbr = "BRD",    name = "Blackrock Depths" },
  { key = "LBS", min = 55, max = 60, abbr = "LBRS",   name = "Lower Blackrock Spire" },
  { key = "UBS", min = 58, max = 60, abbr = "UBRS",   name = "Upper Blackrock Spire" },
  -- Dire Maul is three separate runs. DME keeps its old wire key, so anything ticked as "Dire Maul"
  -- before the split shows up as the East wing.
  { key = "DME", min = 55, max = 60, abbr = "DM:E",   name = "Dire Maul: East" },
  { key = "DMW", min = 57, max = 60, abbr = "DM:W",   name = "Dire Maul: West" },
  { key = "DMN", min = 57, max = 60, abbr = "DM:N",   name = "Dire Maul: North" },
  { key = "SCH", min = 58, max = 60, abbr = "Scholo", name = "Scholomance" },
  { key = "STR", min = 58, max = 60, abbr = "Strat",  name = "Stratholme" },
}

Data.custom = {} -- key -> name, filled from saved variables
local cache

local function rebuild()
  cache = { list = {}, byKey = {} }
  for _, d in ipairs(Data.BUILTIN) do
    cache.list[#cache.list + 1] = d
    cache.byKey[d.key] = d
  end
  local keys = {}
  for k in pairs(Data.custom) do keys[#keys + 1] = k end
  table.sort(keys)
  for _, k in ipairs(keys) do
    local d = { key = k, name = Data.custom[k], custom = true }
    cache.list[#cache.list + 1] = d
    cache.byKey[k] = d
  end
end

function Data.SetCustom(tbl)
  Data.custom = tbl or {}
  cache = nil
end

function Data.All()
  if not cache then rebuild() end
  return cache.list
end

function Data.Get(key)
  if not cache then rebuild() end
  return cache.byKey[key]
end

function Data.NameOf(key)
  local d = Data.Get(key)
  return d and d.name or key
end

-- Stable key for a user-added dungeon: the same name gives the same key on every client.
function Data.SlugFor(name)
  local slug = name:lower():gsub("[^%w]", "")
  if slug == "" then return nil end
  return "c_" .. slug:sub(1, 12)
end

function Data.AddCustom(name)
  local key = Data.SlugFor(name)
  if not key then return nil end
  Data.custom[key] = name
  cache = nil
  return key
end

function Data.RemoveCustom(key)
  if Data.custom[key] then
    Data.custom[key] = nil
    cache = nil
    return true
  end
end

-- Button label: the colloquial abbreviation, or initials / first letters for custom dungeons.
function Data.Abbr(d)
  if d.abbr then return d.abbr end
  local words = {}
  for w in d.name:gmatch("%a+") do words[#words + 1] = w end
  if #words > 1 then
    local s = ""
    for _, w in ipairs(words) do s = s .. w:sub(1, 1):upper() end
    return s:sub(1, 4)
  end
  return d.name:sub(1, 4)
end

-- Is `level` inside the dungeon's level range? Unknown level or unknown range counts as yes.
-- Ranges are approximate (Warcraft Tavern's Forever dungeon guide for the Forever dungeons,
-- community lore for the Classic ones) and deliberately generous.
function Data.InRange(d, level)
  if not level or not d.min then return true end
  return level >= d.min and level <= d.max
end

-- Which roles each class can fill (Classic-style hybrids: feral druids, protection paladins and
-- shamans can tank). Unknown classes - e.g. anything Forever adds that isn't listed - get all
-- three, so a gap in this table never locks a player out.
Data.CLASS_ROLES = {
  WARRIOR     = { T = true, D = true },
  PALADIN     = { T = true, H = true, D = true },
  HUNTER      = { D = true },
  ROGUE       = { D = true },
  PRIEST      = { H = true, D = true },
  SHAMAN      = { T = true, H = true, D = true },
  MAGE        = { D = true },
  WARLOCK     = { D = true },
  DRUID       = { T = true, H = true, D = true },
  DEATHKNIGHT = { T = true, D = true },
  MONK        = { T = true, H = true, D = true },
  DEMONHUNTER = { T = true, D = true },
  EVOKER      = { H = true, D = true },
}

function Data.CanRole(classFile, roleKey)
  local r = classFile and Data.CLASS_ROLES[classFile]
  return r == nil or r[roleKey] == true
end

-- If a class can fill exactly one role, returns that role's key (it is then fixed, not a choice).
function Data.OnlyRole(classFile)
  local r = classFile and Data.CLASS_ROLES[classFile]
  if not r then return nil end
  local only
  for _, role in ipairs(Data.ROLES) do
    if r[role.key] then
      if only then return nil end
      only = role.key
    end
  end
  return only
end
