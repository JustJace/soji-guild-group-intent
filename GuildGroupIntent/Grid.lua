-- The window body: a row per character, a button per dungeon. Each character's in-range dungeons
-- are packed to the left (lowest level first), so different dungeons share a column.
--   build(ctx)    once per window
--   refresh(ctx)  every update; returns (bodyWidth, bodyHeight)
-- ctx is built by UI.lua: frame, saved data, the character list and per-character lists.
local _, ns = ...
local Data = ns.Data
local Grid = {}
ns.Grid = Grid

local function abbrSize(label, hasGlyph)
  local n = #label
  if hasGlyph then -- the pictogram takes the top of the button, so the label is smaller
    if n <= 4 then return 10 elseif n == 5 then return 9 end
    return 8
  end
  if n <= 3 then return 12 elseif n <= 4 then return 11 elseif n == 5 then return 10 end
  return 9
end

local function makeCell(ctx, row)
  local m = ctx.T.m
  local c = ctx.T.makeChip(row, m.cellW - m.cellGap, m.cellH, 11)
  c.border = ns.Skin.outline(c, 2, { 1, 1, 1, 0 }, "OVERLAY") -- shown for chosen dungeons
  c.glyph = c:CreateTexture(nil, "ARTWORK") -- the dungeon's pictogram, tinted by its zone colour
  c.glyph:SetSize(19, 19); c.glyph:SetPoint("TOP", 0, -3)
  c:SetScript("OnClick", function(self) ns.ToggleDungeon(self.char, self.data.key) end)
  c:SetScript("OnEnter", function(self) ctx.tip(self, self.data) end)
  c:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return c
end

local function makeCharRow(ctx)
  local T = ctx.T
  local m = T.m
  local row = T.makeRow(ctx.body)
  row.roles = {}
  for k, role in ipairs(Data.ROLES) do
    local b = T.makeRoleChip(row, m.roleSize, m.roleSize, role.key)
    b:SetPoint("LEFT", row, "LEFT", m.roleX + (k - 1) * m.roleStep, 0)
    b.role = role
    b:SetScript("OnClick", function(self) ns.ToggleRole(self.char, self.role.key) end)
    b:SetScript("OnEnter", function(self) ctx.roleTip(self, self.role, self.can, self.fixed) end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.roles[k] = b
  end
  row.cells = {}
  return row
end

function Grid.build(ctx)
  ctx.state.rows = {}
end

function Grid.refresh(ctx)
  local T = ctx.T
  local m = T.m
  local rows = ctx.state.rows
  local nC = #ctx.chars

  for i = 1, nC do
    local row = rows[i]
    if not row then row = makeCharRow(ctx); rows[i] = row end
    local name = ctx.chars[i]
    local o = ctx.info(name)
    local ch = o.ch
    row.char = name
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", ctx.body, "TOPLEFT", 0, -((i - 1) * m.rowH))
    row:SetPoint("TOPRIGHT", ctx.body, "TOPRIGHT", 0, -((i - 1) * m.rowH))
    row:SetHeight(m.rowH)
    row.hideBtn:SetShown(ctx.eyes and true or false)
    row.name:SetText(o.display)
    row:Skin(o.r, o.g, o.b, o.live, o)

    for _, rb in ipairs(row.roles) do
      rb.char = name
      local rc, on = rb.role.color, ch.roles[rb.role.key]
      local can = Data.CanRole(ch.class, rb.role.key)
      rb.can = can
      rb.fixed = Data.OnlyRole(ch.class) == rb.role.key
      rb:SetAlpha(can and (rb.fixed and 0.8 or 1) or 0.25) -- fixed role reads as "set", not a toggle
      if not can then on = false end
      rb:Skin(on and "on" or "off", rc[1], rc[2], rc[3])
    end

    local list = ctx.lists[name]
    for d = 1, #list do
      local cell = row.cells[d]
      if not cell then cell = makeCell(ctx, row); row.cells[d] = cell end
      local dg = list[d]
      local picked = ch.dungeons[dg.key]
      local abbr = Data.Abbr(dg)
      cell.char, cell.data = name, dg
      cell:ClearAllPoints()
      cell:SetPoint("LEFT", row, "LEFT", m.leftW + (d - 1) * m.cellW + m.cellGap / 2, 0)
      local has, zr, zg, zb = ns.Glyphs.Set(cell.glyph, dg.key)
      ns.Skin.setFont(cell.label, T.font, abbrSize(abbr, has))
      cell.label:SetText(abbr)
      cell.label:ClearAllPoints()
      if has then cell.label:SetPoint("BOTTOM", 0, 5) else cell.label:SetPoint("CENTER") end
      cell:Skin(picked and (o.live and "on" or "partial") or "off", o.r, o.g, o.b)
      cell.glyph:SetShown(has and true or false)
      if has then -- lit in the zone colour when chosen, a muted hint of it otherwise
        local S = ns.Skin
        if picked then
          local k = o.live and 1 or 0.6
          cell.glyph:SetVertexColor(S.lift(zr, 0.75) * k, S.lift(zg, 0.75) * k, S.lift(zb, 0.75) * k, 1)
        else
          cell.glyph:SetVertexColor(zr * 0.55, zg * 0.55, zb * 0.55, 1)
        end
      end
      -- a brighter version of the class colour; dimmer while the character is not live yet
      local S, k = ns.Skin, o.live and 1 or 0.5
      cell.border:Set(S.lift(o.r, 0.55), S.lift(o.g, 0.55), S.lift(o.b, 0.55), picked and k or 0)
      cell.ready:SetShown(ns.ready[dg.key] and true or false) -- a group can form for this dungeon
      cell:Show()
    end
    for d = #list + 1, #row.cells do row.cells[d]:Hide() end
    row:Show()
  end
  for i = nC + 1, #rows do rows[i]:Hide() end

  return m.leftW + ctx.nSlots * m.cellW + (ctx.eyes and m.rightW or 0), nC * m.rowH
end
