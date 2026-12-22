-- When to signal: a start and stop time on a 24 hour line, applied either inside or outside that
-- range (so overnight ranges work too). Times are minutes after local midnight, 0 to 1440.
-- The top half is pure Lua; the bottom half draws the slider and is only called by UI.lua.
local _, ns = ...
local Hours = {}
ns.Hours = Hours

Hours.DAY, Hours.STEP = 1440, 30

function Hours.Default() return { from = 0, to = Hours.DAY, outside = false } end

function Hours.Active(h, minute)
  local inside = minute >= h.from and minute < h.to
  if h.outside then return not inside end
  return inside
end

-- Nearest step for a 0..1 position along the line, keeping the handles at least one step apart.
function Hours.Drag(h, which, frac)
  local v = math.floor(frac * Hours.DAY / Hours.STEP + 0.5) * Hours.STEP
  if which == "from" then
    h.from = math.max(0, math.min(v, h.to - Hours.STEP))
  else
    h.to = math.min(Hours.DAY, math.max(v, h.from + Hours.STEP))
  end
end

function Hours.Time(minute, military)
  local hh, mm = math.floor(minute / 60), minute % 60
  if military then return string.format("%02d:%02d", hh, mm) end
  local suffix = (hh % 24) < 12 and "AM" or "PM"
  return string.format("%d:%02d %s", (hh % 12 == 0) and 12 or (hh % 12), mm, suffix)
end

function Hours.Describe(h, military)
  if h.from == 0 and h.to == Hours.DAY then
    return h.outside and "Never looking for groups" or "Looking for groups at any time"
  end
  local from, to = Hours.Time(h.from, military), Hours.Time(h.to, military)
  if h.to == Hours.DAY and not military then to = "midnight" end
  if h.outside then return "Looking for groups any time except " .. from .. " to " .. to end
  return "Looking for groups from " .. from .. " to " .. to
end

function Hours.Now()
  local t = date("*t")
  return t.hour * 60 + t.min
end

---------------------------------------------------------------- widget
Hours.HEIGHT = 64
Hours.TEXT_Y = 50 -- centre of the message line, above the bottom of the window
local CHIP_W, HANDLE_W = 136, 10

local function military() return GetCVarBool and GetCVarBool("timeMgrUseMilitaryTime") and true or false end

-- Returns a frame; call frame:Update(width) on every window refresh. onChange(from, to, outside)
-- is called when a drag ends or the switch is clicked.
function Hours.Build(parent, get, onChange)
  local S, T = ns.Skin, ns.Theme
  local c = T.c
  local f = CreateFrame("Frame", nil, parent)
  f:SetHeight(Hours.HEIGHT)

  local sep = S.tex(f, "BORDER", { 1, 1, 1, 0.07 })
  sep:SetPoint("TOPLEFT"); sep:SetPoint("TOPRIGHT"); S.strip(sep, 1, true)

  local readout = S.text(f, T.font, 11)
  readout:SetPoint("LEFT", f, "BOTTOMLEFT", 0, Hours.TEXT_Y)

  local track = CreateFrame("Frame", nil, f)
  track:SetHeight(18)
  track:SetPoint("BOTTOMLEFT", 0, 16)
  local base = S.tex(track, "BACKGROUND", { 1, 1, 1, 0.10 })
  base:SetPoint("LEFT"); base:SetPoint("RIGHT"); S.strip(base, 6, true)
  local fills = { S.tex(track, "ARTWORK", c.ready), S.tex(track, "ARTWORK", c.ready) }

  local marks = {}
  for i = 0, 4 do
    marks[i] = S.text(f, T.font, 9, c.dim, i == 0 and "LEFT" or (i == 4 and "RIGHT" or "CENTER"))
  end

  local state, dragging -- state = the values on screen; dragging = "from" | "to" | nil
  local handles = {}

  local function span(fill, a, b, width)
    fill:ClearAllPoints()
    if b <= a then fill:Hide(); return end
    fill:SetPoint("LEFT", track, "LEFT", a / Hours.DAY * width, 0)
    fill:SetSize((b - a) / Hours.DAY * width, 4)
    fill:Show()
  end

  local function draw()
    local width = track:GetWidth()
    if state.outside then -- the green part is always the time you are looking
      span(fills[1], 0, state.from, width); span(fills[2], state.to, Hours.DAY, width)
    else
      span(fills[1], state.from, state.to, width); span(fills[2], 0, 0, width)
    end
    for which, h in pairs(handles) do
      h:ClearAllPoints()
      h:SetPoint("CENTER", track, "LEFT", state[which] / Hours.DAY * width, 0)
    end
    readout:SetText(Hours.Describe(state, military()))
  end

  local function stop()
    if not dragging then return end
    dragging = nil
    track:SetScript("OnUpdate", nil)
    onChange(state.from, state.to, state.outside)
  end

  local function follow()
    local x = GetCursorPosition() / track:GetEffectiveScale() - track:GetLeft()
    Hours.Drag(state, dragging, x / track:GetWidth())
    draw()
  end

  for _, which in ipairs({ "from", "to" }) do
    local h = CreateFrame("Button", nil, track)
    h:SetSize(HANDLE_W, 16)
    h:SetFrameLevel(track:GetFrameLevel() + 2)
    S.tex(h, "ARTWORK", { 0.92, 0.94, 0.96 }):SetAllPoints()
    S.tex(h, "HIGHLIGHT", c.ready):SetAllPoints()
    h:SetScript("OnMouseDown", function(_, button)
      if button ~= "LeftButton" then return end
      dragging = which
      track:SetScript("OnUpdate", follow)
    end)
    h:SetScript("OnMouseUp", stop)
    h:SetScript("OnHide", stop) -- the window can close mid-drag
    handles[which] = h
  end

  local switch = T.makeChip(f, CHIP_W, 22, 11)
  switch:SetPoint("LEFT", track, "RIGHT", HANDLE_W / 2 + T.m.gap, 0) -- a gap past the handle at full travel
  switch:SetScript("OnClick", function()
    onChange(state.from, state.to, not state.outside)
  end)
  switch:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Looking hours", 1, 1, 1)
    GameTooltip:AddLine("Click to choose whether you're looking during the hours between the two handles, "
      .. "or outside them. Uses your computer's clock.", c.dim[1], c.dim[2], c.dim[3], true)
    GameTooltip:Show()
  end)
  switch:SetScript("OnLeave", function() GameTooltip:Hide() end)

  -- width = the room available for the slider and its switch together.
  function f.Update(_, width)
    local w = width - CHIP_W - HANDLE_W / 2 - T.m.gap
    track:SetWidth(w)
    for i = 0, 4 do
      local m = i * Hours.DAY / 4
      local label = military() and string.format("%02d", m / 60)
        or ({ "12a", "6a", "12p", "6p", "12a" })[i + 1]
      marks[i]:SetText(label)
      marks[i]:ClearAllPoints()
      local point = i == 0 and "TOPLEFT" or (i == 4 and "TOPRIGHT" or "TOP")
      marks[i]:SetPoint(point, track, "BOTTOMLEFT", i / 4 * w, -1)
    end
    if not dragging then
      local h = get()
      state = { from = h.from, to = h.to, outside = h.outside }
    end
    switch.label:SetText(state.outside and "Outside these hours" or "During these hours")
    switch:Skin(state.outside and "off" or "on", c.ready[1], c.ready[2], c.ready[3])
    draw()
  end

  return f
end
