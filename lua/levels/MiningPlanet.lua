-- lua/levels/MiningPlanet.lua
--
-- A ball of cyan glass (see lua/world/CrystalPlanet.lua) that turns,
-- drifts and can be ground-pounded along, with the mining prisms (see
-- lua/world/Prism.lua) growing out of it in clusters. Twice the radius
-- of the biggest planetoid the field generates (70 — see WorldGen.lua's
-- createPlanetoidsInCell). It STARTS where lua/levels/MapLayout.lua
-- says (below the belt-edge landing planet, clear of the belt).

local state = require("lua.state")
local CrystalPlanet = require("lua.world.CrystalPlanet")
local Prism = require("lua.world.Prism")
local Layout = require("lua.levels.Layout")

local MiningPlanet = {}

local MINING_PLANET_RADIUS = 140
local MINING_PLANET_PRISM_CLUSTERS = 5

function MiningPlanet.build()
  local x, y = Layout.pos("mining")
  local miningPlanet = CrystalPlanet.new(x, y, MINING_PLANET_RADIUS)
  table.insert(state.planetoids, miningPlanet)
  state.miningPlanet = miningPlanet
  state.prisms = Prism.scatterClusters(miningPlanet, MINING_PLANET_PRISM_CLUSTERS)
end

return MiningPlanet
