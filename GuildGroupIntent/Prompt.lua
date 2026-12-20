-- The ready check. When a group can form, everyone in it sees who has readied up; the last one to
-- click Ready posts the group to guild chat (WoW only lets an addon post straight from a click).
-- Core.lua decides WHAT to show (ns.NextOffer) and holds the state; this file only draws it.
local _, ns = ...
local Data, S, T = ns.Data, ns.Skin, ns.Theme
local Prompt = {}
ns.Prompt = Prompt

local WIDTH, PAD, LINE = 340, 14, 22
local BAR_H = 4
local FALLBACK_AFTER = 4 -- seconds: if everyone is ready and nothing was posted, offer a manual post
local frame, shown -- shown = dungeon key on screen
local allSince = {} -- "<dungeon>|<group key>" -> when we first saw everyone ready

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
  row.status = S.text(row, T.font, 11, T.c.dim, "RIGHT")
  row.status:SetPoint("RIGHT")
  row.lvl = S.text(row, T.font, 11, T.c.dim, "RIGHT")
  row.lvl:SetPoint("RIGHT", row.status, "LEFT", -14, 0)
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
  frame.head:SetText("READY CHECK")
  frame.title = S.text(frame, T.font, 16)
  frame.title:SetPoint("TOPLEFT", PAD + 40, -28)

  frame.rows = {}
  frame.missing = S.text(frame, T.font, 11, c.ready)
  frame.message = S.text(frame, T.font, 11, c.dim)
  frame.message:SetWidth(WIDTH - PAD * 2)
  frame.message:SetWordWrap(true)

  -- Time left to ready up: a thin bar under the buttons that drains from right to left.
  frame.track = S.tex(frame, "ARTWORK", { 1, 1, 1, 0.08 })
  frame.track:SetPoint("BOTTOMLEFT", PAD, 10); frame.track:SetPoint("BOTTOMRIGHT", -PAD, 10)
  frame.track:SetHeight(BAR_H)
  frame.fill = S.tex(frame, "OVERLAY", c.ready)
  frame.fill:SetPoint("BOTTOMLEFT", frame.track, "BOTTOMLEFT")
  frame.fill:SetHeight(BAR_H)

  -- The two buttons share the full width: Back out takes a fixed share, Ready the rest.
  frame.skip = button(frame, 90, "Back out", function()
    if shown then ns.BackOut(shown) end
  end)
  frame.skip:SetPoint("BOTTOMLEFT", PAD, 10 + BAR_H + T.m.gap)
  frame.skip:Skin("off", 1, 1, 1)
  frame.post = button(frame, 100, "Ready", function()
    if shown then ns.ReadyUp(shown) end
  end)
  frame.post:SetPoint("BOTTOMLEFT", frame.skip, "BOTTOMRIGHT", T.m.gap, 0)
  frame.post:SetPoint("BOTTOMRIGHT", -PAD, 10 + BAR_H + T.m.gap)
  frame.post:RegisterForClicks("LeftButtonUp")
  frame:SetScript("OnUpdate", function()
    if not shown then return end
    local left, window = ns.CheckLeft(shown)
    local res = ns.ready[shown]
    if left and res and not ns.AllReady(shown, res) then
      frame.fill:SetWidth(math.max(0.01, (WIDTH - PAD * 2) * left / window))
      frame.fill:Show()
    else
      frame.fill:Hide()
    end
  end)
  frame:Hide()
end

-- The main button: Ready, then waiting, then (only if the last click somehow didn't post) Post.
local function mainButton(dkey, res)
  local g = T.c.ready
  local b = frame.post
  local key = dkey .. "|" .. res.key
  local all = ns.AllReady(dkey, res)
  if not all then allSince[key] = nil end
  if all then
    allSince[key] = allSince[key] or GetTime()
    local left = FALLBACK_AFTER - (GetTime() - allSince[key])
    if left > 0 then
      b.label:SetText("Posting...")
      b:SetEnabled(false); b:Skin("off", 1, 1, 1)
      C_Timer.After(left + 0.1, Prompt.Refresh)
    else
      b.label:SetText("Post to guild")
      b:SetEnabled(true); b:Skin("on", g[1], g[2], g[3])
    end
  elseif ns.IsReady(dkey, res, ns.db.pid) then
    b.label:SetText("Waiting for others")
    b:SetEnabled(false); b:Skin("off", 1, 1, 1)
  else
    b.label:SetText("Ready")
    b:SetEnabled(true); b:Skin("on", g[1], g[2], g[3])
  end
end

local function draw(dkey, res, text)
  local c = T.c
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
    if ns.IsReady(dkey, res, m.cand.owner) then
      row.status:SetText("Ready")
      row.status:SetTextColor(c.ready[1], c.ready[2], c.ready[3])
    else
      row.status:SetText("Waiting")
      row.status:SetTextColor(c.dim[1], c.dim[2], c.dim[3])
    end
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
  frame:SetHeight(-y + 4 + frame.message:GetStringHeight() + 10 + BAR_H + T.m.gap + 26 + 12)
  mainButton(dkey, res)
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
