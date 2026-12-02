-- Night City Companions -- things that happen, for anything that wants to react to them.
--
--   local E = GetMod('NightCityCompanions').events        -- from another CET mod
--   E.on('sizeChanged', function(f, scale, previous) ... end)
--
-- f is the follower: f.name, f.entity (the game object), f.scale, f.targetScale.
--   growthStarted (f, from, to)        the size began to move toward `to`
--   sizeChanged   (f, scale, previous, dt) every frame the size moves; dt is the frame's length in seconds
--   growthSpurt   (f, from, to)        a sudden spurt began (growthStarted follows as usual)
--   growthPulse   (f, beat, of)        one surge of a spurt began: beat 1..of
--   growthFinished(f, scale)           the size arrived
--   footstep      (f, side, place, distance)  a follower of at least `stepMinScale` put a foot down;
--                                       side is 'Left' or 'Right', place is { x, y, z }, distance is to the player
-- A listener that fails is switched off and named in trace.log; it never stops the mod.
local U = require('modules/util')

local E = { listeners = {} }

function E.on(name, fn)
  if type(fn) ~= 'function' then return nil end
  E.listeners[name] = E.listeners[name] or {}
  table.insert(E.listeners[name], fn)
  return fn
end

function E.off(name, fn)
  local l = E.listeners[name]
  if not l then return end
  for i = #l, 1, -1 do if l[i] == fn then table.remove(l, i) end end
end

function E.emit(name, ...)
  local l = E.listeners[name]
  if not l then return end
  for i = #l, 1, -1 do
    local ok, err = pcall(l[i], ...)
    if not ok then
      U.trace('event %s: a listener failed and was switched off (%s)', name, tostring(err))
      table.remove(l, i)
    end
  end
end

return E
