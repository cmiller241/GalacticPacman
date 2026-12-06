-- lua/debug/MapExport.lua
--
-- Saves a picture of the whole map so far, as the minimap would show it
-- if its window were big enough to take in everything at once: the sun,
-- the asteroid belt, the special planets and the cannon routes (see
-- lua/ui/MiniMap.lua, whose own drawing this uses). The player isn't on
-- it.
--
-- Run the game with --export-map to make it (main.lua calls MapExport.run
-- once the world's built, then quits):
--
--   lovec . --export-map
--
-- It's saved to img/guides/world_map.png in the project folder.

local state = require("lua.state")
local MiniMap = require("lua.ui.MiniMap")
local worldGen = require("lua.setup.WorldGen")

local MapExport = {}

-- The in-game minimap's width at 1920 wide (MiniMap.sizeFraction of the
-- screen), for viewCells cells: the picture keeps the same pixels per
-- world unit, so dots and lines look the size they do in game.
local INGAME_SIZE = math.floor(1920 * 0.20)
-- Then everything's scaled up this much, for a sharper, bigger picture.
local SCALE = 4
-- Space left round everything, in cells.
local MARGIN_CELLS = 1

-- The smallest square round everything the minimap draws, plus the
-- margin: its middle and its width, in world units.
local function bounds(map)
  local cellSize = worldGen.CELL_SIZE
  local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
  local function add(x, y, r)
    r = r or 0
    minX, minY = math.min(minX, x - r), math.min(minY, y - r)
    maxX, maxY = math.max(maxX, x + r), math.max(maxY, y + r)
  end
  local sunX, sunY = worldGen.sunPos()
  add(sunX, sunY, worldGen.BELT_OUTER_CELLS * cellSize)
  for _, planet in ipairs(map:getSpecialPlanets()) do
    if planet.pos then add(planet.pos.x, planet.pos.y) end
  end
  for _, cannon in ipairs(state.cannons or {}) do
    if cannon.planet then add(cannon.planet.pos.x, cannon.planet.pos.y) end
    for _, p in ipairs(cannon.points or {}) do add(p[1], p[2]) end
  end
  local margin = MARGIN_CELLS * cellSize
  local span = math.max(maxX - minX, maxY - minY) + 2 * margin
  return (minX + maxX) / 2, (minY + maxY) / 2, span
end

-- Draws the picture and saves it to `path` (a full path on disk).
function MapExport.run(path)
  local map = MiniMap.new()
  map:ensureBeltDots()
  local cx, cy, span = bounds(map)
  map.viewSpan = span
  map.viewX, map.viewY = cx - span / 2, cy - span / 2
  map.size = math.floor(INGAME_SIZE * span / (worldGen.CELL_SIZE * map.viewCells))

  local pixels = map.size * SCALE
  local canvas = love.graphics.newCanvas(pixels, pixels, { msaa = 8 })
  love.graphics.push("all")
  love.graphics.setCanvas(canvas)
  -- (Space behind it: the minimap's own background is see-through.)
  love.graphics.clear(0, 0, 0, 1)
  love.graphics.scale(SCALE)
  map:drawWorld(0, 0, { clip = false, showPlayer = false })
  love.graphics.pop()

  local data = canvas:newImageData():encode("png")
  local file = assert(io.open(path, "wb"))
  file:write(data:getString())
  file:close()
  print(("Map saved to %s (%d x %d px, %.1f cells across)")
    :format(path, pixels, pixels, span / worldGen.CELL_SIZE))
end

return MapExport
