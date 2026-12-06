-- lua/levels/Layout.lua
--
-- Reads lua/levels/MapLayout.lua (written by tools/map-editor.html):
-- where each landmark goes, and the expressway's route. Positions there
-- are from the sun; Layout.pos turns them into world coordinates.
--
-- Layout.reload is called at the start of every World.build, so a layout
-- saved from the editor shows up on EXIT TO TITLE, no restart needed.

local state = require("lua.state")
local worldGen = require("lua.setup.WorldGen")

local Layout = {}

local MODULE = "lua.levels.MapLayout"
local data

function Layout.reload()
  package.loaded[MODULE] = nil
  data = require(MODULE)
  return data
end

function Layout.data()
  return data or Layout.reload()
end

-- Landmark `id`'s centre, in world coordinates.
function Layout.pos(id)
  local l = Layout.data().landmarks[id]
  if not l then
    error("lua/levels/MapLayout.lua has no landmark '" .. tostring(id) .. "' — add it there (or with tools/map-editor.html)")
  end
  local sx, sy = worldGen.sunPos()
  return sx + l.x, sy + l.y
end

-- A point given from the sun ({ x, y }), in world coordinates.
function Layout.toWorld(p)
  local sx, sy = worldGen.sunPos()
  return sx + p.x, sy + p.y
end

-- The state field each landmark's planet is kept in (for the
-- expressway's exits, which name their landmark by its layout id).
Layout.STATE_KEYS = {
  dome = "skyDomePlanet",
  pinball = "pinballPlanet",
  water = "waterPlanet",
  water2 = "waterPlanet2",
  fisherman = "roundedRectPlanet",
  cracked = "crackedPlanet",
  tiled = "tiledPlanet",
  beltLanding = "beltLandingPlanet",
  mining = "miningPlanet",
  maze = "mazePlanet",
  tetris = "tetrisPlanet",
  zuma = "zumaPlanet",
  rpg = "rpgPlanet",
  spaceship = "spaceship",
}

function Layout.planet(id)
  local key = Layout.STATE_KEYS[id]
  return key and state[key] or nil
end

return Layout
