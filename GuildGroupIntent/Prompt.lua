-- The "group ready" dialog. WoW only lets an addon post to guild chat straight from a click or key
-- press, so when a group can form, everyone in it is offered the post and one click sends it.
-- Core.lua decides WHAT to offer (ns.NextOffer); this file only draws it.
local _, ns = ...
local Data, S, T = ns.Data, ns.Skin, ns.Theme
local Prompt = {}
ns.Prompt = Prompt

local WIDTH, PAD, LINE = 340, 14, 22
local frame, shown -- shown = dungeon key on screen

local function classColor(classFile)
  local c = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
  if c then return c.r, c.g, c.b end
  return 0.92, 0.94, 0.96
end

local function button(parent, w, label, onClick)
  local b = T.makeChip(parent, w, 26, 12)
  b.label:SetText(label)
  b:SetScript("OnClick", onClick)
  return b
end

local function memberRow(i)
  local row = frame.rows[i]
  if row then return row end
  row = CreateFrame("Frame", nil, frame)
  row:SetSize(WIDTH - PAD * 2, LINE)
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(18, 18); row.icon:SetPoint("LEFT")
  row.name = S.text(row, T.font, 12)
  row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
  row.lvl = S.text(row, T.font, 11, T.c.dim, "RIGHT")
  row.lvl:SetPoint("RIGHT")
  frame.rows[i] = row
  return row
end

local function build()
  local c = T.c
  frame = CreateFrame("Frame", nil, UIParent)
  frame:SetFrameStrata("DIALOG")
  frame:SetWidth(WIDTH)
  frame:SetClampedToScreen(true); frame:SetMovable(true); frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  local p = ns.db.ui.promptPos
  if p then frame:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else frame:SetPoint("TOP", 0, -180) end
  frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
  frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local a, _, b, x, y = self:GetPoint()
    ns.db.ui.promptPos = { a, b, x, y }
  end)

  S.tex(frame, "BACKGROUND", { 0.07, 0.08, 0.10, 0.97 }):SetAllPoints()
  S.outline(frame, 1, { c.ready[1], c.ready[2], c.ready[3], 0.7 })

  S.logo(frame, 30, c.ready):SetPoint("TOPLEFT", PAD, -13)

  frame.head = S.text(frame, T.font, 11, c.ready)
  frame.head:SetPoint("TOPLEFT", PAD + 40, -12)
  frame.head:SetText("GROUP READY")
  frame.title = S.text(frame, T.font, 16)
  frame.title:SetPoint("TOPLEFT", PAD + 40, -28)

  frame.rows = {}
  frame.missing = S.text(frame, T.font, 11, c.ready)
  frame.message = S.text(frame, T.font, 11, c.dim)
  frame.message:SetWidth(WIDTH - PAD * 2)
  frame.message:SetWordWrap(true)

  frame.post = button(frame, 150, "Post to guild", function()
    if shown then ns.PostGroup(shown) end
  end)
  frame.post:SetPoint("BOTTOMRIGHT", -PAD, 12)
  frame.post:RegisterForClicks("LeftButtonUp")
  frame.post:Skin("on", c.ready[1], c.ready[2], c.ready[3])
  frame.skip = button(frame, 90, "Not now", function()
    if shown then ns.SkipGroup(shown) end
  end)
  frame.skip:SetPoint("RIGHT", frame.post, "LEFT", -8, 0)
  frame.skip:Skin("off", 1, 1, 1)
  frame:Hide()
end

local function draw(dkey, res, text)
  local d
  for _, x in ipairs(Data.All()) do
    if x.key == dkey then d = x end
  end
  frame.title:SetText(Data.NameOf(dkey) .. (d and d.min and ("  (" .. d.min .. "-" .. d.max .. ")") or ""))

  local y = -54
  for i, m in ipairs(res.members) do
    local row = memberRow(i)
    row:ClearAllPoints(); row:SetPoint("TOPLEFT", PAD, y)
    for _, role in ipairs(Data.ROLES) do
      if role.key == m.role then
        row.icon:SetTexture(T.glyph[role.key])
        row.icon:SetVertexColor(role.color[1], role.color[2], role.color[3], 1)
      end
    end
    row.name:SetText(ns.ShortName(m.cand.char) .. (m.cand.mine and " (you)" or ""))
    row.name:SetTextColor(classColor(m.cand.class))
    local level = m.cand.level
    row.lvl:SetText((level and level > 0) and ("level " .. level) or "")
    row:Show()
    y = y - LINE
  end
  for i = #res.members + 1, #frame.rows do frame.rows[i]:Hide() end

  y = y - 4
  frame.missing:ClearAllPoints(); frame.missing:SetPoint("TOPLEFT", PAD, y)
  frame.missing:SetText(#res.missing > 0 and ("Still need: " .. table.concat(res.missing, ", ")) or "")
  if #res.missing > 0 then y = y - 20 end

  frame.message:ClearAllPoints(); frame.message:SetPoint("TOPLEFT", PAD, y - 4)
  frame.message:SetText(text)
  frame:SetHeight(-y + 4 + frame.message:GetStringHeight() + 52)
end

function Prompt.Refresh()
  if not ns.db then return end
  local dkey, res, text
  if not InCombatLockdown() then dkey, res, text = ns.NextOffer() end
  if not dkey then
    shown = nil
    if frame then frame:Hide() end
    return
  end
  if not frame then build() end
  draw(dkey, res, text)
  if shown ~= dkey and SOUNDKIT and SOUNDKIT.TELL_MESSAGE then PlaySound(SOUNDKIT.TELL_MESSAGE) end
  shown = dkey
  frame:Show()
end
