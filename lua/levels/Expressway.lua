-- lua/levels/Expressway.lua
--
-- The galactic expressway (see lua/world/Cannon.lua): a loop of track
-- all the way round the sun — an irregular, zigzagging ring of straights
-- with a curved rail (or a bumper) at every corner, dressed up along the
-- way: loop-the-loops, a corkscrew, pinball pockets of bumpers, an
-- asteroid gauntlet. Once he's on it, he goes round and round. Its
-- route, entries and exits are lua/levels/MapLayout.lua's (laid out
-- with tools/map-editor.html).
--
-- The way on: a small planet just inside the ring, with a cannon on top
-- that fires him straight out at the expressway — its route ending in an
-- on-ramp that lines him up with one of the expressway's straights (see
-- Cannon.trackMergeAt). The ways off: exits to a few landmarks (see
-- Cannon.newExit), each with a flipper across the track.
--
-- All of it well clear of the sun, the belt and every landmark —
-- checked below, with a warning printed if that's ever no longer true.
-- Random planetoids and asteroids are kept out of a lane down every
-- straight and round every rail and bumper (state.clearLanes — see
-- worldGen.isInClearLane).
--
-- Called from lua/levels/World.lua, last — after every landmark it has
-- to route round (or exit to) already exists.

local state = require("lua.state")
local Vector2 = require("lua.vector2")
local Planetoid = require("lua.world.Planetoid")
local Cannon = require("lua.world.Cannon")
local worldGen = require("lua.setup.WorldGen")
local Layout = require("lua.levels.Layout")

local Expressway = {}

