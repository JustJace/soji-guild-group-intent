-- Pure Lua (no WoW API): decides whether a set of signals can form a group.
-- A candidate is { pid = "<player id>", since = <number>, roles = { T=true, H=true, D=true } }.
-- Candidates are signed-up CHARACTERS (key "<player>/<char>"), but a PLAYER fills at most ONE slot:
-- alts of the same player never count twice. A candidate may carry `owner` (the player id).
local _, ns = ...
local Match = {}
ns.Match = Match

Match.SLOTS = { "T", "H", "D", "D", "D" } -- a standard 5-man
Match.MIN_GROUP = 3

local function older(a, b)
  if a.since ~= b.since then return a.since < b.since end
  return a.pid < b.pid
end

-- Returns { size, members = { {pid, role, cand}... }, pids = {sorted}, key, missing = {"Tank",...} }
-- Maximum bipartite matching of players to slots (Kuhn). Earlier signalers get priority,
-- and once a player is matched they are never dropped, so the result is stable and
-- identical on every client that sees the same signals.
function Match.Best(cands)
  -- Collapse characters into players: union of roles, earliest signup.
  local byOwner, list = {}, {}
  for _, c in ipairs(cands) do
    local o = c.owner or c.pid:match("^[^/]+") or c.pid
    local p = byOwner[o]
    if not p then
      p = { pid = o, since = c.since, roles = {}, chars = {} }
      byOwner[o] = p
      list[#list + 1] = p
    end
    if c.since < p.since then p.since = c.since end
    for r in pairs(c.roles) do if c.roles[r] then p.roles[r] = true end end
    p.chars[#p.chars + 1] = c
  end
  table.sort(list, older)

  local slots = Match.SLOTS
  local owner = {} -- slot index -> list index

  local function try(i, seen)
    local c = list[i]
    for s, role in ipairs(slots) do
      if c.roles[role] and not seen[s] then
        seen[s] = true
        if not owner[s] or try(owner[s], seen) then
          owner[s] = i
          return true
        end
      end
    end
    return false
  end

  for i = 1, #list do try(i, {}) end

  local members, pids = {}, {}
  local have = { T = 0, H = 0, D = 0 }
  for s, role in ipairs(slots) do
    local i = owner[s]
    if i then
      local best -- the player's earliest character that can fill this role
      for _, c in ipairs(list[i].chars) do
        if c.roles[role] and (not best or older(c, best)) then best = c end
      end
      members[#members + 1] = { pid = best.pid, role = role, cand = best }
      pids[#pids + 1] = best.pid
      have[role] = have[role] + 1
    end
  end
  table.sort(pids)

  local missing = {}
  if have.T < 1 then missing[#missing + 1] = "Tank" end
  if have.H < 1 then missing[#missing + 1] = "Healer" end
  if have.D < 3 then missing[#missing + 1] = (3 - have.D) .. " DPS" end

  return {
    size = #members,
    members = members,
    pids = pids,
    key = table.concat(pids, ","),
    missing = missing,
    ready = #members >= Match.MIN_GROUP,
  }
end
