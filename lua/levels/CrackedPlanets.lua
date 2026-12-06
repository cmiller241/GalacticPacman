-- lua/levels/CrackedPlanets.lua
--
-- The two planets built from lua/world/CrackedPlanetoid.lua:
--   * the cracked planet: rings of dirt clods round a cracked core, which
--     fireballs blow out (caves and all).
--   * the Tiled planet: the Tiled map tiled/Level2.lua wrapped round a
--     planet (see CrackedPlanetoid.fromTiledMap), with a tunnel through
--     it. Its size comes from the map.
-- Each where lua/levels/MapLayout.lua says.

local state = require("lua.state")
local CrackedPlanetoid = require("lua.world.CrackedPlanetoid")
local Ooomba = require("lua.entities.Ooomba")
local Layout = require("lua.levels.Layout")

local CrackedPlanets = {}

local CRACKED_PLANET_CORE_RADIUS = 320
local CRACKED_PLANET_BRICK_LAYERS = 14 -- 32 units each, so 768 to the outside

function CrackedPlanets.buildCracked()
  local x, y = Layout.pos("cracked")
  local cracked = CrackedPlanetoid.new(x, y,
    CRACKED_PLANET_CORE_RADIUS, CRACKED_PLANET_BRICK_LAYERS, { 0.52, 0.36, 0.24, 1 })
  table.insert(state.planetoids, cracked)
  state.crackedPlanet = cracked
end

function CrackedPlanets.buildTiled()
  local map = require("tiled.Level2")
  local x, y = Layout.pos("tiled")
  local tiledPlanet = CrackedPlanetoid.fromTiledMap(x, y, map, { 0.45, 0.32, 0.2, 1 })
  table.insert(state.planetoids, tiledPlanet)
  state.tiledPlanet = tiledPlanet
end

-- Ooombas placed on the Tiled planet's own map (tiled/Level2's object
-- layer — see CrackedPlanetoid.fromTiledMap's objectSpawns): each set
-- down on the ground under where it was placed, patrolling it round the
-- planet (see Ooomba.newOnCrackedPlanet). Must run after
-- DomeInterior.build, which starts state.ooombas afresh.
function CrackedPlanets.addTiledPlanetOoombas()
  if not state.tiledPlanet then return end
  state.ooombas = state.ooombas or {}
  for _, spawn in ipairs(state.tiledPlanet.objectSpawns or {}) do
    if spawn.class == "Ooomba" then
      local direction = (math.random() < 0.5) and -1 or 1
      local o = Ooomba.newOnCrackedPlanet(state.tiledPlanet, spawn.lx, spawn.ly, { direction = direction })
      if o then table.insert(state.ooombas, o) end
    end
  end
end

return CrackedPlanets
