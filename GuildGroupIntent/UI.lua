-- The window shell: header, footer, refresh. The BODY is drawn by Grid.lua; all visuals come from
-- Theme.lua. This file is behaviour and plumbing. Errors while drawing are caught, printed once
-- and saved to GGIDB.errors, instead of silently breaking the window.
local _, ns = ...
local Data, S = ns.Data, ns.Skin
local UI = {}
ns.UI = UI

local T = ns.Theme
local frame, ctx
local NOTICE_H = 22
local lastErr
local layoutFooter -- set below refresh; the slide calls it every frame

-- Show / hide mode: everyone is listed, each with an eye. Never saved; closing the window ends it.
-- Entering and leaving it slides the window to its new size over SLIDE seconds, clipping the rows so
-- the eye column comes out from under the edge. SLIDE = 0 turns the slide off.
local managing = false
local SLIDE, slide, goalW, goalH = 0.18, nil, 0, 0
local function endSlide()
  slide = nil
  if frame then frame:SetScript("OnUpdate", nil); frame:SetClipsChildren(false) end
  if ctx then ctx.body:SetClipsChildren(false) end
end

---------------------------------------------------------------- helpers
local function classColor(classFile)
  local c = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
  if c then return c.r, c.g, c.b end
  return 0.92, 0.94, 0.96
end

local function className(classFile)
  local n = classFile and LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[classFile]
  return n or ""
end

