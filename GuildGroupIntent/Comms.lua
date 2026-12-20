-- Addon-message protocol over the GUILD channel. Encode/Decode are pure.
--   S|1|pid|Char-Realm|CLASS|TH|since|seq|KEY,KEY|alerts|level   state (alerts = 0 if group alerts are off)
--   W|1|pid[|Char-Name]                              withdraw one character (or all, if no name)
--   Q|1|pid                                          "please re-send your state" (on login)
--   P|1|pid|DUNGEONKEY|participantsKey               posted to guild chat (stops other offers)
--   R|1|pid|DUNGEONKEY|participantsKey               ready for that exact group
--   B|1|pid|DUNGEONKEY                               backed out of that dungeon's group
--   V|1|pid|vX.Y.Z.N[-beta]                          the addon version this player runs
local _, ns = ...
local Comms = {}
ns.Comms = Comms

Comms.PREFIX = "GGI"
Comms.VERSION = "1"

function Comms.RandomId()
  return string.format("%04x%04x", math.random(0, 65535), math.random(0, 65535))
end

local function split(s)
  local out = {}
  for part in (s .. "|"):gmatch("([^|]*)|") do out[#out + 1] = part end
  return out
end

function Comms.EncodeState(sig)
  local keys = {}
  for k in pairs(sig.dungeons) do keys[#keys + 1] = k end
  table.sort(keys)
  local roles = ""
  for _, r in ipairs({ "T", "H", "D" }) do
    if sig.roles[r] then roles = roles .. r end
  end
  -- Always send the PLAYER id. (A live entry's `pid` is the per-character key "<player>/<char>"
  -- used for matching; its `owner` is the player id. Sending the key made our own echo look like
  -- a second person.)
  return table.concat({
    "S", Comms.VERSION, sig.owner or sig.pid, sig.char, sig.class or "", roles,
    tostring(sig.since), tostring(sig.seq or 0), table.concat(keys, ","),
    sig.alerts == false and "0" or "1", tostring(sig.level or 0),
  }, "|")
end

-- Returns a table { type = "S"|"W"|"Q"|"P"|"R"|"B"|"V", pid = ..., ... } or nil for junk / other versions.
function Comms.Decode(text)
  if type(text) ~= "string" then return nil end
  local p = split(text)
  if p[2] ~= Comms.VERSION or not p[3] or p[3] == "" then return nil end
  local t = p[1]
  if t == "S" then
    if #p < 9 or p[4] == "" then return nil end
    local roles, dungeons = {}, {}
    for r in p[6]:gmatch("[THD]") do roles[r] = true end
    for k in p[9]:gmatch("[^,]+") do dungeons[k] = true end
    return {
      type = "S", pid = p[3], char = p[4], class = p[5], roles = roles,
      since = tonumber(p[7]) or 0, seq = tonumber(p[8]) or 0, dungeons = dungeons,
      level = tonumber(p[11]) or 0, alerts = p[10] ~= "0",
    }
  elseif t == "W" or t == "Q" then
    return { type = t, pid = p[3], char = (p[4] and p[4] ~= "") and p[4] or nil }
  elseif t == "R" then
    if not p[4] or not p[5] then return nil end
    return { type = "R", pid = p[3], dungeon = p[4], key = p[5] }
  elseif t == "B" then
    if not p[4] then return nil end
    return { type = "B", pid = p[3], dungeon = p[4] }
  elseif t == "V" then
    if not ns.Version.Parse(p[4] or "") then return nil end
    return { type = "V", pid = p[3], version = p[4] }
  elseif t == "P" then
    if not p[4] or not p[5] then return nil end
    return { type = "P", pid = p[3], dungeon = p[4], key = p[5] }
  end
  return nil
end

function Comms.Register()
  if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
    return C_ChatInfo.RegisterAddonMessagePrefix(Comms.PREFIX) ~= false
  end
  return false
end

function Comms.Send(msg)
  if not IsInGuild() then return false end
  C_ChatInfo.SendAddonMessage(Comms.PREFIX, msg, "GUILD")
  return true
end
