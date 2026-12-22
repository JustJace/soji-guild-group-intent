-- Small drawing helpers shared by Theme.lua, UI.lua and Mini.lua.
local _, ns = ...
local S = {}
ns.Skin = S

local WHITE = "Interface\\Buttons\\WHITE8X8"
S.FRIZ = STANDARD_TEXT_FONT

-- The family palette (see the soji-addon-style skill). Green means on / live / ready.
S.c = {
  text = { 0.92, 0.94, 0.96 }, dim = { 0.50, 0.55, 0.62 }, off = { 0.10, 0.11, 0.14, 1 },
  ready = { 0.30, 0.85, 0.50 }, accent = { 0.20, 0.75, 0.85 }, gold = { 0.92, 0.80, 0.48 },
  idle = { 0.62, 0.66, 0.72 }, soon = { 1.00, 0.82, 0.35 },
}

function S.tex(parent, layer, c, blend)
  local t = parent:CreateTexture(nil, layer or "BACKGROUND")
  t:SetTexture(WHITE)
  if c then t:SetVertexColor(c[1], c[2], c[3], c[4] or 1) end
  if blend then t:SetBlendMode(blend) end
  return t
end

-- Set a font, falling back to the standard one if the file is missing (a fontstring with no
-- font raises an error as soon as text is set).
function S.setFont(fs, font, size, flags)
  if not fs:SetFont(font or S.FRIZ, size or 12, flags or "") then
    fs:SetFont(S.FRIZ, size or 12, flags or "")
  end
end

function S.text(parent, font, size, c, justify, flags)
  local fs = parent:CreateFontString(nil, "OVERLAY")
  S.setFont(fs, font, size, flags)
  c = c or { 1, 1, 1 }
  fs:SetTextColor(c[1], c[2], c[3], c[4] or 1)
  fs:SetJustifyH(justify or "LEFT")
  return fs
end

-- Thin parts are measured in SCREEN pixels, so a hairline is always one pixel wide whatever the UI
-- scale (at 1.8 pixels per unit a 1-unit line is uneven). S.Resnap() lays them out again when the
-- scale changes.
local snapped = {}

-- How many UI units one screen pixel is, at this frame's scale.
function S.pixel(f)
  local _, height = GetPhysicalScreenSize and GetPhysicalScreenSize()
  return 768 / (height or 768) / f:GetEffectiveScale()
end

function S.Resnap()
  for o in pairs(snapped) do o:Lay() end
end

-- Keep `tex` (a strip) `n` screen pixels thick: along its height if `horizontal`, else its width.
function S.strip(tex, n, horizontal)
  local o = {}
  function o.Lay()
    local px = n * S.pixel(tex:GetParent())
    if horizontal then tex:SetHeight(px) else tex:SetWidth(px) end
  end
  snapped[o] = true
  o.Lay()
  return tex
end

