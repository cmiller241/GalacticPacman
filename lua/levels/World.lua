-- lua/levels/World.lua
--
-- Builds every hand-placed part of the world — the landmarks, the dome's
-- Tiled interior, the player — called once per love.load (so again on
-- every EXIT TO TITLE). The random asteroid-belt field around them is
-- lua/setup/WorldGen.lua's job, streamed in afterwards.
--
-- Where each one goes is lua/levels/MapLayout.lua's say (edited with
-- tools/map-editor.html; read through lua/levels/Layout.lua) — re-read
-- at the start of every build, so a saved layout shows up on EXIT TO
-- TITLE.
--
-- Each landmark lives in its own module next to this one. They're built
-- in a fixed order, and the order matters:
--   * the expressway comes last, so its exits can go to any landmark
--     and its route is checked against all of them;
--   * state.planetoids' order is the order planets are drawn and
--     collided in;
--   * RobotButler reads state.beams[1] as the home beam;
--   * several builders draw random numbers, so moving one changes the
--     world every later one makes.
-- So add new landmarks at the end unless they must come earlier.

local state = require("lua.state")
local constants = require("lua.constants")
local worldGen = require("lua.setup.WorldGen")
local Player = require("lua.entities.Player")
local MissileOutpost = require("lua.world.MissileOutpost")
local Layout = require("lua.levels.Layout")

local SkyDome = require("lua.levels.SkyDome")
local PinballPlanet = require("lua.levels.PinballPlanet")
local WaterPlanets = require("lua.levels.WaterPlanets")
local FishermanPlanet = require("lua.levels.FishermanPlanet")
local CrackedPlanets = require("lua.levels.CrackedPlanets")
local BeltLanding = require("lua.levels.BeltLanding")
local MiningPlanet = require("lua.levels.MiningPlanet")
local DomeInterior = require("lua.levels.DomeInterior")
local Expressway = require("lua.levels.Expressway")
local MazePlanet = require("lua.levels.MazePlanet")
local Spaceship = require("lua.levels.Spaceship")
local TetrisPlanet = require("lua.levels.TetrisPlanet")
local ZumaPlanet = require("lua.levels.ZumaPlanet")
local RpgPlanet = require("lua.levels.RpgPlanet")
local TransWarp = require("lua.world.TransWarp")

local World = {}

-- Switch optional landmarks off here (e.g. to test without them).
World.SHOW = {
  pinballPlanet = true,   -- the pinball planet and its entry beam
  crackedPlanet = true,
  tiledPlanet = true,     -- needs crackedPlanet (it's placed below it)
  expressway = true,     -- the expressway and its entries/exits
  missileOutposts = true,
  mazePlanet = true,      -- the maze planet and its entry beam
  spaceship = true,       -- Bob's spaceship and its two beams
  tetrisPlanet = true,    -- the Tetris planet and its two beams
  zumaPlanet = true,      -- the Zuma planet and its two beams
  rpgPlanet = true,       -- the RPG planet (a cube world) and its entry beam
  transwarp = true,       -- the transwarp highways (seen from Bob's spaceship)
}

-- The home cell (see SkyDome.homeCell) — set by World.build.
World.HOME_CELL_COL, World.HOME_CELL_ROW = nil, nil

-- The player starts behind the shelter's closed door: the opening beat
-- (see SpaceShelter.lua's intro state machine) slides it open around
-- him, then closes it once he's stepped out. state.introLocked (checked
-- in love.update) keeps movement input from interrupting that.
local function spawnPlayer(dome)
  local topY = dome:trueSurfaceY()
  local doorwayX = state.spaceShelter and (state.spaceShelter:getDoorwayPosition()) or dome.pos.x
  state.player = Player.new(doorwayX, topY - constants.PLAYER_RADIUS)
  state.player.onSurface = true
  state.player.currentPlanet = dome
  state.player.lastInfluencePlanet = dome
  state.player.angle = -math.pi / 2
  state.introLocked = true

  -- Where Player:respawn puts him back after dying — this same doorway.
  state.respawnPoint = { x = doorwayX, y = topY - constants.PLAYER_RADIUS, planet = dome }
end

-- Missile outposts just past the asteroid belt's outer edge (see
-- lua/world/MissileOutpost.lua): three small planets, each with a
-- missile cannon and an Ooomba that mans it once he comes near. Random
-- spawns are kept off them.
local function buildMissileOutposts()
  local sunX, sunY = worldGen.sunPos()
  local beltInner, beltOuter = worldGen.beltRadii()
  -- (Where lua/levels/MapLayout.lua puts them.)
  local positions = {}
  for _, p in ipairs(Layout.data().outposts or {}) do
    positions[#positions + 1] = { Layout.toWorld(p) }
  end
  state.outposts = MissileOutpost.createAll(sunX, sunY, beltInner, beltOuter, positions)
  state.clearLanes = state.clearLanes or {}
  for _, o in ipairs(state.outposts) do
    local p = o.planet
    table.insert(state.clearLanes, { p.pos.x, p.pos.y, p.pos.x, p.pos.y, p.radius + 700 })
  end
end

-- The transwarp highways (see lua/world/TransWarp.lua), from the layout.
local function buildTransWarps()
  local specs = {}
  for _, t in ipairs(Layout.data().transwarp or {}) do
    local pts = {}
    for _, p in ipairs(t.points or {}) do pts[#pts + 1] = { Layout.toWorld(p) } end
    specs[#specs + 1] = { points = pts, closed = t.closed, lanes = t.lanes,
      waveAmplitude = t.waveAmplitude, waveLength = t.waveLength }
  end
  TransWarp.buildAll(specs)
end

-- Returns { dome = <the sky dome>, expresswayEntry = { planet, cannon }
-- or nil }.
function World.build()
  local SHOW = World.SHOW
  Layout.reload()

  local dome = SkyDome.build()
  World.HOME_CELL_COL, World.HOME_CELL_ROW = SkyDome.homeCell(dome)
  if SHOW.pinballPlanet then PinballPlanet.build(dome) end
  WaterPlanets.build()
  FishermanPlanet.build()
  if SHOW.crackedPlanet then CrackedPlanets.buildCracked(dome) end
  if SHOW.tiledPlanet then CrackedPlanets.buildTiled() end
  SkyDome.addRobotButler(dome)
  FishermanPlanet.addFisherman()
  BeltLanding.build(dome)
  MiningPlanet.build()
  if state.pinballPlanet then PinballPlanet.addEntryBeam(state.pinballPlanet) end
  DomeInterior.build(dome)
  BeltLanding.addSign()
  CrackedPlanets.addTiledPlanetOoombas()
  spawnPlayer(dome)

  if SHOW.missileOutposts then buildMissileOutposts() end
  if SHOW.mazePlanet then MazePlanet.addEntryBeam(MazePlanet.build()) end
  if SHOW.spaceship then Spaceship.addBeams(Spaceship.build()) end
  if SHOW.tetrisPlanet then TetrisPlanet.addBeams(TetrisPlanet.build()) end
  if SHOW.zumaPlanet then ZumaPlanet.addBeams(ZumaPlanet.build()) end
  if SHOW.rpgPlanet then RpgPlanet.addEntryBeam(RpgPlanet.build()) end
  local expresswayEntry = SHOW.expressway and Expressway.build() or nil
  if SHOW.transwarp then buildTransWarps() end

  return { dome = dome, expresswayEntry = expresswayEntry }
end

return World