-- Returns { planet, cannon } for the first entry (used by main.lua's
-- START_AT = "expressway").
function Expressway.build()
  local ENTRY_PLANET_INSET = 6500 -- how far inside the ring an entry planet sits, unless its entry says
  local ENTRY_PLANET_RADIUS = 250
  local CLEAR_LANE_HALF_WIDTH = 500
  local RAIL_CLEARANCE = 250 -- beyond each rail's own curve (and each bumper)
  -- An "auto" node: a rail, unless the track turns sharper than this
  -- there — then a bumper (a rail's curve round a hairpin would eat up
  -- most of both straights).
  local AUTO_BUMPER_TURN = math.rad(120)
  local sunX, sunY = worldGen.sunPos()
  local layout = Layout.data().expressway or {}

  -- The ring's corners: lua/levels/MapLayout.lua's expressway nodes (laid
  -- out with tools/map-editor.html), in the order he rides them — see
  -- MapLayout.lua for everything a node can have. Moving any of them:
  -- keep the straights from crossing or crowding each other (7000 apart
  -- at the closest, as it was), and well clear of the belt. (The editor
  -- warns about both.) A node on top of the one before it is dropped.
  local nodes = {}
  for _, spec in ipairs(layout.nodes or {}) do
    local x, y = Layout.toWorld(spec)
    local last = nodes[#nodes]
    if not last or (x - last[1]) ^ 2 + (y - last[2]) ^ 2 > 1 then
      nodes[#nodes + 1] = { x, y, spec = spec }
    end
  end
  local N = #nodes
  if N < 3 then
    print("Expressway: MapLayout.lua gives it fewer than three nodes — not built.")
    return nil
  end
  local function prevOf(i) return nodes[(i - 2) % N + 1] end
  local function nextOf(i) return nodes[i % N + 1] end

  -- A node as a corner of Cannon.newTrack's. (Its loops and gauntlet are
  -- on the straight into it — Cannon's own rule for a corner.)
  local function cornerOf(i)
    local n, s = nodes[i], nodes[i].spec
    local kind = s.kind or "rail"
    if kind == "auto" then
      local a, b = prevOf(i), nextOf(i)
      local inX, inY = n[1] - a[1], n[2] - a[2]
      local outX, outY = b[1] - n[1], b[2] - n[2]
      local cosTurn = (inX * outX + inY * outY) / math.sqrt((inX * inX + inY * inY) * (outX * outX + outY * outY))
      kind = math.acos(math.max(-1, math.min(1, cosTurn))) > AUTO_BUMPER_TURN and "bumper" or "rail"
    end
    return { n[1], n[2], bumper = (kind == "bumper") or nil, radius = s.radius, bumperRadius = s.bumperRadius,
      loops = s.loops, loopRadius = s.loopRadius, loopGap = s.loopGap, loopsFirst = s.loopsFirst,
      fling = s.fling, gauntlet = s.gauntlet }
  end

  -- A node's pinball pocket: bumpers in a tight zigzag either side of
  -- the straight into it (from a to b), he ping-pongs through before
  -- carrying on — `at` of the way along it; `count` bumpers (at least
  -- 3), `spacing` apart along it and `spread` out to either side. In
  -- the order he meets them. The first and last sit right on the
  -- straight's line, so he goes into the pocket and comes out of it
  -- along the straight itself: the rest of the route (the curves at
  -- both ends) is just as it'd be without it.
  local function pocketCorners(a, b, spec)
    local dx, dy = b[1] - a[1], b[2] - a[2]
    local len = math.sqrt(dx * dx + dy * dy)
    local ux, uy = dx / len, dy / len
    local nx, ny = -uy, ux
    local at, count = spec.at or 0.5, math.max(3, spec.count or 5)
    local spacing, spread = spec.spacing or 700, spec.spread or 400
    local mx, my = a[1] + dx * at, a[2] + dy * at
    local list = {}
    for k = 0, count - 1 do
      local along = (k - (count - 1) / 2) * spacing
      local side = (k == 0 or k == count - 1) and 0 or ((k % 2 == 1) and spread or -spread)
      list[#list + 1] = { mx + ux * along + nx * side, my + uy * along + ny * side, bumper = true }
    end
    return list
  end

  local corners = {}
  for i = 1, N do
    local pocket = nodes[i].spec.pocket
    if pocket then
      for _, c in ipairs(pocketCorners(prevOf(i), nodes[i], pocket)) do corners[#corners + 1] = c end
    end
    corners[#corners + 1] = cornerOf(i)
  end

  local expressway = Cannon.newTrack(corners)
  state.expressway = expressway
  state.cannons = { expressway }

  -- The entries: each a planet inside the ring, `inset` in toward the
  -- sun from a point `at` of the way along one of its straights (node
  -- `a` to node `b`) — and its cannon, firing out at that straight and
  -- merging onto it there. `mountAngle`: where on the planet the cannon
  -- sits (radians from its centre); none, facing straight out at the
  -- straight.
  local entryPlanets = {} -- { [planet] = true }, for every entry
  local function makeEntry(a, b, at, inset, mountAngle)
    local midX, midY = a[1] + (b[1] - a[1]) * at, a[2] + (b[2] - a[2]) * at
    local inX, inY = sunX - midX, sunY - midY
    local inLen = math.sqrt(inX * inX + inY * inY)
    inX, inY = inX / inLen, inY / inLen
    local planet = Planetoid.new(midX + inX * inset, midY + inY * inset,
      ENTRY_PLANET_RADIUS, { 0.5, 0.56, 0.68, 1 })
    planet.isImmovable = true
    planet.isPermanent = true
    planet.vel = Vector2.new(0, 0)
    table.insert(state.planetoids, planet)
    entryPlanets[planet] = true
    local cannon = Cannon.new(planet, mountAngle or math.atan2(-inY, -inX), nil, {},
      Cannon.trackMergeAt(expressway, midX, midY))
    table.insert(state.cannons, cannon)
    return planet, cannon
  end
  -- (The first one's the main entry: he starts there with START_AT =
  -- "expressway".)
  local entryPlanet, entryCannon
  local entryCount = 0
  for i = 1, N do
    local e = nodes[i].spec.entry
    if e then
      entryCount = entryCount + 1
      local planet, cannon = makeEntry(prevOf(i), nodes[i], e.at or 0.5, e.inset or ENTRY_PLANET_INSET,
        e.mount and math.rad(e.mount) or nil)
      if entryCount == 1 then
        entryPlanet, entryCannon = planet, cannon
        state.expresswayEntryPlanet = planet
      elseif entryCount == 2 then
        state.expresswaySouthEntryPlanet = planet
      end
    end
  end

  -- The exits (see Cannon.newExit): one to each of these landmarks,
  -- each with a flipper across the expressway — hold jump as he
  -- reaches it and he bounces off it down the exit, crashing down on
  -- the landmark like at the end of any cannon shot. For a rounded rectangle, onto the
  -- middle of its top (nudged along it by `along` — a fraction of its
  -- half-width, clear of the pinball planet's entry beam), coming
  -- straight down from EXIT_APPROACH above it; for a round planet,
  -- straight at its middle.
  --
  -- Each one leaves the expressway from whichever of its straights
  -- gets it there shortest with nothing in the way: off the flipper
  -- (turning him by at most EXIT_MAX_TURN), straight for the landmark
  -- (or the point above it, then down). Never from the gauntlet's
  -- straight, or too near either end of a straight (its corners'
  -- curves); and never so that its way out crosses or crowds the
  -- expressway's other straights or rails, the sun, the belt or
  -- another landmark.
  local EXIT_CURVE_RADIUS = 700 -- the curve down onto a rectangle's top
  local EXIT_APPROACH = 2600
  local EXIT_CLEARANCE = 1600  -- from the expressway's other straights and rails
  local EXIT_END_MARGIN = 1300 -- from either end of the straight it leaves
  local EXIT_LANDMARK_CLEARANCE = 500 -- from any other landmark's outline
  local EXIT_MAX_TURN = math.rad(110) -- the sharpest it can curve off the straight
  local EXIT_SAMPLE_STEP = 600 -- how finely each straight's tried for a place to leave from
  -- (Which landmarks: MapLayout.lua's expressway.exits.)
  local EXIT_TARGETS = {}
  for _, e in ipairs(layout.exits or {}) do
    local planet = Layout.planet(e.target)
    if planet then
      EXIT_TARGETS[#EXIT_TARGETS + 1] = { planet = planet, along = e.along }
    else
      print(string.format("Expressway: no landmark '%s' for an exit to — skipped.", tostring(e.target)))
    end
  end
  local _, beltOuterR = worldGen.beltRadii()
  local function pointSegDist(x, y, ax, ay, bx, by)
    local dx, dy = bx - ax, by - ay
    local lenSq = dx * dx + dy * dy
    local t = lenSq > 0 and math.max(0, math.min(1, ((x - ax) * dx + (y - ay) * dy) / lenSq)) or 0
    return math.sqrt((x - ax - dx * t) ^ 2 + (y - ay - dy * t) ^ 2)
  end
  local function segSegDist(a, b, c, d)
    local function cross(o, p, q) return (p[1] - o[1]) * (q[2] - o[2]) - (p[2] - o[2]) * (q[1] - o[1]) end
    if cross(a, b, c) * cross(a, b, d) < 0 and cross(c, d, a) * cross(c, d, b) < 0 then return 0 end
    return math.min(pointSegDist(a[1], a[2], c[1], c[2], d[1], d[2]), pointSegDist(b[1], b[2], c[1], c[2], d[1], d[2]),
      pointSegDist(c[1], c[2], a[1], a[2], b[1], b[2]), pointSegDist(d[1], d[2], a[1], a[2], b[1], b[2]))
  end
  -- How near the segment a to b comes to landmark p's own outline: a
  -- round one's circle; anything flat (a rounded rectangle, the dome)
  -- its box — the dome's reaching up over its bubble. (Sampled along
  -- the segment, which is plenty this far out.)
  local function segClearance(p, a, b)
    local len = math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
    if not p.halfWidth then
      return pointSegDist(p.pos.x, p.pos.y, a[1], a[2], b[1], b[2]) - (p.radius or 0)
    end
    local top = p.isSkyDome and (p.domeRadiusY or p.halfWidth) or p.halfHeight
    local best = math.huge
    for k = 0, math.max(1, math.ceil(len / 100)) do
      local u = k / math.max(1, math.ceil(len / 100))
      local x, y = a[1] + (b[1] - a[1]) * u, a[2] + (b[2] - a[2]) * u
      local ox = math.max(0, math.abs(x - p.pos.x) - p.halfWidth)
      local dy = y - p.pos.y
      local oy = dy < 0 and math.max(0, -dy - top) or math.max(0, dy - p.halfHeight)
      best = math.min(best, math.sqrt(ox * ox + oy * oy))
    end
    return best
  end
  -- Whether the legs of a would-be exit are clear. (Its first leg only
  -- from EXIT_CLEARANCE on: it starts right on the expressway — on
  -- piece `fromI` — and near that straight's own corners.)
  local function exitIsClear(points, fromI, target)
    for k = 1, #points - 1 do
      local a, b = points[k], points[k + 1]
      if k == 1 then
        local len = math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
        local u = math.min(1, EXIT_CLEARANCE / len)
        a = { a[1] + (b[1] - a[1]) * u, a[2] + (b[2] - a[2]) * u }
      end
      for i, pc in ipairs(expressway.pieces) do
        if pc.kind == "line" and i ~= fromI and segSegDist(a, b, pc.from, pc.to) < EXIT_CLEARANCE then return false, "the expressway itself" end
      end
      for _, rail in ipairs(expressway.rails) do
        if pointSegDist(rail.cx, rail.cy, a[1], a[2], b[1], b[2]) < rail.radius + EXIT_CLEARANCE then return false, "the expressway itself" end
      end
      for _, bp in ipairs(expressway.bumpers) do
        if pointSegDist(bp.x, bp.y, a[1], a[2], b[1], b[2]) < bp.radius + EXIT_CLEARANCE then return false, "the expressway itself" end
      end
      if pointSegDist(sunX, sunY, a[1], a[2], b[1], b[2]) < beltOuterR + 200 then return false, "the belt" end
      for _, p in ipairs(state.planetoids) do
        -- (Its own landmark only counts on the last leg — the one
        -- that's meant to hit it.)
        -- (Nor the spaceship: it's only parked there for now.)
        if (p ~= target or k < #points - 1) and not entryPlanets[p] and p.pos and not p.isSpaceship
            and segClearance(p, a, b) < EXIT_LANDMARK_CLEARANCE then
          return false, string.format("a landmark at (%.0f, %.0f)", p.pos.x, p.pos.y)
        end
      end
    end
    return true
  end
  state.expresswayExits = {}
  for _, spec in ipairs(EXIT_TARGETS) do
    local target = spec.planet
    if target then
      -- Where the route's aimed: straight at a round planet's middle;
      -- for a rounded rectangle, a point above its top, then down onto it.
      local tail
      -- (Cracked planets count as rounded rectangles to the collision
      -- code, but they're round — no halfWidth.)
      local flatTop = target.isRoundedRect and target.halfWidth
      if flatTop then
        local landX = target.pos.x + (spec.along or 0) * target.halfWidth
        local landY = target.pos.y - target.halfHeight
        tail = { { landX, landY - EXIT_APPROACH, radius = EXIT_CURVE_RADIUS }, { landX, landY } }
      else
        tail = { { target.pos.x, target.pos.y } }
      end
      local aimX, aimY = tail[1][1], tail[1][2]
      local best, nearestBlocker
      for i, pc in ipairs(expressway.pieces) do
        if pc.kind == "line" and not pc.gauntlet then
          local dx, dy = pc.dir[1], pc.dir[2]
          local len = math.sqrt((pc.to[1] - pc.from[1]) ^ 2 + (pc.to[2] - pc.from[2]) ^ 2)
          for s = EXIT_END_MARGIN, len - EXIT_END_MARGIN, EXIT_SAMPLE_STEP do
            -- (The flipper's here, at q.)
            local qx, qy = pc.from[1] + dx * s, pc.from[2] + dy * s
            local points = { { qx, qy } }
            for _, p in ipairs(tail) do points[#points + 1] = p end
            local length = math.sqrt((aimX - qx) ^ 2 + (aimY - qy) ^ 2)
            local ox, oy = (aimX - qx) / length, (aimY - qy) / length
            -- (Not too sharp a bounce off the straight; and coming down
            -- onto a rectangle's top, not up from below it, which would
            -- need a hairpin back down at the point above.)
            local tooSharp = math.acos(math.max(-1, math.min(1, ox * dx + oy * dy))) > EXIT_MAX_TURN
            local fromBelow = flatTop and oy < -0.3
            if not tooSharp and not fromBelow and (not best or length < best.length) then
              local clear, blocker = exitIsClear(points, i, target)
              if clear then
                best = { piece = i, points = points, length = length }
              elseif not nearestBlocker or length < nearestBlocker.length then
                nearestBlocker = { length = length, what = blocker }
              end
            end
          end
        end
      end
      if best then
        local exit = Cannon.newExit(expressway, best.piece, best.points, target)
        table.insert(state.cannons, exit)
        table.insert(state.expresswayExits, exit)
      else
        print(string.format("Expressway: no clear way off the expressway to the landmark at (%.0f, %.0f) — no exit made for it (in the way: %s).",
          target.pos.x, target.pos.y, nearestBlocker and nearestBlocker.what or "no straight lines up with it"))
      end
    end
  end

  -- A clear lane down every straight of every route (corner to corner —
  -- and, round the expressway, from its last corner back to its first),
  -- and round every rail and bumper (a loop's whole ring reaches well
  -- past its straight).
  -- (Added to what's there: the missile outposts' — see World.lua.)
  state.clearLanes = state.clearLanes or {}
  local isOurs = {}
  for p in pairs(entryPlanets) do isOurs[p] = true end
  local function segmentsOf(cannon)
    local route, segs = cannon.points, {}
    for i = 1, #route - 1 do segs[#segs + 1] = { route[i], route[i + 1] } end
    if cannon.closed then segs[#segs + 1] = { route[#route], route[1] } end
    return segs
  end
  for _, cannon in ipairs(state.cannons) do
    if cannon.ledge then isOurs[cannon.ledge] = true end
    for _, s in ipairs(segmentsOf(cannon)) do
      table.insert(state.clearLanes, { s[1][1], s[1][2], s[2][1], s[2][2], CLEAR_LANE_HALF_WIDTH })
    end
    -- (Rails and bumpers alike: a circle round each.)
    cannon.clearCircles = {}
    for _, rail in ipairs(cannon.rails) do table.insert(cannon.clearCircles, { rail.cx, rail.cy, rail.radius }) end
    for _, b in ipairs(cannon.bumpers) do table.insert(cannon.clearCircles, { b.x, b.y, b.radius }) end
    for _, c in ipairs(cannon.clearCircles) do
      table.insert(state.clearLanes, { c[1], c[2], c[1], c[2], c[3] + RAIL_CLEARANCE })
    end
  end

  -- Each route's own sanity check: nearest it comes to the sun (versus
  -- the belt's outer edge), and to every landmark that exists so far —
  -- down its straights, and round its rails and bumpers (each taken as
  -- its whole circle). The entry planet and its cannon don't count.
  local function nearestOnRoute(cannon, x, y)
    local best = math.huge
    for _, s in ipairs(segmentsOf(cannon)) do
      local ax, ay, bx, by = s[1][1], s[1][2], s[2][1], s[2][2]
      local dx, dy = bx - ax, by - ay
      local t = math.max(0, math.min(1, ((x - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy)))
      best = math.min(best, math.sqrt((x - (ax + dx * t)) ^ 2 + (y - (ay + dy * t)) ^ 2))
    end
    for _, c in ipairs(cannon.clearCircles) do
      local d = math.sqrt((x - c[1]) ^ 2 + (y - c[2]) ^ 2) - (c[3] + RAIL_CLEARANCE)
      best = math.min(best, math.max(0, d))
    end
    return best
  end
  local _, beltOuter = worldGen.beltRadii()
  -- (The exits were checked already, as they were laid out.)
  for n, cannon in ipairs(state.cannons) do if not cannon.isExit then
    local name = cannon.isTrack and "the expressway" or string.format("cannon %d", n)
    if nearestOnRoute(cannon, sunX, sunY) < beltOuter + CLEAR_LANE_HALF_WIDTH then
      print(string.format("Expressway: %s passes through the asteroid belt or the sun — move one of its corners.", name))
    end
    for _, p in ipairs(state.planetoids) do
      if not isOurs[p] then
        local reach = (p.radius or math.max(p.halfWidth or 0, p.halfHeight or 0)) + CLEAR_LANE_HALF_WIDTH
        if nearestOnRoute(cannon, p.pos.x, p.pos.y) < reach then
          print(string.format("Expressway: %s passes close to a landmark at (%.0f, %.0f).", name, p.pos.x, p.pos.y))
        end
      end
    end
  end end

  return entryPlanet and { planet = entryPlanet, cannon = entryCannon } or nil
end

return Expressway
