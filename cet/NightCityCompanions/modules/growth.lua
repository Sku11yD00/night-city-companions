-- Night City Companions -- size: a follower grows (or shrinks) smoothly toward the size asked for, and can keep growing slowly.
--
-- The body is drawn at that size by the CompanionScale RED4ext plugin (red4ext/CompanionScale), which writes the
-- scale into the person's animation pose every frame. It has to be told again at least every 2.5 s or it lets go, so
-- this asks twice a second when nothing changes and every frame while the size is moving. Without the plugin nothing
-- is scaled and the window says so.
local U = require('modules/util')
local C = require('modules/config')
local R = require('modules/roster')
local E = require('modules/events')

local G = {}
-- Looked up on first use, not while the mod's files load: the game is not there yet at that point.
-- Not found yet is asked again every few seconds (in the main menu the game's functions may not all be there).
local scaleNative
local nextLook, looks = 0, 0
local function lookUp()
  if scaleNative then return scaleNative end
  if os.clock() < nextLook then return nil end
  nextLook = os.clock() + 5
  looks = looks + 1
  local ok, f = pcall(U.native, 'CompanionScale')
  scaleNative = ok and f or nil
  G.available = scaleNative ~= nil
  if scaleNative or looks <= 3 then
    local kind = 'none'
    pcall(function() kind = 'raw ' .. type(rawget(_G, 'CompanionScale')) .. ' / global ' .. type(_G['CompanionScale']) .. ' / Game: ' .. type(Game['CompanionScale']) end)
    U.trace('growth plugin %s (look %d; global %s)', scaleNative and 'found' or 'NOT found', looks, kind)
  end
  return scaleNative
end
G.available = false
G.lookUp = lookUp

local function send(f, scale)
  if not lookUp() or not R.alive(f) then return false end
  local ok, yes = pcall(scaleNative, f.entity, scale, (C.v.scaleFrom or 6) + 10 * (C.v.scaleWhen or 2))
  -- one line each time the answer changes, so trace.log shows whether the plugin found the person
  local answer = ok and (yes and 'yes' or 'no') or ('error ' .. tostring(yes))
  if f.lastScaleAnswer ~= answer then
    f.lastScaleAnswer = answer
    U.trace('size %s: %.2f (mode %d), plugin answered %s', f.name, scale, C.v.scaleFrom or 6, answer)
  end
  return ok and yes
end

-- Which single bone the 'one part' test method resizes.
function G.setTestBone(name)
  local ok, f = pcall(U.native, 'CompanionScaleBone')
  if ok and f then
    local done, err = pcall(f, name)
    if done then G.testBone = name else U.trace('test bone %s: %s', name, tostring(err)) end
  else
    U.trace('test bone: the plugin has no CompanionScaleBone')
  end
end

-- A giant that moves at a person's pace looks weightless, so time runs slower for a bigger follower: by the square
-- root of the size, as a pendulum's swing goes. Set again only when the size has moved enough to see.
local function pace(scale)
  if not C.v.slowWithSize then return 1 end
  return U.clamp(1 / math.sqrt(math.max(scale, 0.05)), 0.12, 1.6)
end

local function setPace(f, scale)
  local want = pace(scale)
  -- said again every ten seconds: a follower called back is a new body that has not been told
  if f.pace and math.abs(f.pace - want) < 0.02 and os.clock() - (f.paceAt or 0) < 10 then return end
  f.paceAt = os.clock()
  local reason = CName.new('CompanionSize')
  local ok, err
  if math.abs(want - 1) < 0.02 then
    ok, err = pcall(function() f.entity:UnsetIndividualTimeDilation(CName.new('')) end)
  else
    ok, err = pcall(function()
      f.entity:SetIndividualTimeDilation(reason, want, 100000, CName.new(''), CName.new(''), false)
    end)
    if not ok then
      ok, err = pcall(function()
        TimeDilationHelper.SetIndividualTimeDilation(f.entity, reason, want, 100000, CName.new(''), CName.new(''))
      end)
    end
  end
  -- what the game says it took, written down whenever the answer or the pace has changed enough to matter
  if f.paceAnswer ~= ok or math.abs((f.paceLogged or 1) - want) >= 0.05 then
    f.paceAnswer = ok
    f.paceLogged = want
    local has, value = '?', '?'
    pcall(function() has = tostring(f.entity:HasIndividualTimeDilation(reason)) end)
    pcall(function() value = string.format('%.2f', f.entity:GetTimeDilationValue()) end)
    U.trace('pace %s: %.2f at size %.2f %s (the game says: has it %s, runs at %s)', f.name, want, scale,
      ok and 'set' or ('FAILED ' .. tostring(err)), has, value)
  end
  f.pace = want
end
G.setPace = setPace

-- FULL DETAIL AT ANY DISTANCE. The game swaps a person's meshes for coarser ones, and runs fewer of their animation
-- steps, by how far away they stand -- which is wrong for someone the size of a building. For a follower every
-- visual part is told to use its finest level and the animation its fullest, said again every ten seconds (a new
-- body, or new clothes, start untold). A part takes the level when it is made, so each is switched off and on once.
-- A look, changing nothing: how many of the follower's mesh parts are switched on, written down with the distance
-- and the size each time the number changes. If the game swaps the outfit for its far-away stand-in by switching
-- parts off and on, this shows it, and at what distance.
local function watchDetail(f)
  if not f.entity or os.clock() - (f.watchAt or 0) < 1 then return end
  f.watchAt = os.clock()
  local parts
  if not pcall(function() parts = f.entity:GetComponents() end) or not parts then return end
  local on, off = 0, 0
  local isOn, isOff = {}, {}
  for _, c in ipairs(parts) do
    pcall(function()
      if c:IsA('entIVisualComponent') then
        local cls = tostring(c:GetClassName())
        if cls:find('Mesh') or cls:find('Cloth') then
          if c:IsEnabled() then on = on + 1 isOn[#isOn + 1] = c else off = off + 1 isOff[#isOff + 1] = c end
        end
      end
    end)
  end
  local far, high = -1, 0
  pcall(function()
    local a, b = Game.GetPlayer():GetWorldPosition(), f.entity:GetWorldPosition()
    far = math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2)
    high = a.z - b.z
  end)
  -- KEEPING THE OUTFIT. Measured in game: once the player is about 25 m from the follower's feet (which riding a
  -- tall one always is) the game switches all but one of the mesh parts off, and shows that one, the far-away
  -- stand-in, in their place; walking back within about 30 m undoes it. So when most parts are found off they are
  -- switched back on (the same switch every follower already gets on arriving), and the part left on is taken for
  -- the stand-in and switched off until the player is near again.
  if C.v.fullDetail and C.v.outfitTest and off > on and off >= 4 then
    f.holdLines = (f.holdLines or 0) + 1
    local say = f.holdLines <= 30
    if say then U.trace('outfit %s: %d parts were switched off at %.0f m; switching them back on', f.name, off, far) end
    local back = 0
    for _, c in ipairs(isOff) do
      if pcall(function() c:Toggle(true) end) then back = back + 1 end
    end
    if say then U.trace('outfit %s: %d switched back on', f.name, back) end
    if C.v.outfitTestHide and on >= 1 and on <= 2 then
      f.standIns = f.standIns or {}
      for _, c in ipairs(isOn) do
        local name = '?'
        pcall(function() name = tostring(c:GetName()) .. ' (' .. tostring(c:GetClassName()) .. ')' end)
        if say then U.trace('outfit %s: taking %s for the stand-in, switching it off', f.name, name) end
        if pcall(function() c:Toggle(false) end) then f.standIns[#f.standIns + 1] = c end
      end
      f.standInFar = far
    end
    on, off = on + back, off - back
  elseif f.standIns and (far >= 0 and far < math.max(8, (f.standInFar or 25) - 8) or not (C.v.outfitTest and C.v.outfitTestHide)) then
    -- near again: the game is back to its own way of showing them, so the stand-in goes back to how it was
    local n = 0
    for _, c in ipairs(f.standIns) do
      if pcall(function() c:Toggle(true) end) then n = n + 1 end
    end
    U.trace('outfit %s: near again (%.0f m), %d stand-in parts switched back on', f.name, far, n)
    f.standIns, f.standInFar = nil, nil
  end
  local band = far < 0 and -1 or math.floor(far / 10)
  local key = on .. '/' .. off
  if f.watchKey ~= key or f.watchBand ~= band then
    f.watchLines = (f.watchLines or 0) + 1
    if f.watchKey ~= key or f.watchLines <= 200 then
      U.trace('look %s: %d mesh parts on, %d off; player %.0f m from the feet (%.0f m up), size %.2f%s', f.name, on, off,
        far, high, f.scale or 1, f.riding and ', riding' or '')
    end
    f.watchKey, f.watchBand = key, band
  end
end

local function detail(f)
  if not C.v.fullDetail or not f.entity then return end
  if os.clock() - (f.detailAt or 0) < (C.v.keepOutfit and 2 or 10) then return end
  f.detailAt = os.clock()
  local parts
  local ok, err = pcall(function() parts = f.entity:GetComponents() end)
  if not ok or not parts then
    if not f.detailFailed then f.detailFailed = true U.trace('detail %s: no list of parts (%s)', f.name, tostring(err)) end
    return
  end
  -- a new body starts untold
  local body = 'one'
  pcall(function() body = tostring(f.entity:GetEntityID().hash) end)
  if f.detailBody ~= body or not f.detailDone then f.detailBody, f.detailDone, f.detailOn = body, {}, {} end
  local visual, changed, anim, cycled, always, proxies, restored = 0, 0, 0, 0, 0, 0, 0
  for _, c in ipairs(parts) do
    pcall(function()
      if c:IsA('entIVisualComponent') then
        visual = visual + 1
        local key = tostring(c:GetName())
        local cls = tostring(c:GetClassName())
        local mesh = cls:find('Mesh') or cls:find('Cloth')
        -- how the part is shown by distance: 0 always, 1 with the full outfit, 2 only as the far-away stand-in
        local mode
        if C.v.keepOutfit and mesh then pcall(function() mode = EnumInt(c.LODMode) end) end
        if mesh and mode == 2 and C.v.keepOutfit then
          -- THE STAND-IN. From far away the game hides the whole outfit and shows this one coarse mesh instead,
          -- and "far" is measured from the feet, so a rider on a giant's shoulder is far away. It is kept off.
          if c:IsEnabled() then
            U.trace('detail %s: switching off the far stand-in %s', f.name, key)
            c:Toggle(false)
            proxies = proxies + 1
          end
          return
        end
        if c.forceLODLevel ~= 0 then
          c.forceLODLevel = 0
          changed = changed + 1
          f.detailDone[key] = nil
        end
        if mesh and mode == 1 and C.v.keepOutfit then
          c.LODMode = entMeshComponentLODMode.AlwaysVisible
          always = always + 1
          f.detailDone[key] = nil
        end
        pcall(function() if c.forcedLodDistance ~= entForcedLodDistance.Cinematic then c.forcedLodDistance = entForcedLodDistance.Cinematic end end)
        if not f.detailDone[key] then
          -- a part takes its settings when it is made, so it is switched off and on once
          f.detailDone[key] = true
          if mesh and c:IsEnabled() then
            f.detailOn[key] = true
            c:Toggle(false)
            c:Toggle(true)
            cycled = cycled + 1
          end
        elseif mesh and C.v.keepOutfit and f.detailOn[key] and not c:IsEnabled() then
          -- the game switched off a part that was on: back on
          U.trace('detail %s: putting back %s', f.name, key)
          c:Toggle(true)
          restored = restored + 1
        end
      elseif c:IsA('entAnimatedComponent') then
        if c.clientForcedLod ~= 0 or c.serverForcedLod ~= 0 then
          c.clientForcedLod = 0
          c.serverForcedLod = 0
          anim = anim + 1
        end
        pcall(function() c.useLongRangeVisibility = true end)
      elseif c:IsA('entVisualControllerComponent') then
        pcall(function() c.forcedLodDistance = entForcedLodDistance.Cinematic end)
      end
    end)
  end
  if changed + anim + cycled + always + proxies + restored > 0 then
    f.detailLines = (f.detailLines or 0) + 1
    if f.detailLines <= 40 or f.detailLines % 50 == 0 then
      local far = -1
      pcall(function()
        local a, b = Game.GetPlayer():GetWorldPosition(), f.entity:GetWorldPosition()
        far = math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2)
      end)
      U.trace('detail %s (%.0f m away): %d visual parts; finest level set on %d, always-shown set on %d, switched off and on %d, '
        .. 'far stand-ins switched off %d, parts the game had switched off put back %d, animation parts set to full %d',
        f.name, far, visual, changed, always, cycled, proxies, restored, anim)
    end
  end
