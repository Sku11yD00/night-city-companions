-- Night City Companions -- climbing up a large follower and riding on them (shoulder, head, open palm).
--
-- The follower's collision does not grow with them (the CompanionScale plugin scales what is drawn, not the
-- capsule), so there is nothing physical to stand on. Riding holds the player at the mount point every frame, in the
-- follower's own frame, so the point walks and turns with them. The Climb key (or the window's button) plays an eased
-- climb from where you stand to the mount point, or jumps straight up with the comfort option.
-- While riding, "walk where I look" sends the follower a few of their own strides in the direction you face.
local U = require('modules/util')
local C = require('modules/config')
local R = require('modules/roster')
local okSolid, Solid = pcall(require, 'modules/solid')
if not okSolid then Solid = nil end

local Ride = {}
Ride.state = 'none'     -- none | climbing | mounted
Ride.follower = nil
Ride.mount = 1

local climb = { t = 0, from = nil }

-- LOOKING AROUND WHILE HELD. The player is put at the riding spot every frame, and that takes a facing with it. Read
-- back from the player, the facing is the one from the frame before, which undoes every turn of the mouse: up and
-- down still worked (that is the camera's), side to side did not. So while riding the facing is kept here and turned
-- by the look input itself (Ride.look, fed from the player's own input in init.lua).
Ride.yaw = nil

local function teleport(pos)
  local player = Game.GetPlayer()
  if not player then return end
  local rot
  if Ride.yaw then
    rot = EulerAngles.new(0, 0, Ride.yaw)
  else
    pcall(function() rot = player:GetWorldOrientation():ToEulerAngles() end)
    rot = rot or EulerAngles.new(0, 0, player:GetWorldYaw())
  end
  Game.GetTeleportationFacility():Teleport(player, pos, rot)
end

local function takeYaw()
  local player = Game.GetPlayer()
  Ride.yaw = nil
  pcall(function() Ride.yaw = player:GetWorldOrientation():ToEulerAngles().yaw end)
  if not Ride.yaw then pcall(function() Ride.yaw = player:GetWorldYaw() end) end
end

-- value: how far the mouse moved, or how far the stick is pushed (-1..1)
function Ride.look(value, stick)
  if Ride.state == 'none' or not Ride.yaw or not value then return end
  local turn = stick and value * (C.v.rideLookStick or 2.5) or value * (C.v.rideLookMouse or 0.05)
  Ride.yaw = (Ride.yaw - turn) % 360
  if Ride.yaw > 180 then Ride.yaw = Ride.yaw - 360 end
end

-- A riding spot sits on the follower's own bone when the plugin can say where that is, so it leans, turns and
-- swings with their body; `lift` is how far above the bone the player's feet go, in metres on a person of normal
-- size. Without the plugin's answer it is the fixed place from the settings, which only follows where they stand.
local onBone = {
  ['Right shoulder'] = { 'RightArm', 0.07 },
  ['Left shoulder'] = { 'LeftArm', 0.07 },
  ['Head'] = { 'HeadTip', 0.02 },
  ['Open palm'] = { 'RightHand', 0.05 },
}

local function mountPoint(f, index)
  local m = C.v.mounts[index] or C.v.mounts[1]
  local b = onBone[m.name]
  if b and Solid and Solid.boneWorld then
    local at = Solid.boneWorld(f, b[1])
    local how = at and 'bone' or 'fixed'
    if f.rideHow ~= how .. index then
      f.rideHow = how .. index
      U.trace('ride %s: spot %s follows %s', f.name, m.name, at and ('the bone ' .. b[1]) or 'a fixed place (no bone from the plugin)')
    end
    if at then return Vector4.new(at[1], at[2], at[3] + b[2] * (f.scale or 1), 1.0) end
  end
  return U.localToWorld(f.entity, m.offset, f.scale or 1)
end

local function bigEnough(f)
  return f and R.alive(f) and (f.scale or 1) >= C.v.rideMinScale - 1e-3
end
Ride.bigEnough = bigEnough

local function smooth(x)
  x = U.clamp(x, 0, 1)
  return x * x * (3 - 2 * x)
end

function Ride.start(f, index)
  f = f or R.current()
  if not bigEnough(f) then
    U.say('%s needs to be at least %.1fx tall to climb', f and f.name or 'A follower', C.v.rideMinScale)
    return
  end
  local player = Game.GetPlayer()
  if not player then return end
  Ride.follower, Ride.mount = f, index or Ride.mount
  takeYaw()
  f.riding = true
  if C.v.comfortFade or C.v.climbSeconds <= 0 then
    Ride.state = 'mounted'
  else
    climb.t = 0
    local p = player:GetWorldPosition()
    climb.from = { x = p.x, y = p.y, z = p.z }
    Ride.state = 'climbing'
  end
  U.say('climbing onto %s', f.name)
end

function Ride.dismount()
  local f = Ride.follower
  Ride.state, Ride.follower = 'none', nil
  if not f then Ride.yaw = nil return end
  f.riding = false
  if R.alive(f) then
    -- set down beside them, on their right, at their feet
    local p = U.localToWorld(f.entity, { 0.6, 0.2, 0.0 }, f.scale or 1)
    teleport(Vector4.new(p.x, p.y, f.entity:GetWorldPosition().z + 0.1, 1.0))
  end
  Ride.yaw = nil
end

function Ride.cycleMount()
  Ride.mount = Ride.mount % #C.v.mounts + 1
  U.say('mount: %s', C.v.mounts[Ride.mount].name)
end

-- The follower walks a few strides the way the player faces.
function Ride.walkWhereLooking()
  local f = Ride.follower or R.current()
  if not f or not R.alive(f) then return end
  U.try('walk', function()
    local fwd = Game.GetCameraSystem():GetActiveCameraForward()
    local l = math.sqrt(fwd.x * fwd.x + fwd.y * fwd.y)
    if l < 1e-3 then return end
    local p = f.entity:GetWorldPosition()
    local d = C.v.walkDistance * (f.scale or 1)
    local to = Vector4.new(p.x + fwd.x / l * d, p.y + fwd.y / l * d, p.z, 1.0)
    -- the shape AMM uses for its "move to" command
    local dest = NewObject('WorldPosition')
    dest:SetVector4(dest, to)
    local spec = NewObject('AIPositionSpec')
    spec:SetWorldPosition(spec, dest)
    local cmd = NewObject('handle:AIMoveToCommand')
    cmd.movementTarget = spec
    cmd.rotateEntityTowardsFacingTarget = false
    cmd.ignoreNavigation = true
    cmd.desiredDistanceFromTarget = 0.5
    cmd.movementType = 'Walk'
    cmd.finishWhenDestinationReached = true
    f.entity:GetAIControllerComponent():SendCommand(cmd)
  end)
end

function Ride.update(dt)
  if Ride.state == 'none' then return end
  local f = Ride.follower
  if not f or not R.alive(f) then
    Ride.state, Ride.follower = 'none', nil
    return
  end
  if Ride.state == 'climbing' then
    climb.t = climb.t + dt
    local k = smooth(climb.t / math.max(0.05, C.v.climbSeconds))
    local to = mountPoint(f, Ride.mount)
    -- up first, then over: the height leads the horizontal movement
    local kz = smooth(math.min(1, k * 1.5))
    local x = climb.from.x + (to.x - climb.from.x) * k
    local y = climb.from.y + (to.y - climb.from.y) * k
    local z = climb.from.z + (to.z - climb.from.z) * kz
    teleport(Vector4.new(x, y, z, 1.0))
    if k >= 1 then Ride.state = 'mounted' end
  elseif Ride.state == 'mounted' then
    -- TEST (rideHoldEvery above 1): the hold is only applied every so many frames. Putting the player in place is a
    -- teleport, and the game may be dropping the follower's detail because it sees a teleport every frame; if the
    -- detail comes back between holds, that is the cause.
    Ride.frame = (Ride.frame or 0) + 1
    local every = math.max(1, math.floor((C.v.rideHoldEvery or 1) + 0.5))
    if Ride.frame % every == 0 then teleport(mountPoint(f, Ride.mount)) end
  end
end

return Ride
