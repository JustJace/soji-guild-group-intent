-- Core: saved state, event wiring, signal bookkeeping, matching + announcing.
local ADDON, ns = ...
local Data, Match, Election, Comms = ns.Data, ns.Match, ns.Election, ns.Comms

local STALE = 150        -- seconds without a heartbeat before a guildmate's signal is dropped
local HEARTBEAT = 60     -- how often we re-send our own state
local DEFAULT_COOLDOWN = 10 * 60

-- Every ticked character is its own signal, keyed "<playerId>/<character>". Two alts of the
-- same player on the same dungeon therefore count as two signups.
ns.signals = {}   -- key -> { pid = key, owner, char, class, roles, dungeons, since, seq, seen, ann, mine }
ns.ready = {}     -- dungeon key -> Match result (only when a group can be formed)
ns.counts = {}    -- dungeon key -> number of interested players
ns.announced = {} -- dungeon key -> { key, t, dropped }
local pending = {}
local sentLive = {} -- character -> true once we have broadcast it as live (so we can withdraw it)

local f = CreateFrame("Frame")

local function print_(msg) print("|cff33bfd9GGI|r " .. msg) end
ns.Print = print_

local function fullName()
  local name, realm = UnitFullName("player")
  realm = realm or GetNormalizedRealmName() or ""
  if realm ~= "" then return name .. "-" .. realm end
  return name
end

