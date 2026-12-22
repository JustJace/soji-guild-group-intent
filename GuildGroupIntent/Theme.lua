-- The look of the window: flat dark panel, ringed class crest with a level tag on every
-- character row, soft colour washes for selected buttons, our own sharp role emblems.
-- This file only BUILDS widgets; behaviour lives in UI.lua and Grid.lua.
--
--   m          metrics (pad, titleH, headH, rowH, cellW, cellH, cellGap, leftW, rightW,
--              nameX, nameW, roleX, roleStep, roleSize, minW)
--   c          colours (dim, ready, accent) used for status text and tooltips
--   makeFrame()                -> window frame with .titleFS
--   makeChip(parent, w, h, sz) -> Button with .label, .ready and :Skin(state, r, g, b)
--                                 state is "off", "on" (live) or "partial" (ticked, not live)
--   makeRow(parent)            -> character row with .name, .info and :Skin(r, g, b, live, o)
--   makeRoleChip(parent, w, h) -> role emblem button, :Skin(state, r, g, b)
local _, ns = ...
local S = ns.Skin

local C = S.c
local TEXT, DIM, READY, ACCENT, GOLD, OFF = C.text, C.dim, C.ready, C.accent, C.gold, C.off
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
  title = "Soji's Guild Group Intent",
  font = S.FRIZ,
  m = {
    pad = 14, titleH = 34, headH = 8, minW = 820, gap = 8,
    cellW = 46, cellGap = 3, cellH = 38, rowH = 54,
    -- left block: portrait 12-54 (level tag on its corner) | name 66-216 | roles 224-338
    -- (40 apart) | dungeon buttons start 352 | eye in the last rightW px of the row.
    -- nameX is fixed, so names always line up.
    leftW = 352, rightW = 40, nameX = 66, nameW = 150, roleX = 224, roleStep = 40, roleSize = 34,
  },
  c = { dim = DIM, ready = READY, accent = ACCENT, gold = GOLD },
}
ns.Theme = T
T.glyph = GLYPH
T.eye = EYE_SHOW -- the open eye, for the title bar's show / hide button

---------------------------------------------------------------- window + chips
function T.makeFrame()
  local f = S.newFrame()
  S.tex(f, "BACKGROUND", { 0.07, 0.08, 0.10, 0.97 }):SetAllPoints()
  S.outline(f, 1, { 1, 1, 1, 0.12 })
  local line = S.tex(f, "ARTWORK", ACCENT)
  line:SetPoint("TOPLEFT", 0, -T.m.titleH); line:SetPoint("TOPRIGHT", 0, -T.m.titleH); S.strip(line, 1, true)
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
  sep:SetPoint("BOTTOMLEFT"); sep:SetPoint("BOTTOMRIGHT"); S.strip(sep, 1, true)
  row.flare = row:CreateTexture(nil, "ARTWORK")
  row.flare:SetPoint("TOPLEFT"); row.flare:SetPoint("BOTTOMLEFT"); row.flare:SetWidth(210)

  row.ringF = CreateFrame("Frame", nil, row)
  row.ringF:SetSize(42, 42); row.ringF:SetPoint("LEFT", 12, 0)
  row.icon = row.ringF:CreateTexture(nil, "ARTWORK")
  row.icon:SetPoint("TOPLEFT", 3, -3); row.icon:SetPoint("BOTTOMRIGHT", -3, 3)
  row.ring = S.outline(row.ringF, 2, { 1, 1, 1, 0.3 }, "OVERLAY")

  -- The level rides on a small dark tag over the crest's lower-left corner (as in Soji's Alt
  -- Solution); the name carries the class colour, so there is no separate class line.
  local tag = CreateFrame("Frame", nil, row.ringF)
  tag:SetSize(22, 16); tag:SetPoint("BOTTOMLEFT", -7, -5)
  tag:SetFrameLevel(row.ringF:GetFrameLevel() + 2)
  S.tex(tag, "BACKGROUND", { 0.04, 0.05, 0.07, 0.95 }):SetAllPoints()
  S.outline(tag, 1, { 1, 1, 1, 0.25 })
  row.lvl = S.text(tag, T.font, 12, { 1, 1, 1 }, "CENTER")
  row.lvl:SetPoint("CENTER", 0, 0)

  row.name = S.text(row, T.font, 14, TEXT)
  row.name:SetPoint("LEFT", row, "LEFT", m.nameX, 0); row.name:SetWidth(m.nameW); row.name:SetWordWrap(false)

  -- Show / hide mode only (the title bar's eye): an open green eye = on the list, a struck grey one =
  -- left off it. Centred vertically so it lines up down every row.
  row.hideBtn = CreateFrame("Button", nil, row)
  row.hideBtn:SetSize(24, 24)
  row.hideBtn:SetPoint("RIGHT", row, "RIGHT", -10, 0) -- m.rightW reserves the room
  row.hideBtn.icon = row.hideBtn:CreateTexture(nil, "ARTWORK")
  row.hideBtn.icon:SetSize(18, 18); row.hideBtn.icon:SetPoint("CENTER")
  row.hideBtn.glow = row.hideBtn:CreateTexture(nil, "HIGHLIGHT")
  row.hideBtn.glow:SetBlendMode("ADD")
  row.hideBtn.glow:SetSize(18, 18); row.hideBtn.glow:SetPoint("CENTER")
  row.hideBtn:SetScript("OnClick", function()
    GameTooltip:Hide()
    if row.char then ns.SetHidden(row.char, not row.isHidden) end
  end)
  row.hideBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(row.isHidden and "Show this character" or "Hide this character", 1, 1, 1)
    GameTooltip:Show()
  end)
  row.hideBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

  function row.Skin(self, r, g, b, live, o)
    self.isHidden = o and o.hidden and true or false
    self:SetAlpha(self.isHidden and 0.5 or 1)
    local eye = self.isHidden and EYE_HIDE or EYE_SHOW
    local ec = self.isHidden and DIM or READY
    self.hideBtn.icon:SetTexture(eye)
    self.hideBtn.icon:SetVertexColor(ec[1], ec[2], ec[3], 1)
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
      self.name:SetTextColor(r, g, b)
      self.lvl:SetTextColor(1, 1, 1)
    else
      S.gradient(self.flare, 0.6, 0.62, 0.68, 0.07, 0)
      self.ring:Set(0.50, 0.52, 0.58, 0.55)
      self.name:SetTextColor(0.62, 0.64, 0.70)
      self.lvl:SetTextColor(0.70, 0.72, 0.77)
    end
    if o then self.lvl:SetText(o.level and tostring(o.level) or "?") end
  end
  return row
end

---------------------------------------------------------------- role buttons
-- No box: on = the role's colour, off = dim grey; hovering makes the emblem itself glow.
function T.makeRoleChip(parent, w, h, key)
  local b = S.baseChip(parent, w, h, T.font, 11)
  b.label:Hide()
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetPoint("CENTER"); b.icon:SetSize(34, 34)
  b.icon:SetTexture(GLYPH[key])
  b.glow = b:CreateTexture(nil, "HIGHLIGHT")
  b.glow:SetBlendMode("ADD")
  b.glow:SetPoint("CENTER"); b.glow:SetSize(34, 34)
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