end
G.detail = detail

function G.setTarget(f, target)
  if not f then return end
  f.targetScale = U.clamp(target, C.v.minScale, C.v.maxScale)
  R.save()
end

function G.nudge(f, by)
  if not f then return end
  G.setTarget(f, (f.targetScale or 1) + by)
end

-- GROWTH SPURTS: now and then a follower shoots up all at once, by a part of their own size, much faster than a
-- size asked for by hand. `spurt` does one; with the option on, each follower has them at random.
-- How far along a pulsing spurt is in size (0..1) at the part p (0..1) of its time: a steady climb with a wave on
-- it. `dip` above 1 makes the wave steeper than the climb, so the size really sinks between the surges.
local function pulsed(p, n, dip)
  return p + dip / (2 * math.pi * n) * math.sin(2 * math.pi * n * p)
end
G.pulsed = pulsed

function G.spurt(f)
  if not f or not R.alive(f) then return end
  local lo, hi = C.v.spurtLeast or 0.15, C.v.spurtMost or 0.6
  if hi < lo then lo, hi = hi, lo end
  local by = lo + math.random() * (hi - lo)
  local from = f.targetScale or f.scale or 1
  local to = U.clamp(from * (1 + by), C.v.minScale, C.v.maxScale)
  if to - from < 0.01 then return end      -- already as big as allowed
  f.targetScale = to
  -- IN PULSES: the size surges, sinks back for a moment, and surges further, several times over, ending on `to`.
  local pulses = math.max(1, math.floor((C.v.spurtPulses or 4) + 0.5))
  f.pulse = { from = f.scale or from, to = to, t = 0, n = pulses, beat = 0,
    time = pulses * math.max(0.15, C.v.spurtPulseSeconds or 0.7) }
  R.save()
  U.trace('spurt %s: %.2f to %.2f', f.name, from, to)
  E.emit('growthSpurt', f, from, to)
