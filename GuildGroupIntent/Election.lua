-- Pure Lua: who announces, and whether an announcement is still warranted.
local _, ns = ...
local Election = {}
ns.Election = Election

-- Every client sees the same participants, so "lowest player id" is a rule all of them
-- agree on without any negotiation.
function Election.Elect(pids)
  local best
  for _, pid in ipairs(pids) do
    if not best or pid < best then best = pid end
  end
  return best
end

-- rec = { key = participant-set key, t = time, dropped = bool } for the last announcement
-- of this dungeon. A group that has stayed ready continuously is never announced twice.
-- Any other re-announcement (changed group, or the group fell apart and re-formed)
-- must wait out the cooldown, so toggling a dungeon on/off can't spam guild chat.
function Election.ShouldAnnounce(rec, key, now, cooldown)
  if not rec then return true end
  if rec.key == key and not rec.dropped then return false end
  return (now - rec.t) >= cooldown
end
