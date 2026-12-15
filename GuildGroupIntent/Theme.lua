-- The look of the window: flat dark panel, ringed class portrait + big gold level on every
-- character row, soft colour washes for selected buttons, our own sharp role emblems.
-- This file only BUILDS widgets; behaviour lives in UI.lua and Grid.lua.
--
--   m          metrics (pad, titleH, headH, rowH, footH, cellW, cellH, cellGap, leftW, rightW,
--              nameX, roleX, roleStep, roleSize, minW)
--   c          colours (dim, ready, accent) used for status text and tooltips
--   makeFrame()                -> window frame with .titleFS
--   makeChip(parent, w, h, sz) -> Button with .label, .ready and :Skin(state, r, g, b)
--                                 state is "off", "on" (live) or "partial" (ticked, not live)
--   makeRow(parent)            -> character row with .name, .info and :Skin(r, g, b, live, o)
--   makeRoleChip(parent, w, h) -> role emblem button, :Skin(state, r, g, b)
local _, ns = ...
local S = ns.Skin

local TEXT, DIM = { 0.92, 0.94, 0.96 }, { 0.50, 0.55, 0.62 }
local READY, ACCENT = { 0.30, 0.85, 0.50 }, { 0.20, 0.75, 0.85 }
local GOLD = { 0.92, 0.80, 0.48 }
local OFF = { 0.10, 0.11, 0.14, 1 }
-- Forward slashes on purpose: legal in WoW paths and immune to backslash-escape mistakes.
local MEDIA = "Interface/AddOns/GuildGroupIntent/media/"
local EYE_HIDE, EYE_SHOW = MEDIA .. "eye_hide.tga", MEDIA .. "eye_show.tga"
-- Our own emblems (tools/make-role-icons.ps1): white 128px TGAs, tinted at draw time.
local GLYPH = {
  T = MEDIA .. "role_tank.tga",
  H = MEDIA .. "role_healer.tga",
  D = MEDIA .. "role_damage.tga",
}

local T = {
  title = "Guild Group Intent",
  font = S.FRIZ,
  m = {
    pad = 14, titleH = 34, headH = 8, footH = 52, minW = 720,
    cellW = 46, cellGap = 3, cellH = 34, rowH = 54,
    -- left block: portrait 12-54 | level 62-94 (centred) | name 104-212 | roles 224-338
    -- (40 apart) | dungeon buttons start 352 | eye in the last rightW px of the row.
    -- nameX is fixed, so names always line up.
    leftW = 352, rightW = 40, nameX = 104, roleX = 224, roleStep = 40, roleSize = 34,
  },
  c = { dim = DIM, ready = READY, accent = ACCENT },
}
ns.Theme = T
T.glyph = GLYPH

---------------------------------------------------------------- window + chips
function T.makeFrame()
  local f = S.newFrame()
  S.tex(f, "BACKGROUND", { 0.07, 0.08, 0.10, 0.97 }):SetAllPoints()
  S.outline(f, 1, { 1, 1, 1, 0.12 })
  local line = S.tex(f, "ARTWORK", ACCENT)
  line:SetPoint("TOPLEFT", 0, -T.m.titleH); line:SetPoint("TOPRIGHT", 0, -T.m.titleH); line:SetHeight(1)
  f.titleFS = S.text(f, S.FRIZ, 14, TEXT)
  f.titleFS:SetPoint("LEFT", f, "TOPLEFT", 36, -T.m.titleH / 2)
  S.logo(f, 18, READY):SetPoint("LEFT", f, "TOPLEFT", 12, -T.m.titleH / 2)
  return f
end

function T.makeChip(parent, w, h, size)
  local b = S.baseChip(parent, w, h, T.font, size)
  b.bg = S.tex(b, "BACKGROUND", OFF); b.bg:SetAllPoints()
  S.tex(b, "HIGHLIGHT", { 1, 1, 1, 0.10 }):SetAllPoints()
  function b.Skin(self, state, r, g, bl)
    if state == "on" or state == "partial" then
      local k = (state == "on") and 1 or 0.5
      local keep = 0.5 + 0.5 * k
      self.bg:SetVertexColor(r, g, bl, 0.20 * k)
      self.label:SetTextColor(S.lift(r, 0.7) * keep, S.lift(g, 0.7) * keep, S.lift(bl, 0.7) * keep)
    else
      self.bg:SetVertexColor(OFF[1], OFF[2], OFF[3], 1)
      self.label:SetTextColor(DIM[1] * 0.8, DIM[2] * 0.8, DIM[3] * 0.8)
    end
  end
  return b
end

