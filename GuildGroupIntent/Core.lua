-- Core: saved state, event wiring, signal bookkeeping, matching + announcing.
local ADDON, ns = ...
local Data, Match, Election, Comms = ns.Data, ns.Match, ns.Election, ns.Comms

local STALE = 150        -- seconds without a heartbeat before a guildmate's signal is dropped
local HEARTBEAT = 60     -- how often we re-send our own state
local DEFAULT_COOLDOWN = 10 * 60

-- Every ticked character is its own signal, keyed "<playerId>/<character>". Two alts of the
-- same player share one group slot (see Match.lua).
ns.signals = {}   -- key -> { pid = key, owner, char, class, level, roles, dungeons, since, seq, seen, mine }
ns.ready = {}     -- dungeon key -> Match result (only when a group can be formed)
ns.counts = {}    -- dungeon key -> number of interested players
ns.announced = {} -- dungeon key -> { key, t, dropped }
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

---------------------------------------------------------------------- state
local db

-- Our own version (nil in an unpackaged copy), and the newest one other guildies have told us about.
local ownCache
local function own()
  if ownCache == nil then
    local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    local v = get and get(ADDON, "Version")
    ownCache = (v and ns.Version.Parse(v)) and v or false
  end
  return ownCache or nil
end

-- A newer version than ours, if a guildie has one. Shown in the window only.
function ns.NewVersion()
  local mine = own()
  if mine and db.newest and ns.Version.Newer(db.newest, mine) then return db.newest end
end

local function sendVersion()
  if own() then Comms.Send(table.concat({ "V", Comms.VERSION, db.pid, own() }, "|")) end
end
local seenV = {} -- version -> when somebody else last said they run it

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
  s.hours = s.hours or ns.Hours.Default()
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
  if db.newest and not ns.Version.Parse(db.newest) then db.newest = nil end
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

-- Nothing signals while you're in a party, raid or dungeon, or outside your looking hours. Choices
-- are kept, and signalling resumes by itself. Returns "group", "hours" or nil.
function ns.PauseReason()
  if IsInGroup() then return "group" end
  local inside, kind = IsInInstance()
  if inside and (kind == "party" or kind == "raid") then return "group" end
  if not ns.Hours.Active(db.settings.hours, ns.Hours.Now()) then return "hours" end
end

function ns.Paused() return ns.PauseReason() ~= nil end

local function signalling(name) return not ns.Paused() and charLive(name) end
ns.CharLive = signalling

function ns.AnyLive()
  for name in pairs(db.chars) do
    if signalling(name) then return true end
  end
  return false
end

function ns.LiveCount()
  local n = 0
  for name in pairs(db.chars) do
    if signalling(name) then n = n + 1 end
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
    if signalling(name) then
      local key = sigKey(db.pid, name)
      ns.signals[key] = {
        pid = key, owner = db.pid, char = name, class = c.class or "", level = c.level, roles = c.roles,
        dungeons = c.dungeons, since = c.since, seq = db.signal.seq, seen = now(), mine = true,
        alerts = db.settings.announce and true or false,
      }
    end
  end
end