---------------------------------------------------------------- tooltips
local function showDungeonTooltip(owner, d)
  if not d then return end
  local c = T.c
  GameTooltip:SetOwner(owner, "ANCHOR_TOP")
  GameTooltip:AddLine(d.name .. (d.min and ("  (" .. d.min .. "-" .. d.max .. ")") or ""), 1, 1, 1)
  local sigs = {}
  for _, s in pairs(ns.signals) do
    if s.dungeons[d.key] then sigs[#sigs + 1] = s end
  end
  table.sort(sigs, function(a, b) return a.char < b.char end)
  for _, s in ipairs(sigs) do
    local roles = {}
    for _, r in ipairs(Data.ROLES) do
      if s.roles[r.key] then roles[#roles + 1] = r.name end
    end
    local r, g, b = classColor(s.class)
    local lvl = (s.level and s.level > 0) and ("  " .. s.level) or ""
    GameTooltip:AddDoubleLine(ns.ShortName(s.char) .. lvl .. (s.mine and " (you)" or ""),
      table.concat(roles, " / "), r, g, b, c.dim[1], c.dim[2], c.dim[3])
  end
  if #sigs == 0 then GameTooltip:AddLine("Nobody yet.", c.dim[1], c.dim[2], c.dim[3]) end
  local res = ns.ready[d.key]
  if res and #res.missing > 0 then
    GameTooltip:AddLine("Still need: " .. table.concat(res.missing, ", "), c.ready[1], c.ready[2], c.ready[3])
  end
  GameTooltip:Show()
end

local function showRoleTooltip(owner, role, can, fixed)
  GameTooltip:SetOwner(owner, "ANCHOR_TOP")
  GameTooltip:AddLine(role.name, role.color[1], role.color[2], role.color[3])
  if can == false then
    GameTooltip:AddLine("This class can't fill that role.", T.c.dim[1], T.c.dim[2], T.c.dim[3], true)
  elseif fixed then
    GameTooltip:AddLine("Fixed: this class only plays this role.", T.c.dim[1], T.c.dim[2], T.c.dim[3], true)
  end
  GameTooltip:Show()
end

local function footerChip(w, onClick, tipTitle, tipBody)
  local b = T.makeChip(frame, w, 22, 11)
  b:SetScript("OnClick", onClick)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(type(tipTitle) == "function" and tipTitle() or tipTitle, 1, 1, 1)
    local body = type(tipBody) == "function" and tipBody() or tipBody
    if body then GameTooltip:AddLine(body, T.c.dim[1], T.c.dim[2], T.c.dim[3], true) end
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return b
end

---------------------------------------------------------------- layout context
local function newCtx()
  local db = ns.db
  db.ui = db.ui or {}
  local x = {
    frame = frame, T = T, db = db, state = {},
    tip = showDungeonTooltip, roleTip = showRoleTooltip,
  }
  x.body = CreateFrame("Frame", nil, frame)
  x.body:SetPoint("TOPLEFT", frame, "TOPLEFT", T.m.pad, -(T.m.titleH + T.m.headH))

  -- Everything the grid needs to know about one character.
  function x.info(name)
    local ch = db.chars[name]
    local r, g, b = classColor(ch.class)
    return {
      ch = ch, live = ns.CharLive(name), r = r, g = g, b = b, name = name, hidden = ch.hidden,
      display = ns.ShortName(name), level = ch.level, class = ch.class,
      className = className(ch.class),
    }
  end

  -- Is `d` a dungeon this character should be offered? (level filter, but ticked ones stay)
  function x.eligible(ch, d)
    return not x.filterOn or Data.InRange(d, ch.level) or ch.dungeons[d.key]
  end
  return x
end

-- Per-refresh data for the grid: character order, each character's own dungeon list (lowest
-- level first) and the length of the longest list.
local function prepare()
  local db = ns.db
  -- Hidden characters only appear in show / hide mode.
  ctx.chars = ns.CharList(managing or slide ~= nil) -- hidden rows stay while they slide away
  ctx.eyes = managing or slide ~= nil -- and so does the eye column
  ctx.filterOn = db.settings.levelFilter
  local all = Data.All()
  local order = {}
  for idx, d in ipairs(all) do order[d] = idx end
  local function byLevel(a, b)
    local ma, mb = a.min or 999, b.min or 999
    if ma ~= mb then return ma < mb end
    return order[a] < order[b]
  end
  ctx.lists, ctx.nSlots = {}, 0
  for _, n in ipairs(ctx.chars) do
    local ch, list = db.chars[n], {}
    for _, d in ipairs(all) do
      if ctx.eligible(ch, d) then list[#list + 1] = d end
    end
    table.sort(list, byLevel)
    ctx.lists[n] = list
    ctx.nSlots = math.max(ctx.nSlots, #list)
  end
end

---------------------------------------------------------------- frame
local function construct()
  local m = T.m
  frame = T.makeFrame()
  frame:SetFrameStrata("HIGH")
  frame:SetMovable(true); frame:EnableMouse(true); frame:SetClampedToScreen(true)
  local p = ns.db.pos
  if p then frame:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else frame:SetPoint("CENTER") end
  frame:Hide()
  tinsert(UISpecialFrames, frame.gname)
  frame.titleFS:SetText(T.title or "Soji's Guild Group Intent")

  local bar = CreateFrame("Frame", nil, frame)
  bar:SetPoint("TOPLEFT"); bar:SetPoint("TOPRIGHT", -(3 * 22 + 20), 0); bar:SetHeight(m.titleH)
  bar:EnableMouse(true); bar:RegisterForDrag("LeftButton")
  bar:SetScript("OnDragStart", function() frame:StartMoving() end)
  bar:SetScript("OnDragStop", function()
    frame:StopMovingOrSizing()
    local a, _, b, x, y = frame:GetPoint()
    ns.db.pos = { a, b, x, y }
  end)

  local cs = math.min(22, m.titleH - 4)
  local close = T.makeChip(frame, cs, cs, 12)
  close:SetPoint("TOPRIGHT", -8, -(m.titleH - cs) / 2)
  close.label:SetText("x")
  close:Skin("off", 1, 1, 1)
  close:SetScript("OnClick", function() frame:Hide() end)
  -- Minimise: collapses the window to the compact bar (Mini.lua). A short line, the universal mark.
  local mini = T.makeChip(frame, cs, cs, 12)
  mini:SetPoint("RIGHT", close, "LEFT", -4, 0)
  -- The title drag strip runs under this spot; keep it from swallowing the click: stop it short
  -- of the button and lift the button above it.
  mini:SetFrameLevel(bar:GetFrameLevel() + 5)
  mini.label:SetText("")
  mini:Skin("off", 1, 1, 1)
  local dash = S.tex(mini, "OVERLAY", { 1, 1, 1, 0.8 })
  dash:SetSize(10, 2); dash:SetPoint("CENTER", 0, -3)
  mini:SetScript("OnClick", function() UI.Minimize() end)
  mini:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Minimise to a bar", 1, 1, 1)
    GameTooltip:Show()
  end)
  mini:HookScript("OnLeave", function() GameTooltip:Hide() end)
  frame.miniBtn = mini

  -- Show / hide mode (as in Soji's Alt Solution): lists every character with an eye to show or hide it.
  local eye = T.makeChip(frame, cs, cs, 12)
  eye:SetPoint("RIGHT", mini, "LEFT", -4, 0)
  eye:SetFrameLevel(bar:GetFrameLevel() + 5)
  eye.label:SetText("")
  eye.icon = eye:CreateTexture(nil, "OVERLAY")
  eye.icon:SetTexture(T.eye); eye.icon:SetSize(15, 15); eye.icon:SetPoint("CENTER")
  eye:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(managing and "Done" or "Show / hide characters", 1, 1, 1)
    GameTooltip:Show()
  end)
  eye:HookScript("OnLeave", function() GameTooltip:Hide() end)
  eye:SetScript("OnClick", function()
    GameTooltip:Hide()
    local w0, h0 = frame:GetWidth(), frame:GetHeight()
    managing = not managing
    if SLIDE > 0 then
      -- hold the top-left corner, so the window opens out to the right and downward
      local left, top = frame:GetLeft(), frame:GetTop()
      if left and top then
        frame:ClearAllPoints(); frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
        ns.db.pos = { "TOPLEFT", "BOTTOMLEFT", left, top }
      end
      -- Measure where it is going first (the new list, no slide), then slide there from where it was.
      slide = nil
      UI.Refresh()
      frame:SetSize(w0, h0)
      slide = { w = w0, h = h0, t = 0 }
      frame:SetClipsChildren(true)
      ctx.body:SetClipsChildren(true)
      frame:SetScript("OnUpdate", function(_, elapsed)
        slide.t = slide.t + elapsed
        local p = math.min(1, slide.t / SLIDE)
        local e = 1 - (1 - p) ^ 3 -- quick off the mark, soft landing
        frame:SetSize(slide.w + (goalW - slide.w) * e, slide.h + (goalH - slide.h) * e)
        -- the rows are cut off just above the footer, which rides the window's bottom edge
        local lift = ns.NewVersion() and NOTICE_H or 0
        ctx.body:SetHeight(math.max(1, frame:GetHeight() - T.m.titleH - T.m.headH - ns.Hours.HEIGHT - lift))
        layoutFooter(frame:GetWidth())
        if p >= 1 then endSlide(); UI.Refresh() end
      end)
    end
    UI.Refresh()
  end)
  frame.eyeBtn = eye

  frame.live = S.text(frame, T.font, 11, T.c.dim, "RIGHT")
  frame.live:SetPoint("RIGHT", frame, "TOPRIGHT", -(44 + 2 * cs + 12), -m.titleH / 2)
  frame.dot = S.tex(frame, "OVERLAY", T.c.dim)
  frame.dot:SetSize(8, 8); frame.dot:SetPoint("RIGHT", frame.live, "LEFT", -6, 0)

  -- The footer sits on `foot`, which rides up above the notice strip when there is one.
  local foot = CreateFrame("Frame", nil, frame)
  foot:SetHeight(ns.Hours.HEIGHT)
  foot:SetPoint("BOTTOMLEFT"); foot:SetPoint("BOTTOMRIGHT")
  frame.foot = foot

  local notice = CreateFrame("Frame", nil, frame)
  notice:SetHeight(NOTICE_H)
  notice:SetPoint("BOTTOMLEFT"); notice:SetPoint("BOTTOMRIGHT")
  local gold = T.c.gold
  S.tex(notice, "BACKGROUND", { gold[1], gold[2], gold[3], 0.14 }):SetAllPoints()
  local nline = S.tex(notice, "BORDER", { gold[1], gold[2], gold[3], 0.5 })
  nline:SetPoint("TOPLEFT"); nline:SetPoint("TOPRIGHT"); S.strip(nline, 1, true)
  notice.text = S.text(notice, T.font, 11, gold, "CENTER")
  notice.text:SetPoint("CENTER")
  notice:Hide()
  frame.notice = notice

  frame.status = S.text(frame, T.font, 11, T.c.dim, "RIGHT")
  frame.status:SetWordWrap(false)
  frame.status:SetPoint("RIGHT", foot, "BOTTOMRIGHT", -m.pad, ns.Hours.TEXT_Y)

  frame.auto = footerChip(130, function()
    ns.SetAlerts(not ns.db.settings.announce)
  end, "Group alerts", "When on, a ready check appears when you're part of a group that can form. Turn it off and you won't be put in groups.")
  frame.filter = footerChip(104, function()
    ns.db.settings.levelFilter = not ns.db.settings.levelFilter
    ns.Refresh()
  end, "Level filter", "When on, each character only shows dungeons inside its level range. "
    .. "Ranges are approximate and generous; anything already chosen stays visible.")
  frame.auto:SetPoint("BOTTOMRIGHT", foot, "BOTTOMRIGHT", -m.pad, 14)
  frame.filter:SetPoint("RIGHT", frame.auto, "LEFT", -m.gap, 0)

  frame.hours = ns.Hours.Build(frame, function() return ns.db.settings.hours end, ns.SetHours)
  frame.hours:SetPoint("BOTTOMLEFT", foot, "BOTTOMLEFT", m.pad, 0)
  frame.hours:SetPoint("BOTTOMRIGHT", foot, "BOTTOMRIGHT", -m.pad, 0)

  -- the status text and buttons sit over the slider strip, so keep them above it
  local above = frame.hours:GetFrameLevel() + 5
  for _, b in ipairs({ frame.auto, frame.filter }) do b:SetFrameLevel(above) end

  ctx = newCtx()
  ns.Grid.build(ctx)
  frame:SetScript("OnShow", UI.Refresh)
  frame:SetScript("OnHide", function() managing = false; endSlide() end) -- close, minimise and Esc all end the mode
end

---------------------------------------------------------------- refresh
-- The hours slider and status line take whatever width the buttons leave.
function layoutFooter(width)
  local m = T.m
  local buttons = 130 + m.gap + 104
  frame.status:SetWidth(width - m.pad * 2 - 360) -- the rest of the line belongs to the hours readout
  frame.hours:Update(width - m.pad * 2 - buttons - m.gap)
end

local function refresh()
  local db, m, c = ns.db, T.m, T.c
  prepare()

  local bw, bh = ns.Grid.refresh(ctx)
  local width = math.max(m.minW, bw + m.pad * 2)
  ctx.body:SetSize(width - m.pad * 2, bh)
  local newer = ns.NewVersion()
  local lift = newer and NOTICE_H or 0
  frame.notice:SetShown(newer ~= nil)
  if newer then frame.notice.text:SetText("New Version Available - " .. newer) end
  frame.foot:ClearAllPoints()
  frame.foot:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, lift)
  frame.foot:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, lift)
  if not slide then -- while sliding, the goal was measured when it began
    goalW, goalH = width, m.titleH + m.headH + bh + ns.Hours.HEIGHT + lift
    frame:SetSize(goalW, goalH)
  end
  -- Keep the whole pane on screen on narrow displays.
  local fit = (UIParent:GetWidth() - 40) / width
  frame:SetScale(math.min(1, math.max(0.5, fit)))
  S.Resnap()

  -- header + footer
  local liveN = ns.LiveCount()
  local needRole
  for _, n in ipairs(ctx.chars) do
    local ch = db.chars[n]
    if next(ch.dungeons) ~= nil and not (ch.roles.T or ch.roles.H or ch.roles.D) then needRole = needRole or n end
  end
  if liveN > 0 then
    frame.dot:SetVertexColor(c.ready[1], c.ready[2], c.ready[3], 1)
    frame.live:SetTextColor(c.ready[1], c.ready[2], c.ready[3])
    frame.live:SetText(liveN == 1 and "1 character live" or (liveN .. " characters live"))
    frame.status:SetText("")
  else
    frame.dot:SetVertexColor(c.dim[1], c.dim[2], c.dim[3], 1)
    frame.live:SetTextColor(c.dim[1], c.dim[2], c.dim[3])
    frame.live:SetText(ns.Paused() and "paused" or "not signalling")
    local why = ns.PauseReason()
    if why == "hours" then
      frame.status:SetText("Paused until your looking hours. Your choices are kept.")
    elseif why then
      frame.status:SetText("Paused while you're in a group or dungeon. Your choices are kept.")
    elseif needRole then
      frame.status:SetText(ns.ShortName(needRole) .. " needs a role (T / H / D) to go live.")
    else
      frame.status:SetText("Click a dungeon to go live.")
    end
  end
  frame.eyeBtn:Skin(managing and "on" or "off", c.ready[1], c.ready[2], c.ready[3])
  frame.eyeBtn.icon:SetVertexColor(managing and c.ready[1] or 0.92, managing and c.ready[2] or 0.94, managing and c.ready[3] or 0.96, 1)
  layoutFooter(width)
  local filterOn = db.settings.levelFilter
  frame.filter.label:SetText("Level filter: " .. (filterOn and "ON" or "OFF"))
  frame.filter:Skin(filterOn and "on" or "off", c.ready[1], c.ready[2], c.ready[3])
  local ann = db.settings.announce
  frame.auto.label:SetText("Group alerts: " .. (ann and "ON" or "OFF"))
  frame.auto:Skin(ann and "on" or "off", c.ready[1], c.ready[2], c.ready[3])
