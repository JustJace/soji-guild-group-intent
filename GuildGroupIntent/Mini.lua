-- Two small satellites of the main window:
--   * the MINIMAP BUTTON: a party-of-three glyph on the standard round button. No text (it is
--     ~20px); state is carried by colour alone - grey idle, green signalling, pulsing gold when a
--     group is ready. Hover for details.
--   * the COMPACT BAR: what the window collapses to. One slim, draggable strip that shows who is
--     live (class crests) and how close each dungeon is to a group (RFC 2/3, WC ready).
-- Both read the same summary, so they never disagree.
local _, ns = ...
local Data, S = ns.Data, ns.Skin
local Mini = {}
ns.Mini = Mini

local GLYPH = S.GLYPH
local IDLE, LIVE, READY = { 0.62, 0.66, 0.72 }, { 0.30, 0.85, 0.50 }, { 1.00, 0.82, 0.35 }
local DIM, TEXT = { 0.50, 0.55, 0.62 }, { 0.92, 0.94, 0.96 }
local atan2 = math.atan2 or math.atan

local function hex(c)
  return string.format("|cff%02x%02x%02x", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5),
    math.floor(c[3] * 255 + 0.5))
end

---------------------------------------------------------------- shared summary
-- { live = n, chars = {names, highest level first}, dungeons = { {d, abbr, count, ready, res} },
--   readyN = n }. `dungeons` covers what your live characters are signed up for, ready groups
-- first, then the fullest.
function Mini.Summary()
  local db = ns.db
  local out = { live = 0, chars = {}, dungeons = {}, readyN = 0 }
  if not db then return out end
  local seen = {}
  for _, name in ipairs(ns.CharList(false)) do
    if ns.CharLive(name) then
      out.live = out.live + 1
      out.chars[#out.chars + 1] = name
      for key in pairs(db.chars[name].dungeons) do
        local d = Data.Get(key)
        if d and not seen[key] then
          seen[key] = true
          local res = ns.ready[key]
          out.dungeons[#out.dungeons + 1] = {
            d = d, abbr = Data.Abbr(d), count = ns.counts[key] or 0, ready = res ~= nil, res = res,
          }
          if res then out.readyN = out.readyN + 1 end
        end
      end
    end
  end
  table.sort(out.dungeons, function(a, b)
    if a.ready ~= b.ready then return a.ready end
    if a.count ~= b.count then return a.count > b.count end
    return a.abbr < b.abbr
  end)
  return out
end

local function stateColour(sum)
  if sum.readyN > 0 then return READY end
  if sum.live > 0 then return LIVE end
  return IDLE
end

-- "RFC ready" / "RFC 2/3": the 3 is the group size that triggers an announcement; a dungeon that
-- has 3 signups but can't staff the roles shows 2/3 rather than a misleading full bar.
local function progress(e)
  if e.ready then return "ready" end
  return math.min(e.count, 2) .. "/3"
end

---------------------------------------------------------------- tooltip
local function fillTooltip(owner, anchor, hints)
  local sum = Mini.Summary()
  GameTooltip:SetOwner(owner, anchor)
  GameTooltip:AddLine("Soji's Guild Group Intent", 1, 1, 1)
  local newer = ns.NewVersion()
  if newer then GameTooltip:AddLine("New Version Available - " .. newer, 0.92, 0.80, 0.48) end
  if sum.live == 0 then
    GameTooltip:AddLine(ns.Paused() and (ns.PauseReason() == "hours" and "Paused until your looking hours." or "Paused while grouped or in a dungeon.") or "Not signalling.", DIM[1], DIM[2], DIM[3])
  else
    GameTooltip:AddLine(sum.live == 1 and "1 character live" or (sum.live .. " characters live"),
      LIVE[1], LIVE[2], LIVE[3])
    for i, e in ipairs(sum.dungeons) do
      if i > 6 then break end
      local c = e.ready and READY or TEXT
      GameTooltip:AddDoubleLine(e.d.name, progress(e), c[1], c[2], c[3],
        e.ready and READY[1] or DIM[1], e.ready and READY[2] or DIM[2], e.ready and READY[3] or DIM[3])
    end
  end
  for _, h in ipairs(hints) do GameTooltip:AddLine(h, DIM[1], DIM[2], DIM[3]) end
  GameTooltip:Show()
end

---------------------------------------------------------------- minimap button
local btn

local function place()
  local angle = math.rad((ns.db.settings.minimap or {}).angle or 215)
  local x, y = math.cos(angle), math.sin(angle)
  local shape = GetMinimapShape and GetMinimapShape() or "ROUND"
  if shape ~= "ROUND" then -- square minimaps: ride the edge, not the circle
    local m = math.max(math.abs(x), math.abs(y))
    x, y = x / m, y / m
  end
  local r = Minimap:GetWidth() / 2 + 5
  btn:ClearAllPoints()
  btn:SetPoint("CENTER", Minimap, "CENTER", x * r, y * r)
end

local function dragging()
  local mx, my = GetCursorPosition()
  local scale = Minimap:GetEffectiveScale()
  local cx, cy = Minimap:GetCenter()
  local s = ns.db.settings
  s.minimap = s.minimap or {}
  s.minimap.angle = math.deg(atan2(my / scale - cy, mx / scale - cx))
  place()
end

local function buildButton()
  if btn or not Minimap then return end
  btn = CreateFrame("Button", "GGIMinimapButton", Minimap)
  btn:SetSize(31, 31)
  btn:SetFrameStrata("MEDIUM"); btn:SetFrameLevel(8)
  btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  btn:RegisterForDrag("LeftButton")

  -- Standard minimap-button anatomy: dark disc, glyph, gold ring on top.
  local bg = btn:CreateTexture(nil, "BACKGROUND")
  bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  bg:SetSize(20, 20); bg:SetPoint("TOPLEFT", 7, -5)
  btn.icon = btn:CreateTexture(nil, "ARTWORK")
  btn.icon:SetTexture(GLYPH)
  btn.icon:SetSize(20, 20); btn.icon:SetPoint("CENTER", btn, "CENTER", 0, 1)
  local ring = btn:CreateTexture(nil, "OVERLAY")
  ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  ring:SetSize(53, 53); ring:SetPoint("TOPLEFT")
  -- "group ready" halo that breathes
  btn.glow = btn:CreateTexture(nil, "OVERLAY", nil, 1)
  btn.glow:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  btn.glow:SetBlendMode("ADD"); btn.glow:SetVertexColor(READY[1], READY[2], READY[3], 1)
  btn.glow:SetSize(31, 31); btn.glow:SetPoint("CENTER", btn, "CENTER", 0, 0)
  btn.glow:Hide()
  btn.pulse = btn.glow:CreateAnimationGroup()
  btn.pulse:SetLooping("BOUNCE")
  local a = btn.pulse:CreateAnimation("Alpha")
  a:SetFromAlpha(0.15); a:SetToAlpha(1); a:SetDuration(0.9); a:SetSmoothing("IN_OUT")
  btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

  btn:SetScript("OnClick", function(_, which)
    if which == "RightButton" then Mini.ToggleBar() else ns.UI.Toggle() end
  end)
  btn:SetScript("OnDragStart", function(self)
    GameTooltip:Hide()
    self.icon:SetAlpha(0.6)
    self:SetScript("OnUpdate", dragging)
  end)
  btn:SetScript("OnDragStop", function(self)
    self:SetScript("OnUpdate", nil)
    self.icon:SetAlpha(1)
  end)
  btn:SetScript("OnEnter", function(self)
    fillTooltip(self, "ANCHOR_LEFT", {
      " ", "Left-click: open or close the window",
      "Right-click: compact bar", "Drag: move this button",
    })
  end)
  btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
  place()
end

local function refreshButton()
  if not btn then return end
  local hide = (ns.db.settings.minimap or {}).hide
  btn:SetShown(not hide)
  if hide then return end
  local sum = Mini.Summary()
  local c = stateColour(sum)
  btn.icon:SetVertexColor(c[1], c[2], c[3], 1)
  if sum.readyN > 0 then
    btn.glow:Show()
    if not btn.pulse:IsPlaying() then btn.pulse:Play() end
  else
    btn.pulse:Stop()
    btn.glow:Hide()
  end
end

function Mini.SetMinimapShown(show)
  local s = ns.db.settings
  s.minimap = s.minimap or {}
  s.minimap.hide = (not show) or nil
  if show then buildButton() end
  refreshButton()
end

---------------------------------------------------------------- compact bar
local bar
local MAX_ICONS = 5

local function buildBar()
  if bar then return end
  bar = CreateFrame("Button", "GGICompactBar", UIParent)
  bar:SetHeight(30)
  bar:SetFrameStrata("HIGH")
  bar:SetMovable(true); bar:SetClampedToScreen(true)
  bar:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  bar:RegisterForDrag("LeftButton")
  bar:Hide()

  local fill = S.tex(bar, "BACKGROUND", { 0.07, 0.08, 0.10, 0.96 }); fill:SetAllPoints()
  S.outline(bar, 1, { 1, 1, 1, 0.10 }, "BORDER")
  bar.hover = S.tex(bar, "ARTWORK", { 1, 1, 1, 0.04 }); bar.hover:SetAllPoints(); bar.hover:Hide()

  bar.logo = S.logo(bar, 18, IDLE) -- tinted by state, like the minimap button
  bar.idle = S.text(bar, S.FRIZ, 11, DIM)
  bar.more = S.text(bar, S.FRIZ, 10, DIM)
  bar.crests = {}
  bar.dungeons = S.text(bar, S.FRIZ, 12, TEXT)
  bar.dungeons:SetWordWrap(false)

  -- Expand button: a small hollow square, the universal "maximise" mark.
  bar.expand = CreateFrame("Button", nil, bar)
  bar.expand:SetSize(22, 22)
  bar.expand:SetPoint("RIGHT", -6, 0)
  local box = CreateFrame("Frame", nil, bar.expand)
  box:SetSize(10, 10); box:SetPoint("CENTER")
  bar.expand.box = S.outline(box, 1.5, { 1, 1, 1, 0.65 }, "OVERLAY")
  bar.expand:SetScript("OnClick", function() ns.UI.Restore() end)
  bar.expand:SetScript("OnEnter", function(self)
    self.box:Set(1, 1, 1, 1)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Expand", 1, 1, 1)
    GameTooltip:Show()
  end)
  bar.expand:SetScript("OnLeave", function(self) self.box:Set(1, 1, 1, 0.65); GameTooltip:Hide() end)

  bar:SetScript("OnDragStart", function(self) GameTooltip:Hide(); self:StartMoving() end)
  bar:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local a, _, b, x, y = self:GetPoint()
    ns.db.ui.barPos = { a, b, x, y }
  end)
  bar:SetScript("OnClick", function(_, which)
    if which == "RightButton" then Mini.HideBar() else ns.UI.Restore() end
  end)
  bar:SetScript("OnEnter", function(self)
    self.hover:Show()
    fillTooltip(self, "ANCHOR_BOTTOM", {
      " ", "Click: expand the window", "Right-click: hide this bar", "Drag: move",
    })
  end)
  bar:SetScript("OnLeave", function(self) self.hover:Hide(); GameTooltip:Hide() end)