end

-- The waits were changed in the window: every follower draws a new one, or a long wait drawn under the old settings
-- would still have to run out first.
function G.spurtSettingsChanged()
  for _, f in ipairs(R.list) do f.spurtIn = nil end
end

local function spurts(f, dt)
  if not C.v.spurts then f.spurtIn = nil return end
  if not f.spurtIn then
    local lo, hi = C.v.spurtEveryLeast or 60, C.v.spurtEveryMost or 240
    if hi < lo then lo, hi = hi, lo end
    f.spurtIn = lo + math.random() * (hi - lo)
  end
  f.spurtIn = f.spurtIn - dt
  if f.spurtIn <= 0 then
    f.spurtIn = nil
    G.spurt(f)
  end
end

function G.reset(f)
  if not f then return end
  f.targetScale = 1.0
  R.save()
end

local refresh = 0
function G.update(dt)
  if not lookUp() then return end
  refresh = refresh + dt
  local periodic = refresh >= 0.5
  if periodic then refresh = 0 end
  for _, f in ipairs(R.list) do
    if C.v.gradualGrowth and R.alive(f) then
      f.targetScale = math.min(C.v.maxScale, (f.targetScale or 1) + C.v.gradualPerMinute * dt / 60)
    end
    if R.alive(f) then spurts(f, dt) end
    local target = U.clamp(f.targetScale or 1, C.v.minScale, C.v.maxScale)
    f.targetScale = target
    local now = f.scale or 1
    local pulse = f.pulse
    if pulse and (not R.alive(f) or math.abs(target - pulse.to) > 0.05) then pulse, f.pulse = nil, nil end   -- a size was asked for by hand
    if pulse then
      target, f.targetScale = pulse.to, pulse.to
      pulse.t = pulse.t + dt
      local p = math.min(1, pulse.t / pulse.time)
      local previous = now
      now = math.max(C.v.minScale, pulse.from + (pulse.to - pulse.from) * pulsed(p, pulse.n, C.v.spurtDip or 1.7))
      if p >= 1 then now, f.pulse = pulse.to, nil end
      f.scale = now
      if not f.growing then
        f.growing = true
        E.emit('growthStarted', f, previous, pulse.to)
      end
      f.growingAt = os.clock()
      local beat = math.min(pulse.n, math.floor(p * pulse.n) + 1)
      if beat ~= pulse.beat then
        pulse.beat = beat
        E.emit('growthPulse', f, beat, pulse.n)
      end
      E.emit('sizeChanged', f, now, previous, dt)
      send(f, now)
    end
    local moving = not pulse and math.abs(target - now) > 1e-3
    if moving then
      local step = C.v.growSpeed * dt * math.max(1, now)   -- the same feel at any size
      if math.abs(target - now) <= step then now = target
      elseif target > now then now = now + step
      else now = now - step end
      local previous = f.scale or 1
      f.scale = now
      if R.alive(f) then
        if not f.growing and math.abs(target - previous) > 0.01 then
          f.growing = true
          E.emit('growthStarted', f, previous, target)
        end
        f.growingAt = os.clock()
        E.emit('sizeChanged', f, now, previous, dt)
      end
    elseif f.growing and os.clock() - (f.growingAt or 0) > 0.5 then
      -- arrived, and stayed: slow steady growth is one long change, not hundreds of small ones
      f.growing = false
      if R.alive(f) then E.emit('growthFinished', f, now) end
    end
    if moving or periodic then
      if not R.alive(f) then f.scale = 1.0
      else
        send(f, f.scale)
        if periodic then setPace(f, f.scale) detail(f) watchDetail(f) end
      end
    end
  end
end

-- Let everyone go at their real size (dismissed, mod unloaded).
function G.releaseAll()
  for _, f in ipairs(R.list) do
    if R.alive(f) then send(f, 1.0) end
  end
end

R.onDismiss = function(f) if R.alive(f) then send(f, 1.0) setPace(f, 1.0) end end

return G
