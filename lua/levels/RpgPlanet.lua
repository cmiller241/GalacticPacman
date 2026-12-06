-- lua/levels/RpgPlanet.lua
--
-- The RPG planet: a square RoundedRectPlanetoid holding a little top-down
-- RPG world on the six faces of a cube, one face showing at a time (see
-- lua/interiors/RpgInterior.lua, drawn automatically for any planetoid
-- with an .interior). Built like the maze planet (MazePlanet.lua): the
-- beam on its top drops him in the village on the front face, already a
-- ball; the magic circle in the village puts him back on top, beside the
-- beam.
--
-- Where lua/levels/MapLayout.lua says (down and to the left of the sun,
-- past the belt's outer edge: the maze planet's mirror image). Its cells are kept free
-- of random spawns (isSpawnExclusion: see WorldGen.lua).

local state = require("lua.state")
local Layout = require("lua.levels.Layout")
local RoundedRectPlanetoid = require("lua.world.RoundedRectPlanetoid")
local RpgInterior = require("lua.interiors.RpgInterior")
local Beam = require("lua.world.Beam")

local RpgPlanet = {}

local COLOR = { 0.18, 0.40, 0.16, 1 } -- forest green (hidden under the face, but shown by the minimap)
local BEAM_COLOR = { 0.45, 1.00, 0.45 }
-- The glass shell: the planet itself is built this much bigger all round
-- than the cube face, so he walks on the glass (see lua/effects/GlassShield.lua,
-- drawn by RpgInterior:draw — a glass cube round the planet's, turning
-- with it), its corners this round (kept small enough to clear the face's).
local SHELL_PAD = 20
local SHELL_CORNER = 12

function RpgPlanet.build()
  local x, y = Layout.pos("rpg")
  local half = RpgInterior.SIZE * RpgInterior.TILE / 2 + SHELL_PAD
  local planet = RoundedRectPlanetoid.new(x, y, half, half, SHELL_CORNER, COLOR)
  planet.isImmovable = true
  planet.isPermanent = true
  planet.isSpawnExclusion = true
  planet.vel.x, planet.vel.y = 0, 0
  planet.rotationAngle = 0
  planet.rotationSpeed = 0
  -- (Never drawn: the interior hides it under the glass. See RpgInterior:hidesPlanet.)
  planet.bodyCanvasScale = 1
  planet.interior = RpgInterior.new(planet)
  table.insert(state.planetoids, planet)
  state.rpgPlanet = planet
  return planet
end

-- The entry beam on the planet's top, shown only while he's outside (as
-- the maze planet's is: see MazePlanet.addEntryBeam).
function RpgPlanet.addEntryBeam(planet)
  local beamX = planet.pos.x - planet.halfWidth * 0.4
  local beamY = planet.pos.y - planet.halfHeight
  local beam = Beam.new(beamX, beamY, -math.pi / 2, BEAM_COLOR)
  beam.destination = {
    pos = planet.interior:getPortalPosition(),
    angle = -math.pi / 2,
    onArrive = function(player)
      planet.interior:onEnter(player)
    end,
  }
  beam.showWhen = function()
    return not (state.player and state.player.inInterior == planet.interior)
  end
  table.insert(state.beams, beam)
  planet.interior.exitPosition = { x = beamX + planet.halfWidth * 0.3 }
end

return RpgPlanet
