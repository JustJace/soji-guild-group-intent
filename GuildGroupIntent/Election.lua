-- Pure Lua: whether announcing a ready group is still warranted.
local _, ns = ...
local Election = {}
ns.Election = Election

-- rec = { key = participant-set key, t = time, dropped = bool } for the last announcement
-- of this dungeon. A group that has stayed ready continuously is never announced twice.
-- Any other re-announcement (changed group, or the group fell apart and re-formed)
-- must wait out the cooldown, so toggling a dungeon on/off can't spam guild chat.
function Election.ShouldAnnounce(rec, key, now, cooldown)
  if not rec then return true end
  if rec.key == key and not rec.dropped then return false end
  return (now - rec.t) >= cooldown
end