end

-- Caught errors never reach the game's own error log, so keep them in saved data (last 10) with
-- the phase and a stack. They are written to disk on /reload or logout.
local function trace(e)
  local stack = debugstack and debugstack(2, 10, 0) or ""
  return tostring(e) .. "\n" .. stack
end

local function recordError(phase, err)
  local db = ns.db
  db.errors = db.errors or {}
  table.insert(db.errors, {
    when = date and date("%Y-%m-%d %H:%M:%S") or "?", phase = phase, err = tostring(err),
  })
  while #db.errors > 10 do table.remove(db.errors, 1) end
end

function UI.Refresh()
  if not frame or not frame:IsShown() then return end
  local ok, err = xpcall(refresh, trace)
  if not ok then
    recordError("refresh", err)
    if tostring(err) ~= lastErr then -- say it once, not on every update
      lastErr = tostring(err)
      ns.Print("UI error: " .. lastErr)
    end
  end
end

function UI.Build()
  if frame then return end
  local ok, err = xpcall(construct, trace)
  if not ok then
    recordError("build", err)
    if frame then frame:Hide() end
    frame, ctx = nil, nil
    ns.Print("The window failed to build: " .. tostring(err))
  end
end

-- Fold the window into the compact bar / bring the window back. The bar remembers it was
-- minimised across sessions; closing the window any other way (Esc, the x) does not.
function UI.Minimize()
  UI.Build()
  if not frame then return end
  ns.Mini.ShowBar(frame:IsShown() and frame or nil)
  ns.db.ui.minimized = true
  frame:Hide()
end

function UI.Restore()
  ns.Mini.HideBar()
  UI.Build()
  if frame then frame:Show() end
end

function UI.Toggle()
  UI.Build()
  if not frame then return end
  if ns.Mini.BarShown() then UI.Restore(); return end
  if frame:IsShown() then frame:Hide() else frame:Show() end
end
