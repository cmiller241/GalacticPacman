-- lua/world/TransWarp.lua
--
-- Transwarp highways: rivers of light through space that ships ride,
-- much faster than they can fly. Each highway is a smooth path (a curve
-- through its control points — lua/levels/MapLayout.lua's transwarp
-- list), carrying several side-by-side lanes. The lanes wave from side to
-- side as they go (all together, so they never cross), and each has its
-- own colour (blue or purple) and speed.
--
-- Riding one: a ship that comes onto a lane is caught by it and carried
-- along — it can't stop there. Steering sideways moves it across the
-- lanes; let go, and it settles into the nearest. Steering (or being
-- shoved — anything that moves it sideways) past the highway's edge
-- throws it off, at whatever speed it had. See TransWarp:carry, which
-- works on any ship (Bob's now; others later).
--
-- Seeing one: only from inside Bob's spaceship (it fades in and out —
-- see TransWarp.updateAll). It's drawn as soft glow bands, thin wavy
-- strands rippling along each lane, and thousands of streaks of light
-- racing along them (see :draw).

local state = require("lua.state")

local TransWarp = {}
TransWarp.__index = TransWarp

----------------------------------------------------------------------
-- Tunables
----------------------------------------------------------------------

-- The path's sampled every this many world units.
local SAMPLE_STEP = 40

-- The lanes, across the highway from its left side to its right (left
-- and right as you travel along it): how far from the middle each one
-- runs, its colour, and how fast it carries a ship (world units per
-- 60fps tick — a ship flies at 13 at most). Each lane's a ship wide
-- (Bob's is 890 across), so ships can ride side by side.
local DEFAULT_LANES = {
  { offset = -1350, color = "purple", speed = 34 },
  { offset = -450, color = "blue", speed = 46 },
  { offset = 450, color = "blue", speed = 46 },
  { offset = 1350, color = "purple", speed = 34 },
}
local LANE_HALF_WIDTH = 450
-- The wave the whole highway weaves in: how far to either side, and
-- roughly how long one wave is (it's fitted so a loop has a whole
-- number of them). (Its reach plus this has to stay under the path's
-- tightest curve's radius, or the inside of the curve folds over.)
local WAVE_AMPLITUDE = 350
local WAVE_LENGTH = 7000

local COLORS = {
  blue = { 0.25, 0.72, 1.00 },
  purple = { 0.62, 0.30, 1.00 },
}
local HOT_COLOR = { 0.85, 0.95, 1.00 } -- the few white-hot streaks

-- Riding:
--   CAPTURE        how much of the way to the lane's own velocity a
--                  ship's brought each tick (so being caught, or knocked,
--                  eases in rather than snapping)
--   SETTLE         sideways speed per unit off the lane's middle, easing
--                  it back in when it isn't steering; MAX_SETTLE caps it
--   STEER          sideways speed at full stick
--   EDGE_MARGIN    how far past the outer lanes' edges still counts as on
local CAPTURE = 0.10
local SETTLE = 0.06
local MAX_SETTLE = 6
local STEER = 9
local EDGE_MARGIN = 40

-- Looks:
--   PARTICLE_SPACING  one streak per this many units of lane
--   PARTICLE_RUSH     streaks race along this much faster than the lane
--   STRANDS           thin wavy strands per lane
--   FADE_SECONDS      how long it takes to fade in or out
local PARTICLE_SPACING = 12
local PARTICLE_RUSH = 1.7
local STRANDS = 7
local FADE_SECONDS = 0.6
-- Random spawns are kept this far past the highway's edge (see
-- worldGen.isInClearLane).
local CLEAR_MARGIN = 1400

----------------------------------------------------------------------
-- Building
----------------------------------------------------------------------