end

local function crest(i)
  local t = bar.crests[i]
  if not t then
    t = bar:CreateTexture(nil, "ARTWORK")
    t:SetSize(18, 18)
    bar.crests[i] = t
  end
  return t
end

local function refreshBar()
  if not bar or not bar:IsShown() then return end
  local db, sum = ns.db, Mini.Summary()
  local c = stateColour(sum)
  bar.logo:SetVertexColor(c[1], c[2], c[3], 1)

  local x = 8
  bar.logo:ClearAllPoints(); bar.logo:SetPoint("LEFT", bar, "LEFT", x, 0)
  x = x + 18 + 8

  for _, t in ipairs(bar.crests) do t:Hide() end
  bar.more:Hide()
  if sum.live == 0 then
    bar.idle:SetText(ns.Paused() and "paused" or "not signalling")
    bar.idle:Show()
    bar.idle:ClearAllPoints(); bar.idle:SetPoint("LEFT", bar, "LEFT", x, 0)
    x = x + bar.idle:GetStringWidth()
  else
    bar.idle:Hide()
    for i = 1, math.min(sum.live, MAX_ICONS) do
      local ch = db.chars[sum.chars[i]]
      local t = crest(i)
      local r, g, b = 0.9, 0.9, 0.9
      local cc = ch.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[ch.class]
      if cc then r, g, b = cc.r, cc.g, cc.b end
      S.classIcon(t, ch.class, r, g, b)
      t:ClearAllPoints(); t:SetPoint("LEFT", bar, "LEFT", x, 0)
      t:Show()
      x = x + 18 + 3
    end
    if sum.live > MAX_ICONS then
      bar.more:SetText("+" .. (sum.live - MAX_ICONS))
      bar.more:ClearAllPoints(); bar.more:SetPoint("LEFT", bar, "LEFT", x + 1, 0)
      bar.more:Show()
      x = x + bar.more:GetStringWidth() + 4
    end
  end

  -- up to three dungeon chips, ready ones gold
  local parts = {}
  for i, e in ipairs(sum.dungeons) do
    if i > 3 then break end
    parts[#parts + 1] = hex(e.ready and READY or DIM) .. e.abbr .. "|r " ..
      hex(e.ready and READY or TEXT) .. progress(e) .. "|r"
  end
  if #parts > 0 then
    x = x + 8
    bar.dungeons:SetText(table.concat(parts, "    "))
    bar.dungeons:ClearAllPoints(); bar.dungeons:SetPoint("LEFT", bar, "LEFT", x, 0)
    bar.dungeons:Show()
    x = x + bar.dungeons:GetStringWidth()
  else
    bar.dungeons:SetText(""); bar.dungeons:Hide()
  end
  bar:SetWidth(x + 12 + 22 + 6)
end

-- Show the bar at its own saved spot (independent of the window's). The very first time, it lands
-- on the window's top-left corner as if the window folded up; failing that, upper middle.
function Mini.ShowBar(fromFrame)
  buildBar()
  local db = ns.db
  db.ui = db.ui or {}
  bar:ClearAllPoints()
  local left, top = fromFrame and fromFrame:GetLeft(), fromFrame and fromFrame:GetTop()
  if db.ui.barPos then
    local p = db.ui.barPos
    bar:SetPoint(p[1], UIParent, p[2], p[3], p[4])
  elseif left and top then
    local sc = fromFrame:GetScale()
    bar:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left * sc, top * sc)
    local a, _, b, x, y = bar:GetPoint()
    db.ui.barPos = { a, b, x, y } -- from now on the bar keeps its own spot
  else
    bar:SetPoint("TOP", UIParent, "TOP", 0, -120)
  end
  bar:Show()
  refreshBar()
end

function Mini.HideBar()
  if bar then bar:Hide() end
  if ns.db and ns.db.ui then ns.db.ui.minimized = nil end
end

function Mini.BarShown() return bar and bar:IsShown() end

-- Right-click on the minimap button: collapse the window to the bar, or put the bar away.
function Mini.ToggleBar()
  if Mini.BarShown() then Mini.HideBar() else ns.UI.Minimize() end
end

---------------------------------------------------------------- lifecycle
function Mini.Refresh()
  if not ns.db then return end
  refreshButton()
  refreshBar()
end

function Mini.Init()
  local db = ns.db
  db.ui = db.ui or {}
  db.settings.minimap = db.settings.minimap or { angle = 215 }
  if not db.settings.minimap.hide then buildButton() end
  if db.ui.minimized then Mini.ShowBar(nil) end
  Mini.Refresh()
end
