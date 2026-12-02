-- Night City Companions -- settings, with defaults, kept in settings.json beside init.lua.
local U = require('modules/util')

local C = {}
local PATH = 'settings.json'

C.defaults = {
  -- followers
  maxFollowers = 4,
  invulnerable = true,         -- recruited followers cannot die
  respawnLost = true,          -- a follower who despawned while you play is brought back near you (never after a load)
  teleportBeyond = 60,         -- metres: a follower further than this is brought to you
  recruitCopies = 'crowd',     -- recruit as a copy: 'crowd' (street people only), 'always', 'never'
  autoSaveContacts = true,     -- a new follower goes into your neurointerface contacts
  inCombat = 'cower',          -- 'cower': drop down and cover their head until the fight is over; 'fight'
  -- neurointerface
  callSeconds = 2.5,           -- the call rings this long before they arrive
  greetOnArrival = true,       -- a called contact says something when they arrive (needs the bridge)
  -- AI chat
  chatEnabled = true,
  historyTurns = 16,           -- lines of conversation sent with each message
  speakReplies = false,        -- the bridge reads replies aloud (needs --voice on the bridge)
  subtitleSeconds = 8,
  -- growth
  fullDetail = true,           -- followers are drawn and animated at full detail however far away they stand
  solidBody = true,            -- a big follower's legs, trunk and arms push the player out of them
  solidMinScale = 1.5,         -- ... from this size up
  solidPushSpeed = 12,         -- metres a second at most
  shakeOnGrowth = true,        -- the view shakes while a follower near you changes size
  shakeOnSteps = true,         -- ... and when a big one puts a foot down near you
  shakeGrowth = 1.0,           -- how strong, as a multiple
  shakeSteps = 1.0,
  shakeMost = 0.08,            -- the view never moves farther than this, in metres
  shakeFade = 7,               -- how fast a shake dies away
  stepMinScale = 3.0,          -- footsteps are felt from this size up
  sounds = {                   -- the game's own names for sounds; empty plays nothing
    growStart = '', growing = '', growEnd = '', shrinkStart = '', footstep = '', spurt = '', pulse = '',
  },
  holdOutfit = true,           -- parts the game switches off when the player is far from the feet are switched back on
  hideStandIn = true,          -- and the coarse far-away stand-in is switched off meanwhile
  keepOutfit = false,          -- experimental: full outfit always shown and the far-away stand-in kept off
  slowWithSize = true,         -- a bigger follower moves slower (and a smaller one quicker), as weight would have it
  scaleWhen = 2,               -- which passes of a frame carry the size: 2 the last only, 1 all but the animation's, 0 all
  scaleFrom = 6,               -- how the size is applied: 6 from the Hips (see red4ext/CompanionScale for the rest)
  growSpeed = 0.5,             -- scale units per second when changing size
  gradualGrowth = false,       -- followers keep growing slowly on their own
  gradualPerMinute = 0.05,
  spurts = false,              -- followers have sudden growth spurts at random
  spurtEveryLeast = 60,        -- seconds between spurts, at least and at most
  spurtEveryMost = 240,
  spurtLeast = 0.15,           -- how much of their own size one spurt adds, at least and at most
  spurtMost = 0.6,
  spurtPulses = 4,             -- a spurt comes in this many surges
  spurtPulseSeconds = 0.7,     -- how long one surge takes
  spurtDip = 1.7,              -- how far the size sinks back between surges (1 or less: it only pauses)
  minScale = 0.25,
  maxScale = 12.0,
  -- climbing and riding
  rideLookMouse = 0.05,        -- degrees turned per unit of mouse movement while riding
  rideLookStick = 2.5,         -- degrees a frame at full stick
  rideHoldEvery = 1,           -- test: hold the rider in place only every so many frames (1 = every frame)
  rideMinScale = 3.0,          -- a follower must be at least this big to climb
  climbSeconds = 1.6,          -- the climb from the ground to the mount point (0 = instant)
  comfortFade = false,         -- skip the climb movement and jump straight up (less motion)
  walkDistance = 6.0,          -- metres per "walk where I look" step, times their scale
  mounts = {
    -- right, forward, up in metres at scale 1; tuned in the window
    { name = 'Right shoulder', offset = { 0.17, -0.02, 1.50 } },
    { name = 'Left shoulder',  offset = { -0.17, -0.02, 1.50 } },
    { name = 'Head',           offset = { 0.0, -0.02, 1.84 } },
    { name = 'Open palm',      offset = { 0.30, 0.30, 1.05 } },
  },
}

local function merge(into, from)
  for k, v in pairs(from) do
    if type(v) == 'table' and type(into[k]) == 'table' and #v == 0 then
      merge(into[k], v)
    else
      into[k] = v
    end
  end
end

local function copy(t)
  if type(t) ~= 'table' then return t end
  local o = {}
  for k, v in pairs(t) do o[k] = copy(v) end
  return o
end

function C.load()
  C.v = copy(C.defaults)
  local saved = U.readJson(PATH)
  if type(saved) == 'table' then merge(C.v, saved) end
  return C.v
end

function C.save()
  U.writeJson(PATH, C.v)
end

C.load()
return C