---------------------------------------------------------------- announcing
local function announceText(dungeonKey, res)
  local names = {}
  for _, m in ipairs(res.members) do names[#names + 1] = ns.ShortName(m.cand.char) end
  local who, where = table.concat(names, ", "), Data.NameOf(dungeonKey)
  local text
  if #res.missing > 0 then
    text = string.format("[GGI] %s, need %s (with %s)", where, table.concat(res.missing, " + "), who)
  else
    text = string.format("[GGI] %s is full: %s", where, who)
  end
  return text:sub(1, 255)
end

-- Posting to guild chat only works straight from a click (the client blocks it from timers). So a
-- ready group runs a ready check, and whoever clicks Ready last posts it.
local READY_TTL = 180
local READY_WINDOW = 30 -- seconds to ready up; whoever hasn't by then is treated as backed out
local started = {}      -- dungeon key -> { key = group key, t = when this ready check began }
local readies = {} -- dungeon key -> participantsKey -> player id -> when they readied up
local backed = {}  -- dungeon key -> player id -> when they backed out
local posting      -- { dungeon, key, text } between the click and the message showing up

local function markReady(dkey, key, owner)
  readies[dkey] = readies[dkey] or {}
  readies[dkey][key] = readies[dkey][key] or {}
  readies[dkey][key][owner] = now()
end

-- Readiness belongs to one exact group: if anyone joins or leaves, everybody readies up again.
function ns.IsReady(dkey, res, owner)
  local t = readies[dkey] and readies[dkey][res.key] and readies[dkey][res.key][owner]
  return t ~= nil and (now() - t) < READY_TTL
end

function ns.AllReady(dkey, res)
  for _, m in ipairs(res.members) do
    if not ns.IsReady(dkey, res, m.cand.owner) then return false end
  end
  return true
end

-- Seconds left to ready up for the group on screen (and the whole window), or nil.
function ns.CheckLeft(dkey)
  local s, res = started[dkey], ns.ready[dkey]
  if s and res and s.key == res.key then return math.max(0, READY_WINDOW - (now() - s.t)), READY_WINDOW end
end

local function backedOut(dkey, owner)
  local t = backed[dkey] and backed[dkey][owner]
  return t ~= nil and (now() - t) < db.settings.cooldown
end

local function inGroup(res)
  for _, m in ipairs(res.members) do
    if m.cand.mine then return true end
  end
  return false
end

-- The first dungeon whose ready group this player should be offered: key, match result, message.
function ns.NextOffer()
  if posting or not db.settings.announce or not IsInGuild() then return end
  for _, d in ipairs(Data.All()) do
    local res = ns.ready[d.key]
    if res and inGroup(res) and Election.ShouldAnnounce(ns.announced[d.key], res.key, now(), db.settings.cooldown) then
      return d.key, res, announceText(d.key, res)
    end
  end
end

-- Ready up; if that completes the group, this click is the one that posts. Must be called directly
-- from a click.
function ns.ReadyUp(dkey)
  local res = ns.ready[dkey]
  if not res then return ns.Refresh() end
  if not ns.IsReady(dkey, res, db.pid) then
    markReady(dkey, res.key, db.pid)
    Comms.Send(table.concat({ "R", Comms.VERSION, db.pid, dkey, res.key }, "|"))
  end
  if ns.AllReady(dkey, res) then return ns.PostGroup(dkey) end
  ns.Refresh()
end

-- Leave this dungeon's group. You stay signed up for everything else, and the others carry on
-- without you (or the group ends if that leaves fewer than three).
function ns.BackOut(dkey)
  backed[dkey] = backed[dkey] or {}
  backed[dkey][db.pid] = now()
  Comms.Send(table.concat({ "B", Comms.VERSION, db.pid, dkey }, "|"))
  ns.Refresh()
end

function ns.SetAlerts(on)
  db.settings.announce = on and true or false
  ns.Refresh()
  ns.Broadcast() -- guildies skip people who can't see the ready check
end

-- Must be called directly from a click.
function ns.PostGroup(dkey)
  local res = ns.ready[dkey]
  if not res then return ns.Refresh() end
  local mine = { dungeon = dkey, key = res.key, text = announceText(dkey, res) }
  posting = mine
  local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
  local ok, err = pcall(send, mine.text, "GUILD")
  if not ok then
    posting = nil
    print_("Could not post to guild chat: " .. tostring(err))
  end
  -- A blocked send still "succeeds", so only the message showing up counts.
  C_Timer.After(5, function()
    if posting ~= mine then return end
    posting = nil
    print_("That message did not show up in guild chat.")
    ns.Refresh()
  end)
  ns.Refresh()
end

local function onGuildChat(text)
  local mine = posting
  if not mine then return end
  local ok, same = pcall(function() return text == mine.text end)
  if not (ok and same) then return end
  posting = nil
  ns.announced[mine.dungeon] = { key = mine.key, t = now(), dropped = false }
  readies[mine.dungeon] = nil
  Comms.Send(table.concat({ "P", Comms.VERSION, db.pid, mine.dungeon, mine.key }, "|"))
  ns.Refresh()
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
    -- Only people who can see the ready check, and haven't backed out of this one, can be in it.
    local function poolOf()
      local pool = {}
      for _, s in ipairs(cands) do
        if s.alerts ~= false and not backedOut(d.key, s.owner) then pool[#pool + 1] = s end
      end
      return pool
    end
    local people, n = {}, 0 -- interested PLAYERS (alts of one player count once)
    for _, s in ipairs(cands) do
      if not people[s.owner] then people[s.owner] = true; n = n + 1 end
    end
    ns.counts[d.key] = n
    local res = Match.Best(poolOf())
    if res.ready then
      local s = started[d.key]
      if not s or s.key ~= res.key then
        s = { key = res.key, t = t }
        started[d.key] = s
        C_Timer.After(READY_WINDOW + 0.2, ns.Refresh) -- the window closes on its own
      end
      -- Out of time: anyone who hasn't readied up is treated as having backed out. The people who
      -- did ready up stay ready for whatever group is left.
      if t - s.t >= READY_WINDOW and not ns.AllReady(d.key, res)
        and Election.ShouldAnnounce(ns.announced[d.key], res.key, t, db.settings.cooldown) then
        local keep = {}
        for _, m in ipairs(res.members) do
          local who = m.cand.owner
          if ns.IsReady(d.key, res, who) then
            keep[#keep + 1] = who
          else
            backed[d.key] = backed[d.key] or {}
            backed[d.key][who] = t
            if m.cand.mine then Comms.Send(table.concat({ "B", Comms.VERSION, db.pid, d.key }, "|")) end
          end
        end
        res = Match.Best(poolOf())
        if res.ready then
          for _, who in ipairs(keep) do markReady(d.key, res.key, who) end
          started[d.key] = { key = res.key, t = t }
          C_Timer.After(READY_WINDOW + 0.2, ns.Refresh)
        end
      end
    end
    if res.ready then
      ns.ready[d.key] = res
    else
      started[d.key] = nil
      -- Keep the record (cooldown still applies) but note the group fell apart,
      -- so the same people re-forming later can be offered again after the cooldown.
      if ns.announced[d.key] then ns.announced[d.key].dropped = true end
    end
  end
end

function ns.Refresh()
  ns.Evaluate()
  if ns.UI and ns.UI.Refresh then ns.UI.Refresh() end
  if ns.Mini then ns.Mini.Refresh() end
  if ns.Prompt then ns.Prompt.Refresh() end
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
      if signalling(name) then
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
      dungeons = c.dungeons, since = 0, seq = db.signal.seq })
    if #probe > 250 then
      c.dungeons[key] = nil
      print_("That is too many custom dungeons to sync at once; remove some of your choices first.")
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
      dungeons = m.dungeons, since = m.since, seq = m.seq, seen = now(), alerts = m.alerts,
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
    -- Tell the newcomer our version, unless we're out of date or somebody just did.
    local asked = now()
    if own() and not ns.NewVersion() then
      C_Timer.After(1 + math.random() * 5, function()
        if (seenV[own()] or 0) < asked then sendVersion() end
      end)
    end
  elseif m.type == "V" then
    seenV[m.version] = now()
    if own() and ns.Version.Newer(m.version, own()) and (not db.newest or ns.Version.Newer(m.version, db.newest)) then
      db.newest = m.version
    end
  elseif m.type == "R" then
    markReady(m.dungeon, m.key, m.pid)
  elseif m.type == "B" then
    backed[m.dungeon] = backed[m.dungeon] or {}
    backed[m.dungeon][m.pid] = now()
  elseif m.type == "P" then
    ns.announced[m.dungeon] = { key = m.key, t = now(), dropped = false }
    readies[m.dungeon] = nil
  end
  ns.Refresh()
end

---------------------------------------------------------------------- events
local wasPaused
local function checkPause()
  local p = ns.Paused()
  if p == wasPaused then return end
  wasPaused = p
  ns.Refresh()
  ns.Broadcast() -- withdraws when pausing, re-sends when resuming
end
ns.CheckPause = checkPause

function ns.SetHours(from, to, outside)
  db.settings.hours = { from = from, to = to, outside = outside }
  checkPause()
  ns.Refresh()
end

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
      sendVersion()
      ns.Broadcast()
      ns.Refresh()
    end)
    -- Nothing runs in combat; signals simply catch up afterwards (STALE leaves headroom).
    local beats = 0
    C_Timer.NewTicker(HEARTBEAT, function()
      if InCombatLockdown() then return end
      beats = beats + 1
      if beats % 10 == 0 then sendVersion() end
      ns.Broadcast()
      ns.Refresh()
    end)
    C_Timer.NewTicker(10, function() -- prune guildmates who stopped sending heartbeats
      if InCombatLockdown() then return end
      ns.CheckPause() -- looking hours start and end on the clock
      ns.Refresh()
    end)
  elseif event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_ENTERING_WORLD" then
    if db then checkPause() end
  elseif event == "PLAYER_LEVEL_UP" then
    registerCurrentChar() -- the API can lag a tick behind on this event
    C_Timer.After(1, function() registerCurrentChar(); ns.Refresh() end)
  elseif event == "CHAT_MSG_ADDON" then
    onAddonMessage(...)
  elseif event == "CHAT_MSG_GUILD" then
    onGuildChat(...)
  elseif event == "PLAYER_REGEN_DISABLED" then
    if ns.Prompt then C_Timer.After(0.1, ns.Prompt.Refresh) end
  elseif event == "PLAYER_REGEN_ENABLED" then
    ns.Refresh()
  elseif event == "ADDON_ACTION_BLOCKED" then
    if ... == ADDON then
      posting = nil
      print_("|cffff5555Blizzard blocked the guild chat post.|r Please type it yourself and report this.")
    end
  end
