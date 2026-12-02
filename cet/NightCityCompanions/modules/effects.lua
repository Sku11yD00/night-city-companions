-- Night City Companions -- what size feels like: the view shakes while a follower grows and when a big one puts a
-- foot down near you, and a sound of your choosing can go with each. All of it hangs on the events in events.lua.
local U = require('modules/util')
local C = require('modules/config')
local R = require('modules/roster')
local E = require('modules/events')
local okSolid, Solid = pcall(require, 'modules/solid')
if not okSolid then Solid = nil end

local X = {}
local shake = 0          -- how hard the view shakes now, in metres
local moved = false      -- the camera is off its place and has to be put back
local lastSound = {}

local function distanceTo(place)
  local player = Game.GetPlayer()
  if not player then return 1e9 end
  local p = player:GetWorldPosition()
  local dx, dy, dz = p.x - place[1], p.y - place[2], p.z - place[3]
  return math.sqrt(dx * dx + dy * dy + dz * dz)
end

function X.kick(amount)
  shake = math.min(C.v.shakeMost or 0.08, math.max(shake, amount))
end

-- A sound by the game's own name for it; nothing when the slot is empty. Not more often than `gap` seconds.
function X.sound(slot, gap)
  local name = C.v.sounds and C.v.sounds[slot]
  if not name or name == '' then return end
  local now = os.clock()
  if now - (lastSound[slot] or 0) < (gap or 0) then return end
  lastSound[slot] = now
  pcall(function() Game.GetAudioSystem():Play(CName.new(name)) end)
end

E.on('growthStarted', function(f, from, to)
  U.trace('growth %s: %.2f toward %.2f', f.name, from, to)
  X.sound(to > from and 'growStart' or 'shrinkStart', 0.5)
end)

E.on('sizeChanged', function(f, scale, previous, dt)
  if not C.v.shakeOnGrowth or not f.entity then return end
  local p = f.entity:GetWorldPosition()
  local d = distanceTo({ p.x, p.y, p.z })
  -- stronger the bigger they are and the faster they change, fading over a few of their own body lengths
  local reach = 6 * math.max(scale, 1)
  local near = U.clamp(1 - d / reach, 0, 1)
  local rate = math.abs(scale - previous) / math.max(previous, 0.05) / math.max(dt or 0.016, 0.001)   -- per second
  X.kick((C.v.shakeGrowth or 1) * near * math.min(0.012, rate * 0.02) * math.min(3, math.sqrt(math.max(scale, 1))))
  if rate < 0.05 then return end
  X.sound('growing', 1.5)
end)

E.on('growthSpurt', function(f, from, to)
  X.sound('spurt', 0.5)
  if C.v.shakeOnGrowth then X.kick((C.v.shakeGrowth or 1) * 0.03) end
  pcall(function() U.say('%s has a growth spurt', f.name) end)
end)

E.on('growthPulse', function(f, beat, of)
  X.sound('pulse', 0.1)
  if C.v.shakeOnGrowth and f.entity then
    local p = f.entity:GetWorldPosition()
    local near = U.clamp(1 - distanceTo({ p.x, p.y, p.z }) / (8 * math.max(f.scale or 1, 1)), 0, 1)
    X.kick((C.v.shakeGrowth or 1) * near * 0.035)
  end
end)

E.on('growthFinished', function(f, scale)
  U.trace('growth %s: arrived at %.2f', f.name, scale)
  X.sound('growEnd', 0.5)
end)

E.on('footstep', function(f, side, place, distance)
  if not C.v.shakeOnSteps then return end
  local scale = f.scale or 1
  local reach = 8 * scale
  local near = U.clamp(1 - distance / reach, 0, 1)
  X.kick((C.v.shakeSteps or 1) * near * near * math.min(0.07, 0.004 * scale))
  if near > 0 then X.sound('footstep', 0.15) end
end)

-- Footsteps: a foot that was lifted and has come back down. Heights are above where the follower stands, measured
-- on the foot bone, which rests a little above the ground.
local function steps(f)
  local scale = f.scale or 1
  if scale < (C.v.stepMinScale or 3) or not Solid or not Solid.boneWorld then f.feet = nil return end
  local ground = f.entity:GetWorldPosition().z
  f.feet = f.feet or {}
  for _, side in ipairs({ 'Left', 'Right' }) do
    local at = Solid.boneWorld(f, side .. 'Foot')
    if at then
      local h = (at[3] - ground) / scale
      local foot = f.feet[side] or { low = h, up = false }
      f.feet[side] = foot
      if h < foot.low then foot.low = h end          -- the resting height, learned as they walk
      if not foot.up and h > foot.low + 0.07 then foot.up = true
      elseif foot.up and h < foot.low + 0.025 then
        foot.up = false
        f.stepCount = (f.stepCount or 0) + 1
        if f.stepCount == 1 then U.trace('steps %s: first footstep felt at size %.2f', f.name, scale) end
        E.emit('footstep', f, side, at, distanceTo(at))
      end
    end
  end
end

function X.update(dt)
  for _, f in ipairs(R.list) do
    if R.alive(f) then steps(f) end
  end
  local player = Game.GetPlayer()
  if not player then return end
  if shake < 0.0005 then
    shake = 0
    if moved then
      moved = false
      pcall(function() player:GetFPPCameraComponent():SetLocalPosition(Vector4.new(0, 0, 0, 1)) end)
    end
    return
  end
  moved = true
  local x, z = (math.random() * 2 - 1) * shake, (math.random() * 2 - 1) * shake
  pcall(function() player:GetFPPCameraComponent():SetLocalPosition(Vector4.new(x, 0, z, 1)) end)
  shake = shake * math.exp(-(C.v.shakeFade or 7) * dt)
end

-- The view back in its place (mod unloaded).
function X.rest()
  shake = 0
  if not moved then return end
  moved = false
  pcall(function() Game.GetPlayer():GetFPPCameraComponent():SetLocalPosition(Vector4.new(0, 0, 0, 1)) end)
end

return X
