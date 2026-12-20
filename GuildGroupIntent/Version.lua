-- Version strings look like "v1.60.1.4" or "v1.60.1.4-beta": the game version, then a build number.
-- Pure Lua, no WoW API.
local _, ns = ...
local Version = {}
ns.Version = Version

-- Returns { 1, 60, 1, 4 }, isPrerelease  -- or nil when the text is not a version.
function Version.Parse(text)
  if type(text) ~= "string" or #text > 24 then return nil end
  local a, b, c, d, rest = text:match("^v(%d%d?%d?%d?)%.(%d%d?%d?%d?)%.(%d%d?%d?%d?)%.(%d%d?%d?%d?)(.*)$")
  if not a then return nil end
  if rest ~= "" and rest ~= "-beta" and rest ~= "-alpha" then return nil end
  return { tonumber(a), tonumber(b), tonumber(c), tonumber(d) }, rest ~= ""
end

-- Is `theirs` something `mine` should be updated to? Equal numbers are not newer (a beta and its
-- release share a number), and release users are never pointed at a beta.
function Version.Newer(theirs, mine)
  local t, tPre = Version.Parse(theirs)
  local m, mPre = Version.Parse(mine)
  if not (t and m) then return false end
  if tPre and not mPre then return false end
  for i = 1, 4 do
    if t[i] ~= m[i] then return t[i] > m[i] end
  end
  return false
end