-- Four-sided outline, `th` screen pixels thick, along the edges of `f`. o:Set(r, g, b, a) recolours it.
function S.outline(f, th, c, layer)
  th = th or 1
  local o = { t = {}, edge = {} }
  -- The top and bottom strips run the full width; the side strips stop short of them, so the
  -- corners are covered once (overlap shows as bright knobs on a see-through outline).
  local function mk(p1, p2, horizontal, inset)
    local x = S.tex(f, layer or "BORDER", c)
    o.t[#o.t + 1] = x
    o.edge[#o.edge + 1] = { x = x, p1 = p1, p2 = p2, horizontal = horizontal, inset = inset }
  end
  mk("TOPLEFT", "TOPRIGHT", true)
  mk("BOTTOMLEFT", "BOTTOMRIGHT", true)
  mk("TOPLEFT", "BOTTOMLEFT", false, true)
  mk("TOPRIGHT", "BOTTOMRIGHT", false, true)
  function o.Lay()
    local px = th * S.pixel(f)
    for _, e in ipairs(o.edge) do
      local dy = e.inset and -px or 0
      e.x:ClearAllPoints()
      e.x:SetPoint(e.p1, f, e.p1, 0, dy); e.x:SetPoint(e.p2, f, e.p2, 0, -dy)
      if e.horizontal then e.x:SetHeight(px) else e.x:SetWidth(px) end
    end
  end
  function o.Set(self, r, g, b, a)
    for _, x in ipairs(self.t) do x:SetVertexColor(r, g, b, a or 1) end
  end
  snapped[o] = true
  o.Lay()
  return o
end

-- Horizontal fade of one colour from alpha a1 (left) to a2 (right). Falls back to a faint flat
-- tint on clients without the colour-object SetGradient.
function S.gradient(t, r, g, b, a1, a2)
  t:SetTexture(WHITE)
  t:SetVertexColor(1, 1, 1, 1)
  local ok = CreateColor and pcall(t.SetGradient, t, "HORIZONTAL",
    CreateColor(r, g, b, a1), CreateColor(r, g, b, a2))
  if not ok then t:SetVertexColor(r, g, b, math.max(a1, a2) * 0.5) end
end

-- Lift a channel toward white: lift(0.2, 0.7) -> 0.44
function S.lift(x, keep) return x * keep + (1 - keep) end

-- A Button with a centred label and a hidden bottom "READY" bar; Theme.lua adds the art.
local snapEvents = CreateFrame("Frame")
snapEvents:RegisterEvent("UI_SCALE_CHANGED"); snapEvents:RegisterEvent("DISPLAY_SIZE_CHANGED")
snapEvents:SetScript("OnEvent", function() S.Resnap() end)

function S.baseChip(parent, w, h, font, size)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(w, h)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b.label = S.text(b, font, size or 11, { 1, 1, 1 }, "CENTER")
  b.label:SetPoint("CENTER")
  b.ready = S.tex(b, "OVERLAY", { 0.30, 0.85, 0.50, 1 })
  b.ready:SetPoint("BOTTOMLEFT"); b.ready:SetPoint("BOTTOMRIGHT"); S.strip(b.ready, 4, true)
  b.ready:Hide()
  return b
end

-- The party-of-three mark (white artwork, tinted at draw time).
S.GLYPH = "Interface/AddOns/GuildGroupIntent/media/minimap_party.tga" -- forward slashes on purpose
function S.logo(parent, size, c)
  local t = parent:CreateTexture(nil, "OVERLAY")
  t:SetTexture(S.GLYPH)
  t:SetSize(size, size)
  t:SetVertexColor(c[1], c[2], c[3], 1)
  return t
end

-- The window frame. It gets a global name so Esc can close it (UISpecialFrames).
function S.newFrame()
  local f = CreateFrame("Frame", "GGIFrame", UIParent)
  f.gname = "GGIFrame"
  return f
end

local CLASS_CIRCLES = "Interface\\TargetingFrame\\UI-Classes-Circles"
-- Put a class crest on a texture; returns false (and draws a flat swatch) if the client has no
-- class icon atlas.
function S.classIcon(t, classFile, r, g, b)
  if classFile then
    -- 1) the modern class-icon atlas, if this client has it (round crests)
    local atlas = "classicon-" .. classFile:lower()
    if t.SetAtlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) then
      t:SetTexCoord(0, 1, 0, 1)
      t:SetAtlas(atlas)
      t:SetVertexColor(1, 1, 1, 1)
      return true
    end
    -- 2) the classic class sheets, cropped with the standard coordinates
    local c = CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[classFile]
    if c then
      t:SetTexture(CLASS_CIRCLES)
      t:SetTexCoord(c[1], c[2], c[3], c[4])
      t:SetVertexColor(1, 1, 1, 1)
      return true
    end
  end
  t:SetTexture(WHITE)
  t:SetTexCoord(0, 1, 0, 1)
  t:SetVertexColor(r or 1, g or 1, b or 1, 1)
  return false
end