---------------------------------------------------------------- character row
function T.makeRow(parent)
  local m = T.m
  local row = CreateFrame("Frame", nil, parent)
  row.live = S.tex(row, "BACKGROUND", { ACCENT[1], ACCENT[2], ACCENT[3], 0.07 }); row.live:SetAllPoints()
  local sep = S.tex(row, "BORDER", { 1, 1, 1, 0.07 })
  sep:SetPoint("BOTTOMLEFT"); sep:SetPoint("BOTTOMRIGHT"); sep:SetHeight(1)
  row.flare = row:CreateTexture(nil, "ARTWORK")
  row.flare:SetPoint("TOPLEFT"); row.flare:SetPoint("BOTTOMLEFT"); row.flare:SetWidth(210)

  row.ringF = CreateFrame("Frame", nil, row)
  row.ringF:SetSize(42, 42); row.ringF:SetPoint("LEFT", 12, 0)
  row.icon = row.ringF:CreateTexture(nil, "ARTWORK")
  row.icon:SetPoint("TOPLEFT", 3, -3); row.icon:SetPoint("BOTTOMRIGHT", -3, 3)
  row.ring = S.outline(row.ringF, 2, { 1, 1, 1, 0.3 }, "OVERLAY")

  row.name = S.text(row, T.font, 13, TEXT)
  row.name:SetPoint("TOPLEFT", m.nameX, -10); row.name:SetWidth(108); row.name:SetWordWrap(false)
  row.info = S.text(row, T.font, 10, DIM)
  row.info:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3); row.info:SetWidth(108)
  row.info:SetWordWrap(false)
  row.lvl = S.text(row, T.font, 22, GOLD, "CENTER")
  row.lvl:SetShadowOffset(1, -1); row.lvl:SetShadowColor(0, 0, 0, 1)
  row.lvl:SetWidth(32)
  row.lvl:SetPoint("CENTER", row, "LEFT", 78, 0)  -- centred in the 62-94 column

  -- Hide / restore: an eye icon at the far right edge, centred vertically so it lines up down every
  -- row. Quiet at rest, brighter while the mouse is anywhere over the row, brightest (with a glow)
  -- on the icon itself. A hidden character - only visible while the footer's Hidden chip is on -
  -- shows an open eye and its row is dimmed.
  row.hideBtn = CreateFrame("Button", nil, row)
  row.hideBtn:SetSize(24, 24)
  row.hideBtn:SetPoint("RIGHT", row, "RIGHT", -10, 0) -- m.rightW reserves the room
  row.hideBtn.icon = row.hideBtn:CreateTexture(nil, "ARTWORK")
  row.hideBtn.icon:SetSize(18, 18); row.hideBtn.icon:SetPoint("CENTER")
  row.hideBtn.glow = row.hideBtn:CreateTexture(nil, "HIGHLIGHT")
  row.hideBtn.glow:SetBlendMode("ADD")
  row.hideBtn.glow:SetSize(18, 18); row.hideBtn.glow:SetPoint("CENTER")
  row.hideBtn:SetScript("OnClick", function()
    if row.char then ns.SetHidden(row.char, not row.isHidden) end
  end)
  row.hideBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(row.isHidden and "Restore this character" or "Hide this character", 1, 1, 1)
    GameTooltip:AddLine(row.isHidden and "It will signal again if it still has dungeons ticked."
      or "It stops signalling and leaves the list. Bring it back with the Hidden button at the bottom.",
      DIM[1], DIM[2], DIM[3], true)
    GameTooltip:Show()
  end)
  row.hideBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
  -- ease the icon's brightness toward its target (a frame is IsMouseOver even over its children)
  row.hideA = 0.28
  row:SetScript("OnUpdate", function(self, elapsed)
    local target = self.isHidden and 0.9 or (self:IsMouseOver() and 0.8 or 0.28)
    self.hideA = self.hideA + (target - self.hideA) * math.min(1, (elapsed or 0) * 14)
    self.hideBtn:SetAlpha(self.hideA)
  end)

  function row.Skin(self, r, g, b, live, o)
    self.isHidden = o and o.hidden and true or false
    self:SetAlpha(self.isHidden and 0.5 or 1)
    local eye = self.isHidden and EYE_SHOW or EYE_HIDE
    self.hideBtn.icon:SetTexture(eye)
    self.hideBtn.icon:SetVertexColor(0.80, 0.84, 0.92, 1)
    self.hideBtn.glow:SetTexture(eye)
    self.hideBtn.glow:SetVertexColor(1, 1, 1, 0.6)
    -- A character that is signalling ("enlisted") is in full colour. One that isn't goes quiet:
    -- greyscale portrait, grey ring and text, a faint neutral wash instead of its class colour.
    self.live:SetShown(live and true or false)
    S.classIcon(self.icon, o and o.class, r, g, b)
    self.icon:SetDesaturated(not live)
    self.icon:SetAlpha(live and 1 or 0.8)
    if live then
      S.gradient(self.flare, r, g, b, 0.22, 0)
      self.ring:Set(r, g, b, 1)
      self.name:SetTextColor(1, 1, 1)
      self.info:SetTextColor(r * 0.8 + 0.1, g * 0.8 + 0.1, b * 0.8 + 0.1)
      self.lvl:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    else
      S.gradient(self.flare, 0.6, 0.62, 0.68, 0.07, 0)
      self.ring:Set(0.50, 0.52, 0.58, 0.55)
      self.name:SetTextColor(0.70, 0.72, 0.77)
      self.info:SetTextColor(0.48, 0.50, 0.56)
      self.lvl:SetTextColor(0.55, 0.53, 0.47)
    end
    if o then
      self.info:SetText(o.className)
      self.lvl:SetText(o.level and tostring(o.level) or "")
    end
  end
  return row
end

---------------------------------------------------------------- role buttons
-- No box: on = the role's colour, off = dim grey; hovering makes the emblem itself glow.
function T.makeRoleChip(parent, w, h, key)
  local b = S.baseChip(parent, w, h, T.font, 11)
  b.label:Hide()
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetPoint("CENTER"); b.icon:SetSize(32, 32)
  b.icon:SetTexture(GLYPH[key])
  b.glow = b:CreateTexture(nil, "HIGHLIGHT")
  b.glow:SetBlendMode("ADD")
  b.glow:SetPoint("CENTER"); b.glow:SetSize(32, 32)
  b.glow:SetTexture(GLYPH[key])
  b.glow:SetVertexColor(1, 1, 1, 0.45)
  function b.Skin(self, state, r, g, bl)
    if state == "on" then
      self.icon:SetVertexColor(S.lift(r, 0.8), S.lift(g, 0.8), S.lift(bl, 0.8), 1)
    else
      self.icon:SetVertexColor(0.55, 0.58, 0.64, 0.55)
    end
  end
  return b
end