-- A smooth curve through `pts` ({ {x, y}, ... }), closed or not
-- (Catmull-Rom), as a dense list of points.
local function smoothPath(pts, closed)
  local n, out = #pts, {}
  local function at(i)
    if closed then return pts[(i - 1) % n + 1] end
    return pts[math.max(1, math.min(n, i))]
  end
  local last = closed and n or n - 1
  for i = 1, last do
    local p0, p1, p2, p3 = at(i - 1), at(i), at(i + 1), at(i + 2)
    for k = 0, 59 do
      local t = k / 60
      local t2, t3 = t * t, t * t * t
      local function f(a, b, c, d)
        return 0.5 * (2 * b + (-a + c) * t + (2 * a - 5 * b + 4 * c - d) * t2 + (-a + 3 * b - 3 * c + d) * t3)
      end
      out[#out + 1] = { f(p0[1], p1[1], p2[1], p3[1]), f(p0[2], p1[2], p2[2], p3[2]) }
    end
  end
  if not closed then out[#out + 1] = { pts[n][1], pts[n][2] } end
  return out
end

-- A soft streak of light, bright toward its head (the right end), for
-- the racing particles — drawn once.
local streakImage
local function getStreakImage()
  if streakImage then return streakImage end
  local w, h = 64, 16
  local data = love.image.newImageData(w, h)
  for y = 0, h - 1 do
    local dy = (y + 0.5 - h / 2) / (h / 2)
    local across = math.exp(-dy * dy * 4)
    for x = 0, w - 1 do
      local u = (x + 0.5) / w
      local along = (u < 0.85) and (u / 0.85) ^ 1.6 or (1 - (u - 0.85) / 0.15)
      local a = across * along
      data:setPixel(x, y, 1, 1, 1, a)
    end
  end
  streakImage = love.graphics.newImage(data)
  streakImage:setFilter("linear", "linear")
  return streakImage
end

-- spec: { points = { {x, y}, ... } in world coordinates, closed, lanes }
function TransWarp.new(spec)
  local self = setmetatable({}, TransWarp)
  self.closed = spec.closed ~= false
  self.lanes = spec.lanes or DEFAULT_LANES

  -- The middle of the highway, resampled evenly along its length.
  local dense = smoothPath(spec.points, self.closed)
  local cum = { 0 }
  for i = 2, #dense do
    cum[i] = cum[i - 1] + math.sqrt((dense[i][1] - dense[i - 1][1]) ^ 2 + (dense[i][2] - dense[i - 1][2]) ^ 2)
  end
  local total = cum[#cum]
  if self.closed then
    total = total + math.sqrt((dense[1][1] - dense[#dense][1]) ^ 2 + (dense[1][2] - dense[#dense][2]) ^ 2)
    dense[#dense + 1] = dense[1]
    cum[#cum + 1] = total
  end
  local n = math.max(4, math.floor(total / SAMPLE_STEP + 0.5))
  self.length, self.n = total, n
  self.step = total / (self.closed and n or (n - 1))
  self.px, self.py = {}, {}
  local j = 1
  for i = 1, n do
    local s = (i - 1) * self.step
    while j < #cum - 1 and cum[j + 1] < s do j = j + 1 end
    local seg = cum[j + 1] - cum[j]
    local f = seg > 0 and (s - cum[j]) / seg or 0
    self.px[i] = dense[j][1] + (dense[j + 1][1] - dense[j][1]) * f
    self.py[i] = dense[j][2] + (dense[j + 1][2] - dense[j][2]) * f
  end
  -- Its direction (tx, ty) and its left-hand side (nx, ny) at each sample.
  self.tx, self.ty, self.nx, self.ny = {}, {}, {}, {}
  for i = 1, n do
    local a, b
    if self.closed then a, b = (i - 2) % n + 1, i % n + 1
    else a, b = math.max(1, i - 1), math.min(n, i + 1) end
    local dx, dy = self.px[b] - self.px[a], self.py[b] - self.py[a]
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 1e-6 then dx, dy, len = 1, 0, 1 end
    self.tx[i], self.ty[i] = dx / len, dy / len
    self.nx[i], self.ny[i] = dy / len, -dx / len
  end

  -- The wave, fitted to the length (a whole number of waves round a loop).
  self.waveAmp = spec.waveAmplitude or WAVE_AMPLITUDE
  self.waveLength = spec.waveLength or WAVE_LENGTH
  if self.closed then
    self.waveLength = total / math.max(1, math.floor(total / self.waveLength + 0.5))
  end
  self.waveK = 2 * math.pi / self.waveLength

  -- How far either side of its wavy middle the highway reaches.
  local reach = 0
  for _, lane in ipairs(self.lanes) do reach = math.max(reach, math.abs(lane.offset) + LANE_HALF_WIDTH) end
  self.reach = reach

  -- Its bounding box (with everything on it), for quick "nowhere near" checks.
  local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
  for i = 1, n do
    minX, maxX = math.min(minX, self.px[i]), math.max(maxX, self.px[i])
    minY, maxY = math.min(minY, self.py[i]), math.max(maxY, self.py[i])
  end
  local pad = reach + self.waveAmp + 200
  self.minX, self.minY, self.maxX, self.maxY = minX - pad, minY - pad, maxX + pad, maxY + pad

  self:buildGlow()
  self:spawnParticles()
  self.time = 0
  return self
end

-- Where the highway is at distance s along it: its middle, direction,
-- and left-hand side.
function TransWarp:frameAt(s)
  local n = self.n
  if self.closed then s = s % self.length else s = math.max(0, math.min(self.length, s)) end
  local f = s / self.step
  local i = math.floor(f)
  f = f - i
  i = i + 1
  local i2
  if self.closed then i2 = i % n + 1 else i = math.min(i, n); i2 = math.min(i + 1, n) end
  local x = self.px[i] + (self.px[i2] - self.px[i]) * f
  local y = self.py[i] + (self.py[i2] - self.py[i]) * f
  local tx = self.tx[i] + (self.tx[i2] - self.tx[i]) * f
  local ty = self.ty[i] + (self.ty[i2] - self.ty[i]) * f
  local len = math.sqrt(tx * tx + ty * ty)
  tx, ty = tx / len, ty / len
  return x, y, tx, ty, ty, -tx
end

-- The wave's sideways offset at s, and how fast it changes along it.
function TransWarp:waveAt(s)
  local a = self.waveK * s
  return self.waveAmp * math.sin(a), self.waveAmp * self.waveK * math.cos(a)
end

-- The lanes' soft glow, and a fainter haze over the whole highway: built
-- once, as meshes of triangles fading from each lane's middle out to its
-- edges.
function TransWarp:buildGlow()
  local verts = {}
  local n = self.n
  local count = self.closed and n or n - 1
  local function band(offsetAt, halfWidth, color, alpha)
    for i = 1, count do
      local i2 = self.closed and (i % n + 1) or (i + 1)
      local s1, s2 = (i - 1) * self.step, i * self.step
      local o1, o2 = offsetAt(s1), offsetAt(s2)
      local function point(k, s, o, side)
        return self.px[k] + self.nx[k] * (o + side * halfWidth), self.py[k] + self.ny[k] * (o + side * halfWidth)
      end
      local ax, ay = point(i, s1, o1, 0)
      local bx, by = point(i2, s2, o2, 0)
      for _, side in ipairs({ -1, 1 }) do
        local cx, cy = point(i, s1, o1, side)
        local dx, dy = point(i2, s2, o2, side)
        local r, g, b = color[1], color[2], color[3]
        verts[#verts + 1] = { ax, ay, 0, 0, r, g, b, alpha }
        verts[#verts + 1] = { bx, by, 0, 0, r, g, b, alpha }
        verts[#verts + 1] = { dx, dy, 0, 0, r, g, b, 0 }
        verts[#verts + 1] = { ax, ay, 0, 0, r, g, b, alpha }
        verts[#verts + 1] = { dx, dy, 0, 0, r, g, b, 0 }
        verts[#verts + 1] = { cx, cy, 0, 0, r, g, b, 0 }
      end
    end
  end
  local mid = { 0.42, 0.45, 1.0 }
  band(function(s) return (self:waveAt(s)) end, self.reach * 1.35, mid, 0.08)
  for _, lane in ipairs(self.lanes) do
    band(function(s) return lane.offset + (self:waveAt(s)) end, LANE_HALF_WIDTH * 1.25, COLORS[lane.color] or mid, 0.16)
  end
  self.glowMesh = love.graphics.newMesh(verts, "triangles", "static")
end

-- The streaks and the strands are moved by the GPU, not by Lua: each is
-- built once into a mesh, and these vertex shaders work out where every
-- corner is this frame from the time — so the thousands of them cost
-- next to nothing on the CPU. The path itself goes to the GPU as a
-- one-row float texture (x, y and the left-hand side at each sample),
-- read with linear filtering so it's smooth between samples.

-- The streaks. Each corner knows its streak's starting distance along
-- the highway, speed, sideways place, length and thickness; the shader
-- puts its head where that's got to now (the lanes' wave included),
-- pointing along the lane, with its tail trailing behind.
local STREAK_SHADER = [[
#ifdef VERTEX
extern Image pathTex;
extern float pathStep;
extern float pathN;
extern float pathLen;
extern float waveAmp;
extern float waveK;
extern float ticks;
extern float minThick;
attribute vec4 PartA;   // start s, speed, sideways place, length
attribute vec2 PartB;   // thickness, (unused)
vec4 position(mat4 transform_projection, vec4 vertex_position) {
  float s = mod(PartA.x + PartA.y * ticks, pathLen);
  vec4 f = Texel(pathTex, vec2((s / pathStep + 0.5) / pathN, 0.5));
  vec2 n = normalize(f.zw);
  vec2 t = vec2(-n.y, n.x);
  float ks = waveK * s;
  vec2 d = normalize(t + n * (waveAmp * waveK * cos(ks)));
  vec2 head = f.xy + n * (PartA.z + waveAmp * sin(ks));
  float th = max(PartB.x, minThick);
  // (vertex_position: x 0 at the tail to 1 at the head, y -1..1 across.)
  vec2 p = head + d * (vertex_position.x - 1.0) * PartA.w + vec2(-d.y, d.x) * (vertex_position.y * th * 0.5);
  return transform_projection * vec4(p, 0.0, 1.0);
}
#endif
#ifdef PIXEL
vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) { return Texel(tex, tc) * color; }
#endif
]]

-- The strands: thin ribbons through each lane, rippling. Each vertex is
-- a point on the path with its left-hand side, the strand's place across
-- the highway, and its distance along; the shader adds the lanes' wave
-- and a ripple running along the lane (phaseShift, worked out in Lua so
-- it never loses precision), and gives the ribbon a width in screen
-- pixels whatever the zoom.
local STRAND_SHADER = [[
varying float vShimmer;
#ifdef VERTEX
extern float waveAmp;
extern float waveK;
extern float rippleK;
extern float phaseShift;
extern float seconds;
extern float halfWidth;
attribute vec4 StrandA;   // left-hand side x, y; place across; distance along
attribute vec2 StrandB;   // which edge of the ribbon (-1/1); the strand's own phase
vec4 position(mat4 transform_projection, vec4 vertex_position) {
  float s = StrandA.w;
  float lat = StrandA.z + waveAmp * sin(waveK * s) + 70.0 * sin(s * rippleK - phaseShift + StrandB.y);
  vec2 p = vertex_position.xy + StrandA.xy * (lat + StrandB.x * halfWidth);
  vShimmer = 0.55 + 0.45 * sin(seconds * 2.1 + StrandB.y);
  return transform_projection * vec4(p, 0.0, 1.0);
}
#endif
#ifdef PIXEL
vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) { return vec4(color.rgb, color.a * vShimmer); }
#endif
]]

local streakShader, strandShader
local function getShaders()
  if not streakShader then
    streakShader = love.graphics.newShader(STREAK_SHADER)
    strandShader = love.graphics.newShader(STRAND_SHADER)
  end
  return streakShader, strandShader
end

-- The path texture, the streaks' mesh and the strands' meshes (one per
-- lane — each lane's ripple runs at its own speed).
function TransWarp:spawnParticles()
  local n, step = self.n, self.step

  local data = love.image.newImageData(n, 1, "rgba32f")
  for i = 1, n do data:setPixel(i - 1, 0, self.px[i], self.py[i], self.nx[i], self.ny[i]) end
  self.pathTex = love.graphics.newImage(data)
  self.pathTex:setFilter("linear", "linear")
  self.pathTex:setWrap(self.closed and "repeat" or "clamp", "clamp")

  -- The streaks: spread evenly along each lane, at random across it (bunched
  -- toward its middle), a few of them white-hot.
  local verts, map = {}, {}
  local perLane = math.floor(self.length / PARTICLE_SPACING)
  for _, lane in ipairs(self.lanes) do
    local laneColor = COLORS[lane.color] or COLORS.blue
    for _ = 1, perLane do
      local hot = math.random() < 0.12
      local c = hot and HOT_COLOR or laneColor
      local a = hot and 0.9 or 0.7
      local partA = { math.random() * self.length,
        (0.75 + math.random() * 0.5) * lane.speed * PARTICLE_RUSH,
        lane.offset + (math.random() + math.random() - 1) * 0.95 * LANE_HALF_WIDTH,
        140 + math.random() * 320 }
      local thick = 12 + math.random() * 18
      local base = #verts
      for _, corner in ipairs({ { 0, -1 }, { 1, -1 }, { 1, 1 }, { 0, 1 } }) do
        verts[#verts + 1] = { corner[1], corner[2], corner[1], (corner[2] + 1) / 2,
          c[1], c[2], c[3], a, partA[1], partA[2], partA[3], partA[4], thick, 0 }
      end
      for _, k in ipairs({ 1, 2, 3, 1, 3, 4 }) do map[#map + 1] = base + k end
    end
  end
  self.streakMesh = love.graphics.newMesh({
    { "VertexPosition", "float", 2 }, { "VertexTexCoord", "float", 2 }, { "VertexColor", "float", 4 },
    { "PartA", "float", 4 }, { "PartB", "float", 2 },
  }, verts, "triangles", "static")
  self.streakMesh:setVertexMap(map)
  self.streakMesh:setTexture(getStreakImage())

  -- The strands' ripple: about 2500 long, fitted so a loop has a whole
  -- number of them (no seam where it closes).
  self.rippleK = 0.0025
  if self.closed then
    local waves = math.max(1, math.floor(self.length * 0.0025 / (2 * math.pi) + 0.5))
    self.rippleK = waves * 2 * math.pi / self.length
  end
  self.strandMeshes = {}
  local count = self.closed and n + 1 or n
  for li, lane in ipairs(self.lanes) do
    local c = COLORS[lane.color] or COLORS.blue
    local sverts, smap = {}, {}
    for k = 1, STRANDS do
      local across = lane.offset + ((k - 0.5) / STRANDS * 2 - 1) * LANE_HALF_WIDTH * 0.8
      local phase = li * 1.7 + k * 2.3
      local first = #sverts
      for j = 1, count do
        local i = (j - 1) % n + 1
        local s = (j - 1) * step
        for _, side in ipairs({ -1, 1 }) do
          sverts[#sverts + 1] = { self.px[i], self.py[i], c[1], c[2], c[3], 0.42,
            self.nx[i], self.ny[i], across, s, side, phase }
        end
        if j > 1 then
          local a = first + (j - 2) * 2
          for _, q in ipairs({ 1, 2, 4, 1, 4, 3 }) do smap[#smap + 1] = a + q end
        end
      end
    end
    local mesh = love.graphics.newMesh({
      { "VertexPosition", "float", 2 }, { "VertexColor", "float", 4 },
      { "StrandA", "float", 4 }, { "StrandB", "float", 2 },
    }, sverts, "triangles", "static")
    mesh:setVertexMap(smap)
    self.strandMeshes[li] = { mesh = mesh, speed = lane.speed }
  end
end

----------------------------------------------------------------------
-- Riding
----------------------------------------------------------------------

-- Where (x, y) is on the highway: distance along it, and how far to its
-- left of its (wavy) middle. nil when it's nowhere near.
function TransWarp:locate(x, y)
  if x < self.minX or x > self.maxX or y < self.minY or y > self.maxY then return nil end
  local best, bi = math.huge, 1
  local px, py = self.px, self.py
  for i = 1, self.n do
    local d = (x - px[i]) ^ 2 + (y - py[i]) ^ 2
    if d < best then best, bi = d, i end
  end
  -- (Refined between the nearest sample and its neighbours.)
  local s = (bi - 1) * self.step + ((x - px[bi]) * self.tx[bi] + (y - py[bi]) * self.ty[bi])
  if not self.closed and (s < 0 or s > self.length) then return nil end
  local cx, cy, _, _, nx, ny = self:frameAt(s)
  local side = (x - cx) * nx + (y - cy) * ny
  return s, side - (self:waveAt(s))
end

-- Carries `body` (anything with pos and vel — a ship) along the highway,
-- if it's on it: caught by the nearest lane and brought up to its speed,
-- easing into its middle — or, while body.thrustX/Y pushes sideways,
-- steered across the lanes. Returns the lane's number, or nil when it's
-- off the highway.
function TransWarp:carry(body, ts)
  local s, across = self:locate(body.pos.x, body.pos.y)
  if not s or math.abs(across) > self.reach + EDGE_MARGIN then return nil end

  local laneIndex, laneOff, bestGap = 1, 0, math.huge
  for i, lane in ipairs(self.lanes) do
    local gap = math.abs(lane.offset - across)
    if gap < bestGap then laneIndex, laneOff, bestGap = i, lane.offset, gap end
  end
  local lane = self.lanes[laneIndex]

  local _, _, tx, ty, nx, ny = self:frameAt(s)
  local _, slope = self:waveAt(s)
  -- (Along the lane as it weaves.)
  local dx, dy = tx + nx * slope, ty + ny * slope
  local len = math.sqrt(dx * dx + dy * dy)
  dx, dy = dx / len, dy / len

  local steer = (body.thrustX or 0) * nx + (body.thrustY or 0) * ny
  local sideways
  if math.abs(steer) > 0.2 then
    sideways = steer * STEER
  else
    sideways = math.max(-MAX_SETTLE, math.min(MAX_SETTLE, (laneOff - across) * SETTLE))
  end

  local wantX = dx * lane.speed + nx * sideways
  local wantY = dy * lane.speed + ny * sideways
  local k = 1 - (1 - CAPTURE) ^ ts
  body.vel.x = body.vel.x + (wantX - body.vel.x) * k
  body.vel.y = body.vel.y + (wantY - body.vel.y) * k
  return laneIndex
end

----------------------------------------------------------------------
-- Every frame
----------------------------------------------------------------------

-- Its clock (seconds), which the shaders move everything by. Wrapped
-- every TIME_WRAP seconds so the GPU's single-precision floats never get
-- big enough to jitter (the streaks reshuffle then — unnoticeable, they're
-- random anyway).
local TIME_WRAP = 3600
function TransWarp:update(ts)
  self.time = (self.time + ts / 60) % TIME_WRAP
end

-- All of them, from main.lua's updateWorld (after the planetoids have
-- moved): fade in while Bob's inside his ship and out when he isn't,
-- move the streaks (only while it shows), and carry the ships on them.
function TransWarp.updateAll(dt)
  local list = state.transwarps
  if not list or #list == 0 then return end
  local ts = state.timeScale or 1
  local ship = state.spaceship
  local inShip = ship and state.player and state.player.inInterior == ship.interior
  local fade = state.transwarpFade or 0
  local step = (dt or 1 / 60) / FADE_SECONDS
  fade = inShip and math.min(1, fade + step) or math.max(0, fade - step)
  state.transwarpFade = fade

  for _, hw in ipairs(list) do
    if fade > 0 then hw:update(ts) end
  end

  -- The ships riding them. (Just Bob's, so far.)
  if ship and not ship.recalling then
    ship.warp = nil
    for _, hw in ipairs(list) do
      local lane = hw:carry(ship, ts)
      if lane then
        ship.warp = { highway = hw, lane = lane }
        break
      end
    end
  end
end

----------------------------------------------------------------------
-- Drawing
----------------------------------------------------------------------

-- The bit of the world on screen (with a margin).
local function view(margin)
  local cam = state.camera or { x = 0, y = 0 }
  return cam.x - margin, cam.y - margin,
    cam.x + (state.visibleWidth or 0) + margin, cam.y + (state.visibleHeight or 0) + margin
end

function TransWarp:draw(fade)
  local x0, y0, x1, y1 = view(400)
  if self.maxX < x0 or self.minX > x1 or self.maxY < y0 or self.minY > y1 then return end
  local zoom = state.zoom or 1
  local t = self.time

  love.graphics.push("all")
  love.graphics.setBlendMode("add")

  -- The glow bands.
  love.graphics.setColor(1, 1, 1, fade)
  love.graphics.draw(self.glowMesh)

  local streaks, strands = getShaders()
  local ticks = t * 60

  -- The strands: thin ribbons weaving through each lane, their ripple
  -- running along it (see STRAND_SHADER).
  love.graphics.setShader(strands)
  strands:send("waveAmp", self.waveAmp)
  strands:send("waveK", self.waveK)
  strands:send("rippleK", self.rippleK)
  strands:send("seconds", t)
  strands:send("halfWidth", math.max(0.6, 0.65 / zoom))
  for _, sm in ipairs(self.strandMeshes) do
    -- (How far the ripple's run along, in Lua's double precision.)
    strands:send("phaseShift", (ticks * sm.speed * self.rippleK) % (2 * math.pi))
    love.graphics.setColor(1, 1, 1, fade)
    love.graphics.draw(sm.mesh)
  end

  -- The streaks racing along (see STREAK_SHADER).
  love.graphics.setShader(streaks)
  streaks:send("pathTex", self.pathTex)
  streaks:send("pathStep", self.step)
  streaks:send("pathN", self.n)
  streaks:send("pathLen", self.length)
  streaks:send("waveAmp", self.waveAmp)
  streaks:send("waveK", self.waveK)
  streaks:send("ticks", ticks)
  streaks:send("minThick", 2 / zoom)
  love.graphics.setColor(1, 1, 1, fade)
  love.graphics.draw(self.streakMesh)

  love.graphics.pop()
end

-- All of them (from main.lua, behind everything but the sun and stars),
-- while they're showing.
function TransWarp.drawAll()
  local fade = state.transwarpFade or 0
  if fade <= 0.001 then return end
  for _, hw in ipairs(state.transwarps or {}) do hw:draw(fade) end
end

-- Builds the layout's highways (world coordinates) into
-- state.transwarps, and keeps random spawns off them.
function TransWarp.buildAll(specs)
  state.transwarps = {}
  state.clearLanes = state.clearLanes or {}
  for _, spec in ipairs(specs or {}) do
    if spec.points and #spec.points >= (spec.closed == false and 2 or 3) then
      local hw = TransWarp.new(spec)
      table.insert(state.transwarps, hw)
      local every = 10
      local last = hw.closed and hw.n + 1 or hw.n
      for i = 1, last - 1, every do
        local a, b = (i - 1) % hw.n + 1, math.min(i + every - 1, last - 1) % hw.n + 1
        table.insert(state.clearLanes, { hw.px[a], hw.py[a], hw.px[b], hw.py[b],
          hw.reach + hw.waveAmp + CLEAR_MARGIN })
      end
    else
      print("TransWarp: a highway in MapLayout.lua needs at least three points (two if it isn't a loop) — skipped.")
    end
  end
end

return TransWarp