end)
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("CHAT_MSG_ADDON")
f:RegisterEvent("PLAYER_LEVEL_UP")
f:RegisterEvent("ADDON_ACTION_BLOCKED")
f:RegisterEvent("CHAT_MSG_GUILD")
f:RegisterEvent("GROUP_ROSTER_UPDATE")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:RegisterEvent("PLAYER_REGEN_DISABLED")
f:RegisterEvent("PLAYER_REGEN_ENABLED")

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
    print_("All dungeon choices cleared on every character.")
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
    if v == "on" then ns.SetAlerts(true) elseif v == "off" then ns.SetAlerts(false) end
    print_("Group alerts are " .. (db.settings.announce and "ON" or "OFF") .. ".")
  elseif cmd == "cooldown" and tonumber(rest) then
    db.settings.cooldown = math.max(0, tonumber(rest)) * 60
    print_("Announce cooldown: " .. tonumber(rest) .. " min.")
  elseif cmd == "status" then
    local n = 0
    for _ in pairs(ns.signals) do n = n + 1 end
    print_(string.format("%d guildie(s) signalling. Group alerts %s. Your id: %s", n,
      db.settings.announce and "ON" or "OFF", db.pid))
  else
    print_("/ggi (open window), /ggi withdraw, /ggi announce on/off, /ggi cooldown <min>")
    print_("/ggi add <dungeon>, /ggi remove <dungeon>, /ggi hide/unhide <character>, /ggi hidden, /ggi forget <character>, /ggi status")
    print_("/ggi bar (collapse to the compact bar), /ggi minimap (show or hide the minimap button)")
  end
end