-- Forever characters have a first AND last name; the API hands the last name back in the
-- "realm" slot ("Soji-Monster"). Show it the way players say it: "Soji Monster".
-- (The dashed form stays the internal id and is what you'd whisper.)
function ns.ShortName(full) return ((full or "?"):gsub("-", " ")) end

local function now() return GetTime() end

local function sigKey(pid, char) return pid .. "/" .. char end
local function ownerOf(key) return key and key:match("^([^/]+)/") end

---------------------------------------------------------------------- state
local db

-- Roles must be ones the class can fill; a class with exactly one role (e.g. mage = DPS) has
-- it fixed on, not chosen.
function ns.FixRoles(c)
  for _, role in ipairs(Data.ROLES) do
    if c.roles[role.key] and not Data.CanRole(c.class, role.key) then c.roles[role.key] = nil end
  end
  local only = Data.OnlyRole(c.class)
  if only then c.roles[only] = true end
end

local function initDB()
  GGIDB = GGIDB or {}
  db = GGIDB
  db.pid = db.pid or Comms.RandomId()
  db.chars = db.chars or {}
  db.custom = db.custom or {}
  db.settings = db.settings or {}
  local s = db.settings
  if s.announce == nil then s.announce = true end
  if s.levelFilter == nil then s.levelFilter = true end
  s.cooldown = s.cooldown or DEFAULT_COOLDOWN
  -- Per-character config: db.chars[name] = { class, level, roles, dungeons, since, hidden }.
  -- A character is LIVE when it has a role and a dungeon; there is no separate on/off switch.
  db.signal = db.signal or {}
  db.signal.seq = db.signal.seq or 0
  for _, c in pairs(db.chars) do
    c.roles = c.roles or {}
    c.dungeons = c.dungeons or {}
    ns.FixRoles(c)
    c.touched = nil
    c.since = c.since or 0
  end
  -- Drop settings left behind by older versions.
  s.theme, s.roleIcons, s.roleIconsV = nil, nil, nil
  db.active = nil
  local sg = db.signal
  sg.char, sg.roles, sg.dungeons, sg.touched, sg.since = nil, nil, nil, nil, nil
  db.ui = db.ui or {}
  db.ui.sel, db.ui.kmTab, db.ui.dashTab = nil, nil, nil
  Data.SetCustom(db.custom)
  ns.db = db
end

local function registerCurrentChar()
  local _, classFile = UnitClass("player")
  local c = db.chars[fullName()] or {}
  c.class, c.level = classFile, UnitLevel("player")
  c.roles, c.dungeons = c.roles or {}, c.dungeons or {}
  ns.FixRoles(c)
  c.since = c.since or 0
  db.chars[fullName()] = c
end

local function charLive(name)
  local c = db.chars[name]
  if not c or c.hidden or next(c.dungeons) == nil then return false end -- hidden = never signals
  if not (c.roles.T or c.roles.H or c.roles.D) then return false end
  return true -- no timeout: a character stays enlisted until its dungeons are unticked
end
ns.CharLive = charLive

function ns.AnyLive()
  for name in pairs(db.chars) do
    if charLive(name) then return true end
  end
  return false
end

function ns.LiveCount()
  local n = 0
  for name in pairs(db.chars) do
    if charLive(name) then n = n + 1 end
  end
  return n
end

-- Characters in display order: highest level first.
-- Hidden characters are left out unless includeHidden (the UI's "show hidden" mode).
function ns.CharList(includeHidden)
  local out = {}
  for n, c in pairs(db.chars) do
    if includeHidden or not c.hidden then out[#out + 1] = n end
  end
  -- Highest level on top; ties broken by name so the order never jitters.
  table.sort(out, function(a, b)
    local la, lb = db.chars[a].level or 0, db.chars[b].level or 0
    if la ~= lb then return la > lb end
    return a < b
  end)
  return out
end

function ns.HiddenCount()
  local n = 0
  for _, c in pairs(db.chars) do
    if c.hidden then n = n + 1 end
  end
  return n
end

-- Find a character from what a person types: "Soji Blue", "Soji-Blue", or an unambiguous prefix.
function ns.FindChar(text)
  local want = (text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  if want == "" then return nil end
  local prefix, count
  for name in pairs(db.chars) do
    local dashed, spaced = name:lower(), ns.ShortName(name):lower()
    if dashed == want or spaced == want then return name end
    if spaced:sub(1, #want) == want or dashed:sub(1, #want) == want then
      prefix, count = name, (count or 0) + 1
    end
  end
  if count == 1 then return prefix end
  return nil, count
end

-- Hide (or restore) a character. Hiding also takes it offline: its saved dungeons and roles are
-- kept, but it stops signalling until it is restored. The last visible character can't be hidden.
function ns.SetHidden(name, hide)
  local c = db.chars[name]
  if not c then return false end
  if hide then
    if c.hidden then return true end
    local visible = 0
    for _, other in pairs(db.chars) do
      if not other.hidden then visible = visible + 1 end
    end
    if visible <= 1 then
      print_("You can't hide your last visible character.")
      return false
    end
    local was = charLive(name)
    c.hidden = true
    ns.Touch(name, was)          -- no longer live, so this withdraws it from the guild
  else
    if not c.hidden then return true end
    c.hidden = nil
    -- Hiding reset its "since" to 0, which would let it jump the slot queue; it re-enlists now.
    if charLive(name) and (c.since or 0) == 0 then c.since = GetServerTime() end
    ns.Refresh()
    ns.Broadcast()               -- if it still has a live signal, tell the guild again
  end
  return true
end

-- Mirror our own live characters into ns.signals so they take part in matching like anyone else's.
local function syncSelf()
  for key, s in pairs(ns.signals) do
    if s.owner == db.pid then ns.signals[key] = nil end
  end
  for name, c in pairs(db.chars) do
    if charLive(name) then
      local key = sigKey(db.pid, name)
      ns.signals[key] = {
        pid = key, owner = db.pid, char = name, class = c.class or "", level = c.level, roles = c.roles,
        dungeons = c.dungeons, since = c.since, seq = db.signal.seq, seen = now(), mine = true,
        ann = db.settings.announce and true or false,
      }
    end
  end
end

---------------------------------------------------------------- announcing
local function announceText(dungeonKey, res)
  local by = { T = {}, H = {}, D = {} }
  for _, m in ipairs(res.members) do
    by[m.role][#by[m.role] + 1] = ns.ShortName(m.cand.char)
  end
  local parts = {}
  if #by.T > 0 then parts[#parts + 1] = "Tank " .. table.concat(by.T, ", ") end
  if #by.H > 0 then parts[#parts + 1] = "Healer " .. table.concat(by.H, ", ") end
  if #by.D > 0 then parts[#parts + 1] = "DPS " .. table.concat(by.D, ", ") end
  local text = string.format("[GGI] %d guildies are up for %s: %s.", res.size, Data.NameOf(dungeonKey),
    table.concat(parts, "; "))
  if #res.missing > 0 then text = text .. " Still need: " .. table.concat(res.missing, ", ") .. "." end
  text = text .. " Whisper them or form up!"
  return text:sub(1, 255)
end

local function sendGuild(text)
  local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
  local ok, err = pcall(send, text, "GUILD")
  if not ok then print_("Could not post to guild chat: " .. tostring(err)) end
  return ok
end

-- Only members who have auto-announce on can be elected, otherwise an opted-out
-- player with the lowest key would silence the whole group. Returns the winning PLAYER id.
local function elected(res)
  local keys = {}
  for _, m in ipairs(res.members) do
    if m.cand.ann then keys[#keys + 1] = m.pid end
  end
  return ownerOf(Election.Elect(keys))
end

local function tryAnnounce(dkey, res)
  if not db.settings.announce or not IsInGuild() then return end
  if elected(res) ~= db.pid then return end
  if not Election.ShouldAnnounce(ns.announced[dkey], res.key, now(), db.settings.cooldown) then return end
  if pending[dkey] then return end
  pending[dkey] = true
  -- Small random delay: if someone else (e.g. with a slightly different view) announces
  -- first, their "A" message arrives and cancels ours.
  C_Timer.After(2 + math.random() * 3, function()
    pending[dkey] = nil
    local r = ns.ready[dkey]
    if not r or elected(r) ~= db.pid then return end
    if not Election.ShouldAnnounce(ns.announced[dkey], r.key, now(), db.settings.cooldown) then return end
    ns.announced[dkey] = { key = r.key, t = now(), dropped = false }
    if sendGuild(announceText(dkey, r)) then
      Comms.Send(table.concat({ "A", Comms.VERSION, db.pid, dkey, r.key }, "|"))
    end
    ns.Refresh()
  end)
end

----------------------------------------------------------------- evaluation
function ns.Evaluate()
  local t = now()
  for key, s in pairs(ns.signals) do
    if not s.mine and (t - s.seen) > STALE then ns.signals[key] = nil end
  end
  syncSelf()

  ns.ready, ns.counts = {}, {}
  for _, d in ipairs(Data.All()) do
    local cands = {}
    for _, s in pairs(ns.signals) do
      if s.dungeons[d.key] then cands[#cands + 1] = s end
    end
    local people, n = {}, 0 -- interested PLAYERS (alts of one player count once)
    for _, s in ipairs(cands) do
      if not people[s.owner] then people[s.owner] = true; n = n + 1 end
    end
    ns.counts[d.key] = n
    local res = Match.Best(cands)
    if res.ready then
      ns.ready[d.key] = res
      tryAnnounce(d.key, res)
    elseif ns.announced[d.key] then
      -- Keep the record (cooldown still applies) but note the group fell apart,
      -- so the same people re-forming later can be announced again after the cooldown.
      ns.announced[d.key].dropped = true
    end
  end
end

function ns.Refresh()
  ns.Evaluate()
  if ns.UI and ns.UI.Refresh then ns.UI.Refresh() end
  if ns.Mini then ns.Mini.Refresh() end
end

------------------------------------------------------------------ broadcasting
-- One state message per live character (staggered to stay under addon-message throttling),
-- and an explicit withdrawal for any character that has stopped being live.
local broadcastQueued
function ns.Broadcast()
  if broadcastQueued then return end
  broadcastQueued = true
  C_Timer.After(0.5, function()
    broadcastQueued = false
    syncSelf()
    local i = 0
    for name in pairs(db.chars) do
      local key = sigKey(db.pid, name)
      if charLive(name) then
        sentLive[name] = true
        local msg = Comms.EncodeState(ns.signals[key])
        C_Timer.After(i * 0.3, function() Comms.Send(msg) end)
        i = i + 1
      elseif sentLive[name] then
        sentLive[name] = nil
        local msg = table.concat({ "W", Comms.VERSION, db.pid, name }, "|")
        C_Timer.After(i * 0.3, function() Comms.Send(msg) end)
        i = i + 1
      end
    end
  end)
end

-- Called whenever a character's config changes. `was` = whether it was live before the edit;
-- "since" (slot priority / announcer ordering) only resets when it goes from not-live to live.
function ns.Touch(name, was)
  local c = db.chars[name]
  if not c then return end
  db.signal.seq = db.signal.seq + 1
  if charLive(name) then
    if not was then c.since = GetServerTime() end
  else
    c.since = 0
  end
  ns.Refresh()
  ns.Broadcast()
end

function ns.ToggleRole(name, r)
  local c = db.chars[name]
  if not c then return end
  if not Data.CanRole(c.class, r) or Data.OnlyRole(c.class) then return end -- fixed / impossible
  local was = charLive(name)
  c.roles[r] = (not c.roles[r]) or nil
  ns.Touch(name, was)
end

-- Ticking a dungeon is all it takes to put that character live (it also needs a role).
function ns.ToggleDungeon(name, key)
  local c = db.chars[name]
  if not c then return end
  local was = charLive(name)
  if c.dungeons[key] then
    c.dungeons[key] = nil
  else
    -- No dungeon-count cap; the only limit is the 255-byte addon-message size, which
    -- fits every built-in dungeon at once with room to spare.
    c.dungeons[key] = true
    local probe = Comms.EncodeState({ pid = db.pid, char = name, class = c.class, level = c.level, roles = c.roles,
      dungeons = c.dungeons, since = 0, seq = db.signal.seq, ann = true })
    if #probe > 250 then
      c.dungeons[key] = nil
      print_("That is too many custom dungeons to sync at once; untick some first.")
      return
    end
  end
  ns.Touch(name, was)
end

-- Untick every dungeon on every character (the only "everyone off" switch).
function ns.Withdraw()
  for name, c in pairs(db.chars) do
    if next(c.dungeons) ~= nil then
      local was = charLive(name)
      c.dungeons = {}
      ns.Touch(name, was)
    end
  end
end

-------------------------------------------------------------------- receiving
local function onAddonMessage(prefix, text, channel, sender)
  if prefix ~= Comms.PREFIX or channel ~= "GUILD" then return end
  local m = Comms.Decode(text)
  if not m then return end
  -- Tolerate senders still on the buggy build that put "<player>/<char>" in the player slot.
  m.pid = m.pid:match("^[^/]+") or m.pid
  if m.pid == db.pid then return end

  if m.type == "S" then
    local key = sigKey(m.pid, m.char)
    local old = ns.signals[key]
    if old and m.seq < old.seq then return end -- out-of-order delivery
    ns.signals[key] = {
      pid = key, owner = m.pid, char = m.char, class = m.class, level = m.level, roles = m.roles,
      dungeons = m.dungeons, since = m.since, seq = m.seq, seen = now(), ann = m.ann,
    }
  elseif m.type == "W" then
    if m.char then
      ns.signals[sigKey(m.pid, m.char)] = nil
    else
      for key, s in pairs(ns.signals) do
        if s.owner == m.pid then ns.signals[key] = nil end
      end
    end
  elseif m.type == "Q" then
    if ns.AnyLive() then
      C_Timer.After(0.5 + math.random() * 2.5, ns.Broadcast)
    end
  elseif m.type == "A" then
    ns.announced[m.dungeon] = { key = m.key, t = now(), dropped = false }
  end
  ns.Refresh()
end

---------------------------------------------------------------------- events
f:SetScript("OnEvent", function(_, event, ...)
  if event == "ADDON_LOADED" then
    if ... ~= ADDON then return end
    initDB()
  elseif event == "PLAYER_LOGIN" then
    registerCurrentChar()
    if not Comms.Register() then
      print_("|cffff5555Addon messaging is unavailable on this client|r - guild sync will not work.")
    end
    if ns.UI then ns.UI.Build() end
    if ns.Mini then ns.Mini.Init() end
    C_Timer.After(5, function()
      Comms.Send(table.concat({ "Q", Comms.VERSION, db.pid }, "|"))
      ns.Broadcast()
      ns.Refresh()
    end)
    -- Nothing runs in combat; signals simply catch up afterwards (STALE leaves headroom).
    C_Timer.NewTicker(HEARTBEAT, function()
      if InCombatLockdown() then return end
      ns.Broadcast()
      ns.Refresh()
    end)
    C_Timer.NewTicker(10, function() -- prune guildmates who stopped sending heartbeats
      if not InCombatLockdown() then ns.Refresh() end
    end)
  elseif event == "PLAYER_LEVEL_UP" then
    registerCurrentChar() -- the API can lag a tick behind on this event
    C_Timer.After(1, function() registerCurrentChar(); ns.Refresh() end)
  elseif event == "CHAT_MSG_ADDON" then
    onAddonMessage(...)
  elseif event == "ADDON_ACTION_BLOCKED" then
    if ... == ADDON then
      print_("|cffff5555Blizzard blocked a guild chat post from this addon.|r Open /ggi and report it; announcements will not work on this client.")
    end
  end
end)
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("CHAT_MSG_ADDON")
f:RegisterEvent("PLAYER_LEVEL_UP")
f:RegisterEvent("ADDON_ACTION_BLOCKED")

-------------------------------------------------------------------- slash cmd
SLASH_GGI1 = "/ggi"
SLASH_GGI2 = "/groupintent"
SlashCmdList.GGI = function(msg)
  local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = cmd:lower()
  if cmd == "" or cmd == "show" or cmd == "toggle" then
    ns.UI.Toggle()
  elseif cmd == "withdraw" then
    ns.Withdraw()
    print_("All dungeons unticked on every character.")
  elseif cmd == "add" and rest ~= "" then
    local key = Data.AddCustom(rest)
    if key then
      print_("Added dungeon '" .. rest .. "'. Other guildies must /ggi add the same name to see it.")
      ns.Refresh()
    end
  elseif cmd == "remove" and rest ~= "" then
    local key = Data.SlugFor(rest)
    if key and Data.RemoveCustom(key) then
      for name, c in pairs(db.chars) do
        if c.dungeons[key] then
          local was = charLive(name)
          c.dungeons[key] = nil
          ns.Touch(name, was)
        end
      end
      print_("Removed '" .. rest .. "'.")
    else
      print_("No custom dungeon called '" .. rest .. "'.")
    end
  elseif (cmd == "hide" or cmd == "unhide") and rest ~= "" then
    local name, many = ns.FindChar(rest)
    if name then
      if ns.SetHidden(name, cmd == "hide") then
        print_((cmd == "hide" and "Hid " or "Restored ") .. ns.ShortName(name) .. ".")
      end
    elseif many then
      print_("'" .. rest .. "' matches " .. many .. " characters; type more of the name.")
    else
      print_("No character called '" .. rest .. "'.")
    end
  elseif cmd == "hidden" then
    local names = {}
    for name, c in pairs(db.chars) do
      if c.hidden then names[#names + 1] = ns.ShortName(name) end
    end
    table.sort(names)
    if #names == 0 then
      print_("No hidden characters.")
    else
      print_("Hidden: " .. table.concat(names, ", ") .. ".  Restore with /ggi unhide <name>.")
    end
  elseif cmd == "forget" and rest ~= "" then
    for name in pairs(db.chars) do
      if name:lower() == rest:lower() or ns.ShortName(name):lower() == rest:lower() then
        db.chars[name] = nil
        sentLive[name] = nil
        ns.signals[sigKey(db.pid, name)] = nil
        Comms.Send(table.concat({ "W", Comms.VERSION, db.pid, name }, "|"))
        print_("Forgot " .. ns.ShortName(name) .. ".")
      end
    end
    registerCurrentChar()
    ns.Refresh()
  elseif cmd == "minimap" then
    local hidden = (db.settings.minimap or {}).hide
    ns.Mini.SetMinimapShown(hidden and true or false)
    print_("Minimap button " .. (hidden and "shown." or "hidden. /ggi minimap brings it back."))
  elseif cmd == "bar" or cmd == "min" or cmd == "minimize" then
    ns.Mini.ToggleBar()
  elseif cmd == "announce" then
    local v = rest:lower()
    if v == "on" then db.settings.announce = true elseif v == "off" then db.settings.announce = false end
    print_("Auto-announce is " .. (db.settings.announce and "ON" or "OFF") .. ".")
  elseif cmd == "cooldown" and tonumber(rest) then
    db.settings.cooldown = math.max(0, tonumber(rest)) * 60
    print_("Announce cooldown: " .. tonumber(rest) .. " min.")
  elseif cmd == "status" then
    local n = 0
    for _ in pairs(ns.signals) do n = n + 1 end
    print_(string.format("%d guildie(s) signalling. Auto-announce %s. Your id: %s", n,
      db.settings.announce and "ON" or "OFF", db.pid))
  else
    print_("/ggi (open window), /ggi withdraw, /ggi announce on/off, /ggi cooldown <min>")
    print_("/ggi add <dungeon>, /ggi remove <dungeon>, /ggi hide/unhide <character>, /ggi hidden, /ggi forget <character>, /ggi status")
    print_("/ggi bar (collapse to the compact bar), /ggi minimap (show or hide the minimap button)")
  end
end
