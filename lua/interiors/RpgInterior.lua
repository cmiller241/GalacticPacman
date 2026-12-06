-- lua/interiors/RpgInterior.lua
--
-- The world inside the RPG planet (see lua/levels/RpgPlanet.lua): a
-- little top-down RPG overworld on the six faces of a cube, one face
-- showing at a time, joined exactly like the maze planet's
-- (lua/interiors/MazeInterior.lua): roll off one face and the cube turns
-- over to the face on that side, turned the way it would be on a real
-- cube. The faces are a village (front, where he starts), a desert
-- (right), old ruins over lava (back), a forest (left), snowy peaks round
-- a frozen lake (top) and islands in a lake (bottom).
--
-- He's a ball here too, but rolls freely, not tile by tile: the arrows
-- (or the left stick) push him any of eight ways, and the ground decides
-- how he goes (sand and snow slow him, ice hardly holds him at all).
-- Anything solid (trees, rocks, walls, water, lava) stops him, and he
-- slides along it.
--
-- Signs can be read and chests opened (the interact button, beside
-- them), in the textbox (lua/ui/Conversation.lua). The magic circle in
-- the village beams him back out onto the planet's top.
--
-- The tiles are 32x32 pixel art (img/rpg/tiles.png, and three-tile
-- houses in img/rpg/houses.png, all painted by tools/gen-rpg-tiles.mjs),
-- drawn at TILE world units, crisp.
--
-- Up is always north: when a face turns, where everything is on it turns
-- with it, but every tile is still drawn the right way up (so the light
-- and shadows always fall the same way, and nothing's ever upside down).
-- The few things that point a way are put together for how they sit on
-- screen: bridges run the way they cross, fences join up with their
-- neighbors, shore foam lines whichever side the land is. A house is a
-- little voxel model drawn four ways round (tools/rpg-voxel-houses.mjs):
-- the one for whichever way its door now faces, so it turns with the
-- face, chimney and all, but its walls still stand up the screen.
--
-- Each face's layout is written out the right way up as it sits in this
-- net (up is up on the front, left and right faces):
--
--          top
--   left  front  right  back
--         bottom
--
-- Every face's edges are solid except a gap three tiles wide in the
-- middle of each one: the gaps meet whichever way a face has turned, and
-- he crosses the edge just where he left it.
--
-- The planet never moves or turns: everything here is plain world space,
-- centered on the planet.

local state = require("lua.state")
local Vector2 = require("lua.vector2")
local InteractPrompt = require("lua.ui.InteractPrompt")
local GlassShield = require("lua.effects.GlassShield")
local Conversation = require("lua.ui.Conversation")

local RpgInterior = {}
RpgInterior.__index = RpgInterior
-- (The gamepad stick's up/down roll him too while he's in here: see
-- GamePadInput.lua.)
RpgInterior.fourWayInput = true

----------------------------------------------------------------------
-- The tiles
----------------------------------------------------------------------
--
-- By layout character: the tile it draws (its index in the atlas, from
-- 0: see tools/gen-rpg-tiles.mjs), whether he can roll through it, and
-- how the ground takes him (speed: a share of his top speed; ice: hardly
-- any grip).
local TERRAIN = {
  ["."] = { tile = 0 },                           -- grass
  [","] = { tile = 1 },                           -- flowers
  g     = { tile = 2, speed = 0.85 },             -- tall grass
  ["="] = { tile = 3 },                           -- dirt path
  S     = { tile = 3 },                           -- (the start: a path)
  [":"] = { tile = 4, speed = 0.65 },             -- sand
  ["*"] = { tile = 5, speed = 0.85 },             -- snow
  _     = { tile = 6 },                           -- flagstones
  i     = { tile = 7, ice = true },               -- ice
  ["~"] = { tile = 8, anim = 2, solid = true, water = true }, -- water
  L     = { tile = 10, anim = 2, solid = true },  -- lava
  b     = { tile = 12, bridge = true },           -- bridge (up and down)
  h     = { tile = 13, bridge = true },           -- bridge (across)
  E     = { tile = 14 },                          -- the magic circle (the way out)
  ["#"] = { tile = 15, solid = true },            -- ruined wall
  T     = { tile = 16, solid = true },            -- tree
  P     = { tile = 17, solid = true },            -- snowy fir
  R     = { tile = 18, solid = true },            -- rock (on grass)
  r     = { tile = 19, solid = true },            -- rock (on sand)
  C     = { tile = 20, solid = true },            -- cactus
  Y     = { tile = 21, solid = true },            -- palm
  H     = { tile = 0, solid = true, house = true }, -- a house (3x3 of these: see findHouses)
  f     = { tile = 0, solid = true, fence = true }, -- fence (joined up on screen: see buildBatches)
  ["$"] = { tile = 27, solid = true, chest = true }, -- chest
  ["!"] = { tile = 28, solid = true, sign = true },  -- sign
  W     = { tile = 29, solid = true },            -- well
  K     = { tile = 30, solid = true },            -- rock (in snow)
}
local FENCE_POST = 22
local FENCE_RAILS = { n = 23, s = 24, w = 25, e = 26 }
local SHORE_TILES = { n = 31, s = 32, w = 33, e = 34 }
local OPEN_CHEST_TILE = 35
-- A house's doorstep, by which side of it the house is.
local DOORSTEPS = { n = 36, s = 37, w = 38, e = 39 }
local SIDES = { n = { 0, -1 }, s = { 0, 1 }, w = { -1, 0 }, e = { 1, 0 } }
local function sideOf(dx, dy)
  if dx == 0 then return dy < 0 and "n" or "s" end
  return dx < 0 and "w" or "e"
end
-- Houses (img/rpg/houses.png): a row per roof (HOUSE_ROOFS), a column per
-- way its door faces (HOUSE_SIDES); each picture three tiles wide, its
-- bottom three tiles square its footprint, the rest above the walls and
-- roof rising over what's behind it.
local HOUSES_PATH = "img/rpg/houses.png"
local HOUSE_SIDES = { s = 0, e = 1, n = 2, w = 3 }
local HOUSE_TILES = 3
local HOUSE_ROOFS = { red = 1, slate = 2, thatch = 3 }
local ATLAS_COLS, SRC = 8, 32 -- tiles per atlas row; pixels per tile
local TILESET_PATH = "img/rpg/tiles.png"

----------------------------------------------------------------------
-- The faces
----------------------------------------------------------------------
--
-- n is the face's outward direction, r and d which ways its layout's right
-- and down point (x right, y down, z toward you, looking at the front),
-- as in MazeInterior.lua. signs: what each sign says, by "col,row" (the
-- face's own, from 1). roofs: each house's roof (see HOUSE_ROOFS), in the
-- order they come reading the layout.
local FACES = {
  front = { n = { 0, 0, 1 }, r = { 1, 0, 0 }, d = { 0, 1, 0 }, layout = {
    "TTTTTT===TTTTTT",
    "T.HHH..=..HHH.T",
    "T.HHH..=..HHH.T",
    "T.HHH..=..HHH.T",
    "T,.=========.,T",
    "T..W..,=,..R..T",
    "=..!...=...E..=",
    "=======S=======",
    "=......=.....,=",
    "T.ffff.=.ffff.T",
    "T.f,,f.=.f,,f.T",
    "T.ffff.=.ffff.T",
    "T,.g...=...g.,T",
    "TT.R..===..R.TT",
    "TTTTTT===TTTTTT",
  }, roofs = { "red", "slate" }, signs = {
    ["4,7"] = {
      "Welcome to CUBETON, the village on the cube!",
      "Roll off any edge and the whole world turns over under you. Six lands, one little planet.",
      "To leave, roll onto the magic circle just east of here.",
    },
  } },
  right = { n = { 1, 0, 0 }, r = { 0, 0, -1 }, d = { 0, 1, 0 }, layout = {
    "rrrrrr:::rrrrrr",
    "r::C:::::::C::r",
    "r:::::r::::::Cr",
    "rC::::::::r:::r",
    "r:::Y~~~Y:::::r",
    "r:::~~~~~:::C:r",
    "::::~~~~~::::::",
    "::::Y~~~Y::::::",
    ":::::::::::r:::",
    "rC:::::::::::Cr",
    "r:::r:::C:::::r",
    "r::::::::::r::r",
    "r:C:::Y:::::::r",
    "rr::::::::::C:r",
    "rrrrrr:::rrrrrr",
  } },
  back = { n = { 0, 0, -1 }, r = { -1, 0, 0 }, d = { 0, 1, 0 }, layout = {
    "######___######",
    "#_____________#",
    "#_###_____###_#",
    "#_#$_______$#_#",
    "#_#_________#_#",
    "#____LLLLL____#",
    "_____L___L_____",
    "_____L_$_L_____",
    "_____L___L_____",
    "#____LL_LL____#",
    "#_#_________#_#",
    "#_#$_______$#_#",
    "#_###_____###_#",
    "#_____________#",
    "######___######",
  } },
  left = { n = { -1, 0, 0 }, r = { 0, 0, 1 }, d = { 0, 1, 0 }, layout = {
    "TTTTTT...TTTTTT",
    "TTT.T..=..TgTTT",
    "TT..g..=...gTTT",
    "T.T...==..T..TT",
    "TT..~~~b~~..T.T",
    "T..~~~~b~~~...T",
    "...~~~~b~~~~...",
    "....g!==....g..",
    "..HHH.=..T.....",
    "T.HHH==.TTT.T.T",
    "TTHHH.=..,..TTT",
    "T.T.g.=.g..T.TT",
    "TTT...=...TTTTT",
    "TTTT..=..TT.TTT",
    "TTTTTT.=.TTTTTT",
  }, roofs = { "thatch" }, signs = {
    ["6,8"] = {
      "THE WHISPERING WOODS",
      "East: back to Cubeton. Somewhere over the edge: ruins, they say, with treasure in them.",
    },
  } },
  top = { n = { 0, -1, 0 }, r = { 1, 0, 0 }, d = { 0, 0, 1 }, layout = {
    "PPPPPP***PPPPPP",
    "P**P*******P**P",
    "P*****iii**K**P",
    "P*P**iiiii**P*P",
    "P***iiiiiii***P",
    "P*K*iiiiiii*K*P",
    "****iiiiiii****",
    "***iiiiiiiii***",
    "****iiiiiii****",
    "P*K*iiiiiii*K*P",
    "P***iiiiiii***P",
    "P*P**iiiii**P*P",
    "P**K**iii*****P",
    "P**P*******P**P",
    "PPPPPP***PPPPPP",
  } },
  bottom = { n = { 0, 1, 0 }, r = { 1, 0, 0 }, d = { 0, 0, -1 }, layout = {
    "~~~~~~:::~~~~~~",
    "~~:::~:b:~:::~~",
    "~:::Y:~b~:Y:::~",
    "~::::~~b~~::::~",
    "~~:::~~b~~:::~~",
    "~~~~~::b::~~~~~",
    "::~~:,...,:~~::",
    "::hh:..T..:hh::",
    "::~~:,...,:~~::",
    "~~~~~::b::~~~~~",
    "~~:::~~b~~:::~~",
    "~::::~~b~~::::~",
    "~:::Y:~b~:Y:::~",
    "~~:::~:b:~:::~~",
    "~~~~~~:::~~~~~~",
  } },
}
local FACE_NAMES = { "front", "right", "back", "left", "top", "bottom" }

-- What's in the chests (score, and what the textbox says).
local CHEST_POINTS = 250
local CHEST_TEXT = "You found 250 gold coins!"

----------------------------------------------------------------------
-- Tunables
----------------------------------------------------------------------

-- Tiles across a face, and world units per tile (a 32-pixel tile at 2x).
-- The ball is about 48 across, so a gap one tile wide is a squeeze.
RpgInterior.SIZE = 15
RpgInterior.TILE = 64
local N, TILE = RpgInterior.SIZE, RpgInterior.TILE
local MID = (N + 1) / 2         -- the middle tile (where the edge gaps are centered)
local GAP = 1                   -- the edge gaps reach this many tiles either side of MID
local FACE_WIDTH = N * TILE
local HALF = FACE_WIDTH / 2

-- Rolling (world units, and per baseline 60fps tick).
local MAX_SPEED = 5.0           -- top speed on firm ground
local ACCEL = 0.55              -- push per tick from the arrows
local DRAG = 0.82               -- speed kept per tick with no arrow held
local ICE_ACCEL = 0.09
local ICE_DRAG = 0.992
local ICE_MAX_SPEED = 7.5
local WALL_BOUNCE = 0.15        -- how much of his speed into a wall comes back out
-- How far in from the edge he comes onto the next face (past his own radius).
local ENTER_INSET = 6

-- The cube turning over (see MazeInterior.lua: the same turn).
local SCROLL_TICKS = 42
local TURN_SHADE = 0.8
local TURN_VIEW_DISTANCE = 3
local TURN_STRIPS = 24
local TURN_GLASS_SHEEN = 0.8 -- the glass's sheen at the middle of a turn, even inside
local TURN_EDGE_LIGHT = 0.5
local EYE = TURN_VIEW_DISTANCE * FACE_WIDTH
local COLOR_EDGE_LIGHT = { 1.0, 0.95, 0.75 }

-- How near (from his middle to a sign's or chest's) counts as beside it.
local REACH = TILE * 1.05
-- How near the magic circle's middle counts as standing on it.
local EXIT_REACH = TILE * 0.45
local COLOR_EXIT = { 0.80, 0.45, 1.00 } -- the transporter shimmer's, leaving
local PROMPT_GAP = 30
local POPUP_TICKS = 50
-- Room left round the face when the camera frames it (world units).
local CAMERA_MARGIN = 40

local DIRECTIONS = {
  { key = "ArrowUp", dx = 0, dy = -1 },
  { key = "ArrowDown", dx = 0, dy = 1 },
  { key = "ArrowLeft", dx = -1, dy = 0 },
  { key = "ArrowRight", dx = 1, dy = 0 },
}

local function dot3(a, b) return a[1] * b[1] + a[2] * b[2] + a[3] * b[3] end
local function neg3(a) return { -a[1], -a[2], -a[3] } end

-- How a face (its own right r and down d) is turned on screen, when the
-- screen's right and down point `right` and `down` on the cube (see
-- MazeInterior.lua's turning).
local function turning(face, right, down)
  return {
    xx = dot3(face.r, right), xy = dot3(face.d, right),
    yx = dot3(face.r, down), yy = dot3(face.d, down),
  }
end

-- The cube mid-turn (see MazeInterior.lua's turnedPoint).
-- (h: the half width of the cube turning: HALF for the planet's, a
-- little more for the glass cube round it.)
local function turnedPoint(a, c, s, leaving, h)
  h = h or HALF
  local x, z
  if leaving then
    x, z = a * c - h * s, a * s + h * c
  else
    x, z = h * c + a * s, h * s - a * c
  end
  local k = (EYE - HALF) / (EYE - z)
  return x * k, k
end

----------------------------------------------------------------------
-- Building
----------------------------------------------------------------------

local function inEdgeGap(i) return math.abs(i - MID) <= GAP end

-- A layout that isn't N x N, has an unknown character, or has its edges
-- open anywhere but the middle gaps (or shut in them) would break the
-- cube: caught here, by name.
local function checkLayout(name, layout)
  assert(#layout == N, ("RpgInterior: face %s has %d rows, not %d"):format(name, #layout, N))
  for row, line in ipairs(layout) do
    assert(#line == N, ("RpgInterior: face %s row %d is %d long, not %d"):format(name, row, #line, N))
    for col = 1, N do
      local ch = line:sub(col, col)
      local terrain = TERRAIN[ch]
      assert(terrain, ("RpgInterior: face %s (%d, %d): unknown tile %q"):format(name, col, row, ch))
      local onEdge = row == 1 or row == N or col == 1 or col == N
      local corner = (row == 1 or row == N) and (col == 1 or col == N)
      if onEdge then
        local gap = not corner and inEdgeGap((row == 1 or row == N) and col or row)
        assert(gap == not terrain.solid,
          ("RpgInterior: face %s (%d, %d) must be %s"):format(name, col, row, gap and "open (an edge gap)" or "solid"))
      end
    end
  end
end

-- View tile (col, row) -> the face's own tile, for a face turned as m
-- says (see turning). (RpgInterior:faceTile is this for the face showing.)
local function toFace(m, col, row)
  local u, v = col - MID, row - MID
  return MID + m.xx * u + m.yx * v, MID + m.xy * u + m.yy * v
end

-- The other way: the face's own (fc, fr) -> where it is in view. (m is a
-- rotation, so its inverse is its transpose.) Works for fractional tiles
-- too (a house's middle).
local function toView(m, fc, fr)
  local u, v = fc - MID, fr - MID
  return MID + m.xx * u + m.xy * v, MID + m.yx * u + m.yy * v
end

-- A face's houses: every 3x3 block of H, in reading order, each with its
-- roof (the face's roofs list) and the side its doorstep is on (the first
-- of south, east, west, north whose middle neighbor is a path), all in
-- the face's own frame.
local function findHouses(name, face, roofs)
  local houses, taken = {}, {}
  for row = 1, N do
    for col = 1, N do
      if face.chars[row][col] == "H" and not taken[row * 100 + col] then
        for r = row, row + HOUSE_TILES - 1 do
          for c = col, col + HOUSE_TILES - 1 do
            assert(face.chars[r] and face.chars[r][c] == "H",
              ("RpgInterior: face %s: the house at (%d, %d) isn't %dx%d"):format(name, col, row, HOUSE_TILES, HOUSE_TILES))
            taken[r * 100 + c] = true
          end
        end
        local mid = (HOUSE_TILES - 1) / 2
        local house = { midCol = col + mid, midRow = row + mid }
        house.roof = HOUSE_ROOFS[roofs[#houses + 1] or "red"]
        for _, side in ipairs({ "s", "e", "w", "n" }) do
          local d = SIDES[side]
          local c, r = house.midCol + d[1] * (mid + 1), house.midRow + d[2] * (mid + 1)
          local ch = face.chars[r] and face.chars[r][c]
          if ch == "=" or ch == "S" then house.door = side; break end
        end
        houses[#houses + 1] = house
      end
    end
  end
  return houses
end

function RpgInterior.new(planetoid)
  local self = setmetatable({}, RpgInterior)
  self.planetoid = planetoid
  self.tileset = love.graphics.newImage(TILESET_PATH)
  self.tileset:setFilter("nearest", "nearest")
  self.quads = {}
  local tw, th = self.tileset:getDimensions()
  for i = 0, (tw / SRC) * (th / SRC) - 1 do
    self.quads[i] = love.graphics.newQuad((i % ATLAS_COLS) * SRC, math.floor(i / ATLAS_COLS) * SRC, SRC, SRC, tw, th)
  end
  self.houseImage = love.graphics.newImage(HOUSES_PATH)
  self.houseImage:setFilter("nearest", "nearest")
  self.houseQuads = {}
  local hw, hh = self.houseImage:getDimensions()
  local size, rows = HOUSE_TILES * SRC, 0
  for _ in pairs(HOUSE_ROOFS) do rows = rows + 1 end
  local tall = hh / rows
  self.houseRoom = tall - size -- (pixels above the footprint)
  for roof = 1, rows do
    self.houseQuads[roof] = {}
    for side, col in pairs(HOUSE_SIDES) do
      self.houseQuads[roof][side] = love.graphics.newQuad(col * size, (roof - 1) * tall, size, tall, hw, hh)
    end
  end

  self.faces = {}
  for _, name in ipairs(FACE_NAMES) do
    local def = FACES[name]
    checkLayout(name, def.layout)
    local face = { name = name, n = def.n, r = def.r, d = def.d, chars = {}, signs = def.signs or {}, opened = {},
      batches = {} }
    for row = 1, N do
      face.chars[row] = {}
      for col = 1, N do
        local ch = def.layout[row]:sub(col, col)
        face.chars[row][col] = ch
        if ch == "S" then self.startFace, self.startCol, self.startRow = name, col, row end
        if ch == "E" then self.exitFace, self.exitCol, self.exitRow = name, col, row end
      end
    end
    face.houses = findHouses(name, face, def.roofs or {})
    self.faces[name] = face
  end
  assert(self.startFace == "front", "RpgInterior: the start (S) must be on the front face")
  self.popups = {}
  self.dialogueActive = false
  self:resetView()
  return self
end

-- The terrain at the face's own tile (col, row).
local function terrainAt(face, col, row)
  return TERRAIN[face.chars[row][col]]
end

-- A face's tiles as sprite batches, as it's shown turned as m says, every
-- tile the right way up (in tileset pixels, the face's top-left at 0, 0:
-- drawn scaled up TILE / SRC): one of everything that holds still, and
-- one for each frame of the water and lava (with the shore foam on top).
-- Built the first time the face is shown each way round, and kept
-- (forgotten when a chest on it is opened).
function RpgInterior:faceBatches(face, m)
  local key = m.xx .. m.xy .. m.yx .. m.yy
  if face.batches[key] then return face.batches[key] end
  local still = love.graphics.newSpriteBatch(self.tileset, N * N * 5, "static")
  local frames = { love.graphics.newSpriteBatch(self.tileset, N * N * 5, "static"),
    love.graphics.newSpriteBatch(self.tileset, N * N * 5, "static") }
  -- The terrain at a view tile (nil off the face).
  local function at(col, row)
    if col < 1 or col > N or row < 1 or row > N then return nil end
    return terrainAt(face, toFace(m, col, row))
  end
  -- (Does the face's own down still run up and down the screen?)
  local downIsDown = m.yy ~= 0
  for row = 1, N do
    for col = 1, N do
      local t = at(col, row)
      local x, y = (col - 1) * SRC, (row - 1) * SRC
      if t.anim then
        for f = 1, 2 do frames[f]:add(self.quads[t.tile + f - 1], x, y) end
        if t.water then
          for side, d in pairs(SIDES) do
            -- (Off the face: no foam along the cube's edges.)
            local nb = at(col + d[1], row + d[2])
            if nb and not (nb.water or nb.bridge) then
              for f = 1, 2 do frames[f]:add(self.quads[SHORE_TILES[side]], x, y) end
            end
          end
        end
      elseif t.bridge then
        -- Planks across the way it crosses, on screen.
        local vertical = (t.tile == TERRAIN.b.tile) == downIsDown
        still:add(self.quads[vertical and TERRAIN.b.tile or TERRAIN.h.tile], x, y)
      elseif t.fence then
        -- Grass, rails toward every fence beside it on screen, a post.
        still:add(self.quads[t.tile], x, y)
        for side, d in pairs(SIDES) do
          local nb = at(col + d[1], row + d[2])
          if nb and nb.fence then still:add(self.quads[FENCE_RAILS[side]], x, y) end
        end
        still:add(self.quads[FENCE_POST], x, y)
      else
        local tile = t.tile
        if t.chest then
          local fc, fr = toFace(m, col, row)
          if face.opened[fc .. "," .. fr] then tile = OPEN_CHEST_TILE end
        end
        still:add(self.quads[tile], x, y)
      end
    end
  end
  face.batches[key] = { still = still, frames = frames }
  return face.batches[key]
end

----------------------------------------------------------------------
-- The view: which face is showing, turned which way (as in
-- MazeInterior.lua: VIEW tiles are as the face is shown, right way up on
-- screen; faceTile converts to the face's own)
----------------------------------------------------------------------

function RpgInterior:resetView()
  self:setView(self.startFace, { 1, 0, 0 }, { 0, 1, 0 })
end

function RpgInterior:setView(faceName, right, down)
  self.face = self.faces[faceName]
  self.viewRight, self.viewDown = right, down
  self.m = turning(self.face, right, down)
end

function RpgInterior:faceTile(col, row)
  return toFace(self.m, col, row)
end

-- The terrain at view tile (col, row). Off the face: straight out of an
-- edge tile, the same as that tile (so the gaps lead on out, and the
-- solid edges go on being solid); off a corner, solid.
local SOLID = { solid = true }
function RpgInterior:terrainView(col, row)
  local outCol, outRow = col < 1 or col > N, row < 1 or row > N
  if outCol and outRow then return SOLID end
  col, row = math.max(1, math.min(N, col)), math.max(1, math.min(N, row))
  local fc, fr = self:faceTile(col, row)
  return terrainAt(self.face, fc, fr)
end

-- World position -> the view tile it's in.
function RpgInterior:viewTileAt(x, y)
  local p = self.planetoid
  return math.floor((x - p.pos.x + HALF) / TILE) + 1, math.floor((y - p.pos.y + HALF) / TILE) + 1
end

-- The middle of view tile (col, row), in world space.
function RpgInterior:tileCenter(col, row)
  local p = self.planetoid
  return p.pos.x + (col - MID) * TILE, p.pos.y + (row - MID) * TILE
end

----------------------------------------------------------------------
-- Going in and out
----------------------------------------------------------------------

function RpgInterior:getPortalPosition()
  return Vector2.new(self:tileCenter(self.startCol, self.startRow))
end

function RpgInterior:onEnter(player)
  player:forceBallMode()
  player.inInterior = self
  player.onSurface = false
  player.currentPlanet, player.lastInfluencePlanet = nil, nil
  player.vel.x, player.vel.y = 0, 0
  self:resetView()
  self.scroll = nil
  self.talk, self.dialogueActive = nil, false
  self.vx, self.vy = 0, 0
  player.pos.x, player.pos.y = self:tileCenter(self.startCol, self.startRow)
  player.prevPos = player.pos:clone()
end

-- Where leaving puts him: on top of the planet, beside the entry beam
-- (self.exitPosition, set by RpgPlanet.lua), or at the top-middle.
function RpgInterior:outsideSpot()
  local p = self.planetoid
  return self.exitPosition and self.exitPosition.x or p.pos.x, p.pos.y - p.halfHeight
end

function RpgInterior:arriveOutside(player)
  player.inInterior = nil
  player:forceStandMode()
  player.vel.x, player.vel.y = 0, 0
  local x, topY = self:outsideSpot()
  player.pos.x, player.pos.y = x, topY - player.radius - 2
  player.prevPos = player.pos:clone()
  self.scroll, self.talk, self.dialogueActive = nil, nil, false
  self:resetView()
end

-- What's beside him that the interact button would use: "exit", or a
-- sign or unopened chest ({ kind, col, row, x, y } in the face's own
-- tiles and world space), or nil.
function RpgInterior:nearby(player)
  if self.scroll then return nil end
  local col, row = self:viewTileAt(player.pos.x, player.pos.y)
  if col >= 1 and col <= N and row >= 1 and row <= N then
    local fc, fr = self:faceTile(col, row)
    if self.face.name == self.exitFace and fc == self.exitCol and fr == self.exitRow then
      local cx, cy = self:tileCenter(col, row)
      if math.abs(player.pos.x - cx) + math.abs(player.pos.y - cy) <= EXIT_REACH * 1.4 then
        return { kind = "exit", x = cx, y = cy }
      end
    end
  end
  local best, bestD = nil, REACH
  for r = row - 1, row + 1 do
    for c = col - 1, col + 1 do
      if c >= 1 and c <= N and r >= 1 and r <= N then
        local fc, fr = self:faceTile(c, r)
        local t = terrainAt(self.face, fc, fr)
        local key = fc .. "," .. fr
        if (t.sign and self.face.signs[key]) or (t.chest and not self.face.opened[key]) then
          local cx, cy = self:tileCenter(c, r)
          local d = math.sqrt((player.pos.x - cx) ^ 2 + (player.pos.y - cy) ^ 2)
          if d < bestD then
            best, bestD = { kind = t.sign and "sign" or "chest", key = key, x = cx, y = cy }, d
          end
        end
      end
    end
  end
  return best
end

-- The interact button (see WorldObjects.interact): on through the
-- textbox if it's up, or reads the sign / opens the chest beside him, or
-- beams him out from the magic circle.
function RpgInterior:tryInteract(player)
  if player.isTeleporting or self.scroll then return end
  if self.talk and self.talk:isActive() then
    self.talk:press()
    self.dialogueActive = self.talk:isActive()
    return
  end
  local near = self:nearby(player)
  if not near then return end
  if near.kind == "exit" then
    local x, topY = self:outsideSpot()
    player:startTeleport({ color = COLOR_EXIT }, {
      pos = Vector2.new(x, topY),
      angle = -math.pi / 2,
      color = COLOR_EXIT,
      onArrive = function(p) self:arriveOutside(p) end,
    })
    return
  end
  local beats = {}
  if near.kind == "sign" then
    for _, line in ipairs(self.face.signs[near.key]) do beats[#beats + 1] = { text = line } end
  else
    self.face.opened[near.key] = true
    self.face.batches = {} -- (rebuilt with it open)
    state.score = (state.score or 0) + CHEST_POINTS
    self.popups[#self.popups + 1] = { text = "+" .. CHEST_POINTS, x = near.x, y = near.y, ticks = POPUP_TICKS }
    if state.audioManager and state.audioManager.playEatDot then state.audioManager:playEatDot() end
    beats[1] = { text = CHEST_TEXT }
  end
  self.talk = Conversation.new(beats)
  self.talk:start()
  self.dialogueActive = true
  self.vx, self.vy = 0, 0
end

function RpgInterior:moveChoice(dir)
  if self.talk then self.talk:move(dir) end
end

-- The textbox, with the HUD (see WorldObjects.drawDialogues).
function RpgInterior:drawDialogue()
  if self.talk and self.talk:isActive() then self.talk:draw() end
end

-- (The jump button does nothing in here.)
function RpgInterior:triggerJumpAction() end

function RpgInterior:cameraView(screenW, screenH)
  local p = self.planetoid
  return p.pos.x, p.pos.y, math.min(screenW, screenH) / (FACE_WIDTH + 2 * CAMERA_MARGIN)
end

----------------------------------------------------------------------
-- Rolling
----------------------------------------------------------------------

-- Pushes the ball (center x, y, radius r) out of every solid tile it
-- overlaps, and takes away (most of) its speed into them. Returns the
-- new x, y.
function RpgInterior:collide(x, y, r)
  local p = self.planetoid
  for _ = 1, 3 do
    local col, row = self:viewTileAt(x, y)
    local moved = false
    for tr = row - 1, row + 1 do
      for tc = col - 1, col + 1 do
        if self:terrainView(tc, tr).solid then
          local x0 = p.pos.x - HALF + (tc - 1) * TILE
          local y0 = p.pos.y - HALF + (tr - 1) * TILE
          local nx = math.max(x0, math.min(x, x0 + TILE))
          local ny = math.max(y0, math.min(y, y0 + TILE))
          local dx, dy = x - nx, y - ny
          local d2 = dx * dx + dy * dy
          if d2 < r * r then
            local d = math.sqrt(d2)
            if d < 1e-6 then dx, dy, d = 0, -1, 1 end -- (dead center: straight up)
            dx, dy = dx / d, dy / d
            x, y = x + dx * (r - d), y + dy * (r - d)
            local into = self.vx * dx + self.vy * dy
            if into < 0 then
              self.vx = self.vx - (1 + WALL_BOUNCE) * into * dx
              self.vy = self.vy - (1 + WALL_BOUNCE) * into * dy
            end
            moved = true
          end
        end
      end
    end
    if not moved then break end
  end
  return x, y
end

-- Called every frame he's in here, in place of gravity and collision.
function RpgInterior:updateBall(player, ts)
  self:updatePopups(ts)
  if player.isTeleporting then return end
  if self.scroll then
    self:updateScroll(player, ts)
    return
  end

  local ix, iy = 0, 0
  if not self.dialogueActive then
    for _, d in ipairs(DIRECTIONS) do
      if state.keys[d.key] then ix, iy = ix + d.dx, iy + d.dy end
    end
  end
  local len = math.sqrt(ix * ix + iy * iy)
  if len > 0 then ix, iy = ix / len, iy / len end

  -- The ground under him decides how he rolls.
  local col, row = self:viewTileAt(player.pos.x, player.pos.y)
  local ground = self:terrainView(col, row)
  local accel, drag, maxSpeed = ACCEL, DRAG, MAX_SPEED * (ground.speed or 1)
  if ground.ice then accel, drag, maxSpeed = ICE_ACCEL, ICE_DRAG, ICE_MAX_SPEED end

  if self.dialogueActive then
    self.vx, self.vy = 0, 0
  elseif len > 0 then
    self.vx, self.vy = self.vx + ix * accel * ts, self.vy + iy * accel * ts
    -- (Turning on firm ground: what's not along the way he's pushing dies
    -- off, so he steers crisply.)
    if not ground.ice then
      local along = self.vx * ix + self.vy * iy
      local sx, sy = self.vx - along * ix, self.vy - along * iy
      local keep = drag ^ ts
      self.vx, self.vy = along * ix + sx * keep, along * iy + sy * keep
    end
  else
    local keep = drag ^ ts
    self.vx, self.vy = self.vx * keep, self.vy * keep
  end
  local speed = math.sqrt(self.vx * self.vx + self.vy * self.vy)
  if speed > maxSpeed then
    -- (Eased down, not cut: rolling off ice onto sand slows him over a moment.)
    local target = math.max(maxSpeed, speed * (0.9 ^ ts))
    self.vx, self.vy = self.vx / speed * target, self.vy / speed * target
  elseif speed < 0.02 then
    self.vx, self.vy = 0, 0
  end

  -- Moved in small steps, so he can't pass through a corner.
  local x0, y0 = player.pos.x, player.pos.y
  local dx, dy = self.vx * ts, self.vy * ts
  local steps = math.max(1, math.ceil(math.max(math.abs(dx), math.abs(dy)) / 8))
  local x, y = x0, y0
  for _ = 1, steps do
    x, y = x + self.vx * ts / steps, y + self.vy * ts / steps
    x, y = self:collide(x, y, player.radius)
  end
  player.pos.x, player.pos.y = x, y
  self:rolled(player, x0, y0, ts)

  -- Off an edge (through its gap): the cube turns over to the next face.
  local p = self.planetoid
  local ox, oy = x - p.pos.x, y - p.pos.y
  if ox > HALF then self:startScroll(player, 1, 0)
  elseif ox < -HALF then self:startScroll(player, -1, 0)
  elseif oy > HALF then self:startScroll(player, 0, 1)
  elseif oy < -HALF then self:startScroll(player, 0, -1) end
end

-- After moving him from (x0, y0) this frame: turns the ball as far as he
-- rolled (right and down one way, left and up the other), and sets his
-- velocity. `rolledBy` (optional) is how far he really rolled, when that
-- isn't how far he moved: mid-turn he's carried across the screen far
-- faster than he rolls, and spinning him by that strobes.
function RpgInterior:rolled(player, x0, y0, ts, rolledBy)
  local dx, dy = player.pos.x - x0, player.pos.y - y0
  local dist = rolledBy or math.sqrt(dx * dx + dy * dy)
  local lead = math.abs(dx) >= math.abs(dy) and dx or dy
  -- (Mid-turn the sweep carries him back the other way on screen: the
  -- spin follows the way he's rolling instead.)
  if self.scroll then lead = self.scroll.dirX + self.scroll.dirY end
  local sign = lead >= 0 and 1 or -1
  player.ballRollAngle = (player.ballRollAngle + sign * dist / player.radius) % (2 * math.pi)
  local t = math.max(ts, 1e-6)
  if rolledBy then
    player.vel.x, player.vel.y = self.vx, self.vy
  else
    player.vel.x, player.vel.y = dx / t, dy / t
  end
  player.prevPos = player.pos:clone()
end

-- He's rolled off the face (dirX, dirY the way): which face comes round,
-- and turned which way, is the cube rolling over that edge (see
-- MazeInterior:startScroll).
function RpgInterior:startScroll(player, dirX, dirY)
  local n = self.face.n
  local right, down = self.viewRight, self.viewDown
  local newN
  if dirX == 1 then newN, right = right, neg3(n)
  elseif dirX == -1 then newN, right = neg3(right), n
  elseif dirY == 1 then newN, down = down, neg3(n)
  else newN, down = neg3(down), n end
  local nextName
  for _, name in ipairs(FACE_NAMES) do
    if dot3(self.faces[name].n, newN) > 0.5 then nextName = name end
  end
  local p = self.planetoid
  self.scroll = {
    t = 0,
    dirX = dirX, dirY = dirY,
    fromFace = self.face, fromM = self.m,
    toName = nextName, toRight = right, toDown = down, toM = turning(self.faces[nextName], right, down),
    -- How far along the edge he crossed it (from its middle).
    across = dirX ~= 0 and player.pos.y - p.pos.y or player.pos.x - p.pos.x,
  }
end

function RpgInterior:scrollAmount()
  local t = self.scroll.t
  return t * t * (3 - 2 * t)
end

function RpgInterior:turnCosSin()
  local a = math.pi / 2 * self:scrollAmount()
  return math.cos(a), math.sin(a)
end

-- Mid-turn: he rides the edge between the two faces as it sweeps
-- across, from where he crossed onto the next face just past its edge,
-- where he crossed it (both turned and in perspective).
function RpgInterior:updateScroll(player, ts)
  local s = self.scroll
  s.t = math.min(1, s.t + ts / SCROLL_TICKS)
  local c, sn = self:turnCosSin()
  local r = player.radius
  local fromAlong, fromK = turnedPoint(HALF, c, sn, true)
  local toAlong, toK = turnedPoint(-HALF + r + ENTER_INSET, c, sn, false)
  local f = self:scrollAmount()
  local along = fromAlong + (toAlong - fromAlong) * f
  local across = s.across * (fromK + (toK - fromK) * f)
  local p = self.planetoid
  local x0, y0 = player.pos.x, player.pos.y
  local dir = s.dirX ~= 0 and s.dirX or s.dirY
  if s.dirX ~= 0 then
    player.pos.x, player.pos.y = p.pos.x + dir * along, p.pos.y + across
  else
    player.pos.x, player.pos.y = p.pos.x + across, p.pos.y + dir * along
  end
  -- (Spun only by his own rolling speed, not the sweep: see rolled.)
  self:rolled(player, x0, y0, ts, math.max(1.5, math.sqrt(self.vx * self.vx + self.vy * self.vy)) * ts)
  if s.t >= 1 then
    self:setView(s.toName, s.toRight, s.toDown)
    self.scroll = nil
    player.prevPos = player.pos:clone()
    -- (Still rolling on the way he was going; he'll at least clear the edge.)
    local into = self.vx * s.dirX + self.vy * s.dirY
    if into < 1.5 then
      self.vx, self.vy = self.vx + s.dirX * (1.5 - into), self.vy + s.dirY * (1.5 - into)
    end
  end
end

-- (Always: the planet is just the glass shell, a little bigger than the
-- face, drawn over it in draw — see lua/effects/GlassShield.lua.)
function RpgInterior:hidesPlanet()
  return true
end

function RpgInterior:updatePopups(ts)
  for i = #self.popups, 1, -1 do
    local p = self.popups[i]
    p.ticks = p.ticks - ts
    if p.ticks <= 0 then table.remove(self.popups, i) end
  end
end

----------------------------------------------------------------------
-- Drawing
----------------------------------------------------------------------

-- The magic circle's glow, at (x, y) in the face's frame: soft rings
-- pulsing out, brighter while he's on it.
local function drawExitGlow(x, y, t, near)
  love.graphics.push("all")
  love.graphics.setBlendMode("add")
  local boost = near and 1.6 or 1
  for i = 1, 3 do
    local phase = (t * 0.6 + i / 3) % 1
    love.graphics.setColor(COLOR_EXIT[1], COLOR_EXIT[2], COLOR_EXIT[3], 0.35 * (1 - phase) * boost)
    love.graphics.setLineWidth(3)
    love.graphics.circle("line", x, y, TILE * (0.25 + 0.4 * phase))
  end
  local pulse = (math.sin(t * 4) + 1) / 2
  love.graphics.setColor(COLOR_EXIT[1], COLOR_EXIT[2], COLOR_EXIT[3], (0.18 + 0.12 * pulse) * boost)
  love.graphics.circle("fill", x, y, TILE * 0.42)
  love.graphics.pop()
end

-- One face, turned as m says (where things are on it, not which way up
-- they're drawn: see the top of this file), its middle at (cx, cy).
function RpgInterior:drawFace(face, m, cx, cy, t)
  love.graphics.push()
  love.graphics.translate(cx - HALF, cy - HALF) -- (the face's top-left)
  love.graphics.setColor(1, 1, 1, 1)
  local k = TILE / SRC
  local batches = self:faceBatches(face, m)
  love.graphics.draw(batches.still, 0, 0, 0, k, k)
  love.graphics.draw(batches.frames[math.floor(t * 1.6) % 2 + 1], 0, 0, 0, k, k)
  -- The houses, each turned to whichever way (on screen) its door now
  -- faces, with its doorstep there. (Top of the screen first, so a house
  -- in front stands over one behind.)
  local houses = face.houseOrder or {}
  face.houseOrder = houses
  for i, house in ipairs(face.houses) do
    local d = SIDES[house.door or "s"]
    local dx, dy = m.xx * d[1] + m.xy * d[2], m.yx * d[1] + m.yy * d[2]
    local col, row = toView(m, house.midCol, house.midRow)
    houses[i] = { house = house, x = (col - 0.5) * TILE, y = (row - 0.5) * TILE, dx = dx, dy = dy }
  end
  table.sort(houses, function(a, b) return a.y < b.y end)
  local reach = (HOUSE_TILES + 1) / 2 -- (house middle to the step's middle, in tiles)
  for _, h in ipairs(houses) do
    if h.house.door then
      love.graphics.draw(self.tileset, self.quads[DOORSTEPS[sideOf(-h.dx, -h.dy)]],
        h.x + (h.dx * reach - 0.5) * TILE, h.y + (h.dy * reach - 0.5) * TILE, 0, k, k)
    end
  end
  for _, h in ipairs(houses) do
    love.graphics.draw(self.houseImage, self.houseQuads[h.house.roof][sideOf(h.dx, h.dy)], h.x, h.y, 0, k, k,
      HOUSE_TILES * SRC / 2, HOUSE_TILES * SRC / 2 + self.houseRoom)
  end
  if face.name == self.exitFace then
    local col, row = toView(m, self.exitCol, self.exitRow)
    drawExitGlow((col - 0.5) * TILE, (row - 0.5) * TILE, t, self.nearExit)
  end
  love.graphics.pop()
end

-- The two faces of a turn, painted once at its start (see
-- MazeInterior:paintTurnFaces).
local turnCanvases = nil
function RpgInterior:paintTurnFaces(t)
  local s = self.scroll
  if not turnCanvases then
    turnCanvases = { love.graphics.newCanvas(FACE_WIDTH, FACE_WIDTH), love.graphics.newCanvas(FACE_WIDTH, FACE_WIDTH) }
    for _, c in ipairs(turnCanvases) do c:setFilter("linear", "linear") end
  end
  love.graphics.push("all")
  love.graphics.origin()
  for i, f in ipairs({ { s.fromFace, s.fromM }, { self.faces[s.toName], s.toM } }) do
    love.graphics.setCanvas(turnCanvases[i])
    love.graphics.clear(0, 0, 0, 0)
    self:drawFace(f[1], f[2], HALF, HALF, t)
  end
  love.graphics.pop()
  s.painted = true
end

-- One face mid-turn, bent into perspective in TURN_STRIPS slices (see
-- MazeInterior:drawTurningFace).
local turnMeshes, turnVertices = {}, {}
function RpgInterior:drawTurningFace(index, leaving, c, sn)
  local s, p = self.scroll, self.planetoid
  local dir = s.dirX ~= 0 and s.dirX or s.dirY
  local facing = leaving and c or sn
  local b = 1 - (1 - facing) * TURN_SHADE
  local verts = turnVertices[index] or {}
  turnVertices[index] = verts
  for i = 0, TURN_STRIPS do
    local a = -HALF + FACE_WIDTH * i / TURN_STRIPS
    local along, k = turnedPoint(a, c, sn, leaving)
    local tex = (dir * a + HALF) / FACE_WIDTH
    local v1, v2 = verts[2 * i + 1] or {}, verts[2 * i + 2] or {}
    verts[2 * i + 1], verts[2 * i + 2] = v1, v2
    if s.dirX ~= 0 then
      local x = p.pos.x + dir * along
      v1[1], v1[2], v1[3], v1[4] = x, p.pos.y - HALF * k, tex, 0
      v2[1], v2[2], v2[3], v2[4] = x, p.pos.y + HALF * k, tex, 1
    else
      local y = p.pos.y + dir * along
      v1[1], v1[2], v1[3], v1[4] = p.pos.x - HALF * k, y, 0, tex
      v2[1], v2[2], v2[3], v2[4] = p.pos.x + HALF * k, y, 1, tex
    end
    v1[5], v1[6], v1[7], v1[8] = b, b, b, 1
    v2[5], v2[6], v2[7], v2[8] = b, b, b, 1
  end
  local mesh = turnMeshes[index]
  if not mesh then
    mesh = love.graphics.newMesh(#verts, "strip", "stream")
    turnMeshes[index] = mesh
  end
  mesh:setVertices(verts)
  mesh:setTexture(turnCanvases[index])
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(mesh)
end

function RpgInterior:drawTurnEdge(c, sn)
  local s, p = self.scroll, self.planetoid
  local along, k = turnedPoint(HALF, c, sn, true)
  local glow = TURN_EDGE_LIGHT * 2 * c * sn
  if glow < 0.01 then return end
  love.graphics.setColor(COLOR_EDGE_LIGHT[1], COLOR_EDGE_LIGHT[2], COLOR_EDGE_LIGHT[3], glow)
  love.graphics.setLineWidth(3)
  if s.dirX ~= 0 then
    local x = p.pos.x + s.dirX * along
    love.graphics.line(x, p.pos.y - HALF * k, x, p.pos.y + HALF * k)
  else
    local y = p.pos.y + s.dirY * along
    love.graphics.line(p.pos.x - HALF * k, y, p.pos.x + HALF * k, y)
  end
  love.graphics.setLineWidth(1)
end

local PROMPT_VERBS = { exit = "leave", sign = "read", chest = "open" }

-- One face of the glass cube mid-turn (h: its half width), bent into
-- perspective like the face under it (drawTurningFace), the glass
-- shader's texture coordinates running across it.
local glassVertices, glassMeshes = {}, {}
function RpgInterior:drawTurningGlass(index, leaving, c, sn, h, sheen)
  local s, p = self.scroll, self.planetoid
  local dir = s.dirX ~= 0 and s.dirX or s.dirY
  local facing = leaving and c or sn
  local b = 1 - (1 - facing) * TURN_SHADE
  local verts = glassVertices[index] or {}
  glassVertices[index] = verts
  for i = 0, TURN_STRIPS do
    local a = -h + 2 * h * i / TURN_STRIPS
    local along, k = turnedPoint(a, c, sn, leaving, h)
    local tex = (dir * a + h) / (2 * h)
    local v1, v2 = verts[2 * i + 1] or {}, verts[2 * i + 2] or {}
    verts[2 * i + 1], verts[2 * i + 2] = v1, v2
    if s.dirX ~= 0 then
      local x = p.pos.x + dir * along
      v1[1], v1[2], v1[3], v1[4] = x, p.pos.y - h * k, tex, 0
      v2[1], v2[2], v2[3], v2[4] = x, p.pos.y + h * k, tex, 1
    else
      local y = p.pos.y + dir * along
      v1[1], v1[2], v1[3], v1[4] = p.pos.x - h * k, y, 0, tex
      v2[1], v2[2], v2[3], v2[4] = p.pos.x + h * k, y, 1, tex
    end
    v1[5], v1[6], v1[7], v1[8] = b, b, b, 1
    v2[5], v2[6], v2[7], v2[8] = b, b, b, 1
  end
  local mesh = glassMeshes[index]
  if not mesh then
    mesh = love.graphics.newMesh(#verts, "strip", "stream")
    glassMeshes[index] = mesh
  end
  mesh:setVertices(verts)
  love.graphics.push("all")
  GlassShield.use(h, h, p.cornerRadius, sheen)
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(mesh)
  love.graphics.pop()
end

function RpgInterior:draw()
  local p = self.planetoid
  local t = love.timer.getTime()
  local s = self.scroll
  local player = state.player
  local inside = player and player.inInterior == self
  local near = inside and not player.isTeleporting and not self.dialogueActive and self:nearby(player) or nil
  self.nearExit = near and near.kind == "exit"
  if s then
    if not s.painted then self:paintTurnFaces(t) end
    local c, sn = self:turnCosSin()
    -- (Only a face turned toward the viewer: one turned away is behind
    -- the other, and drawn over it would flash across it.)
    if EYE * c > HALF then self:drawTurningFace(1, true, c, sn) end
    if EYE * sn > HALF then self:drawTurningFace(2, false, c, sn) end
    self:drawTurnEdge(c, sn)
  else
    self:drawFace(self.face, self.m, p.pos.x, p.pos.y, t)
  end

  if near then
    InteractPrompt.draw(player.pos.x, player.pos.y - player.radius - PROMPT_GAP, PROMPT_VERBS[near.kind])
  end

  -- The glass cube over it all, its sheen faded out while he is inside
  -- (but glinting through a turn, so it's seen turning with the planet's).
  local target = inside and 0 or 1
  self.sheen = self.sheen or target
  self.sheen = self.sheen + (target - self.sheen) * math.min(1, love.timer.getDelta() * 4)
  if s then
    local c, sn = self:turnCosSin()
    local h = p.halfWidth
    local sheen = math.max(self.sheen, TURN_GLASS_SHEEN * math.sin(math.pi * self:scrollAmount()))
    if EYE * c > h then self:drawTurningGlass(1, true, c, sn, h, sheen) end
    if EYE * sn > h then self:drawTurningGlass(2, false, c, sn, h, sheen) end
  else
    GlassShield.draw(p, self.sheen)
  end

  for _, pop in ipairs(self.popups) do
    local fade = math.min(1, pop.ticks / (POPUP_TICKS * 0.4))
    love.graphics.setColor(1, 0.9, 0.3, fade)
    love.graphics.print(pop.text, pop.x - 16, pop.y - 40 - (POPUP_TICKS - pop.ticks) * 0.6)
  end
  love.graphics.setColor(1, 1, 1, 1)
end

return RpgInterior
