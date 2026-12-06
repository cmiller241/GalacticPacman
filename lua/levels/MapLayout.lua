-- lua/levels/MapLayout.lua
--
-- Where every hand-placed landmark sits, and the galactic expressway's
-- route. Written by tools/map-editor.html (open it in Chrome or Edge, or
-- run `node tools/serve.mjs` and go to
-- http://localhost:8080/tools/map-editor.html), but plain enough to edit
-- by hand. Read by lua/levels/Layout.lua, afresh every time the world is
-- built, so EXIT TO TITLE picks up a save without restarting the game.
--
-- Every position is in world units from the sun's centre: x to the right,
-- y DOWN the screen. (A cell is 3000 across; the belt runs from 6000 to
-- 9000 out.)
--
-- landmarks: each one's centre (the sky dome's: the middle of its deck).
-- outposts: the missile outposts, as many as are listed.
-- expressway.nodes: the corners of the loop of track round the sun, in
--   the order he rides them (the last joins back to the first). A node:
--     kind          "rail" (the default: a curved rail he rides round),
--                   "bumper" (a pinball bumper that bounces him onto the
--                   next straight), or "auto" (a rail, or a bumper where
--                   the turn's too sharp for a rail)
--     radius        a rail's curve radius (default 900)
--     bumperRadius  a bumper's radius (default 105)
--   and things on the straight leading INTO the node:
--     loops         that many loop-the-loops (loopRadius, default 550)
--     loopsFirst, loopGap, fling   a corkscrew: the loops packed at the
--                   straight's start, loopGap apart, flinging him off the
--                   last one
--     gauntlet      true: lined with asteroids he smashes through
--     pocket        { at, count, spacing, spread }: a zigzag of (3 or
--                   more) bumpers `at` of the way along it — the first
--                   and last on the straight's line, so adding or
--                   removing one doesn't change the rest of the route
--     entry         { at, inset, mount }: an entry planet `inset` in
--                   toward the sun from the point `at` of the way along
--                   it, its cannon firing out onto it (mount: degrees
--                   round the planet the cannon sits at, -90 the top;
--                   none, facing the straight). The first entry listed is
--                   the main one (START_AT = "expressway").
-- expressway.exits: the landmarks the expressway has an exit to (a
--   flipper across the track — see Expressway.lua, which works out
--   where it leaves from). along: for a flat-topped landmark, where on
--   its top he lands (a fraction of its half-width, -1 to 1).
-- transwarp: the transwarp highways (see lua/world/TransWarp.lua), each
--   { closed, points }: a smooth curve through its points, in the order
--   it flows (a loop unless closed = false). Optional: lanes (a list of
--   { offset, color = "blue"/"purple", speed }), waveAmplitude, waveLength.

return {
  landmarks = {
    dome = { x = 13080, y = -1500 },
    pinball = { x = -10396, y = 0 },
    water = { x = 10500, y = 10500 },
    water2 = { x = 12320, y = 11250 },
    smallWater1 = { x = 11670, y = 12300 },
    smallWater2 = { x = 12420, y = 12450 },
    smallWater3 = { x = 13220, y = 12150 },
    fisherman = { x = 12170, y = 9955.25 },
    cracked = { x = 18880, y = -1900 },
    tiled = { x = 18880, y = 1595.887 },
    beltLanding = { x = 9318.922, y = -568.684 },
    mining = { x = 9318.922, y = 331.316 },
    maze = { x = -6500, y = -8500 },
    tetris = { x = 6500, y = -8500 },
    zuma = { x = 13500, y = 4500 },
    rpg = { x = -6500, y = 8500 },
    spaceship = { x = 45500, y = 31400 },
  },
  outposts = {
    { x = 3327.856, y = 9143.209 },
    { x = -7453.612, y = 6254.323 },
    { x = 2518.309, y = -9398.458 },
  },
  expressway = {
    nodes = {
      { x = 0, y = -30000 },
      { x = 16197, y = -30462, entry = { at = 0.5, inset = 6500, mount = -90 } },
      { x = 21670, y = -16931, pocket = { at = 0.5, count = 5, spacing = 700, spread = 400 } },
      { x = 11758, y = -16793 },
      { x = 21879, y = -2300, pocket = { at = 0.45, count = 3, spacing = 800, spread = 350 } },
      { x = 32499, y = 5730, loops = 1 },
      { x = 22458, y = 17546 },
      { x = 15781, y = 32357, pocket = { at = 0.5, count = 5, spacing = 700, spread = 400 } },
      { x = -1082, y = 30981, loops = 5, loopRadius = 380, loopGap = 300, loopsFirst = true, fling = true },
      { x = 7120, y = 40377 },
      { x = -22522, y = 36042, loops = 2, entry = { at = 0.5, inset = 6500 } },
      { x = -27986, y = 17487, gauntlet = true },
      { x = -25747, y = 3619 },
      { x = -28661, y = -10432, pocket = { at = 0.5, count = 7, spacing = 650, spread = 380 } },
      { x = -37915, y = -6685 },
      { x = -28774, y = -27786, pocket = { at = 0.3, count = 3, spacing = 800, spread = 450 } },
      { x = -11987, y = -29670, pocket = { at = 0.55, count = 5, spacing = 700, spread = 420 } },
      { x = -15084, y = -19306 },
      { x = -5201, y = -20861 },
    },
    exits = {
      { target = "beltLanding" },
      { target = "fisherman", along = -0.3 },
      { target = "pinball", along = 0.3 },
    },
  },
  transwarp = {
    {
      closed = true,
      points = {
        { x = 41000, y = 19500 },
        { x = 45500, y = 19500 },
        { x = 50000, y = 19500 },
        { x = 53182, y = 20818 },
        { x = 54500, y = 24000 },
        { x = 53182, y = 27182 },
        { x = 50000, y = 28500 },
        { x = 45500, y = 28500 },
        { x = 41000, y = 28500 },
        { x = 37818, y = 27182 },
        { x = 36500, y = 24000 },
        { x = 37818, y = 20818 },
      },
    },
  },
}
