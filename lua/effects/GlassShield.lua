-- lua/effects/GlassShield.lua
--
-- A glass shell around a rounded-rect planetoid (the RPG planet's: see
-- lua/levels/RpgPlanet.lua): a bright, slightly see-through rim on the
-- planet's own outline (the planet is built that much bigger than what's
-- inside, so he walks on the glass), and a faint sheen over everything
-- inside it: a soft highlight up at the top-left, the glass thickening
-- toward the rim, and a slow glint sweeping across now and then.
--
-- GlassShield.draw(planet, sheen): sheen 0..1 is how much of the sheen to
-- show (the rim always shows). Drawn in world space, under the camera.
-- GlassShield.use(halfW, halfH, corner, sheen) instead sets the shader up
-- for a mesh of the caller's own, whose texture coordinates run 0..1
-- across one face of the glass (the RPG cube's glass mid-turn, bent into
-- perspective: see RpgInterior:drawTurningGlass); setShader() after.

local GlassShield = {}

local shader, mesh

local function getShader()
  if shader then return shader end
  shader = love.graphics.newShader([[
    extern vec2 halfSize;   // the shell's half width/height, world units
    extern float corner;    // its corner radius
    extern float rimWidth;  // the rim's thickness
    extern float sheen;     // 0..1
    extern float time;

    // Signed distance to the rounded rect (negative inside).
    float sdRoundRect(vec2 p, vec2 b, float r) {
      vec2 q = abs(p) - b + vec2(r);
      return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
    }

    vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen) {
      vec2 p = (uv * 2.0 - 1.0) * halfSize;        // local, center 0
      float d = sdRoundRect(p, halfSize, corner);  // <= 0 inside
      float aa = 1.5;
      float inside = 1.0 - smoothstep(-aa, 0.0, d);
      if (inside <= 0.0) discard;

      // The rim: white, a little see-through, brightest at its outer edge.
      float rim = 1.0 - smoothstep(rimWidth - aa, rimWidth, -d);
      float rimA = rim * (0.45 + 0.30 * smoothstep(rimWidth, 0.0, -d));

      // The sheen.
      vec2 n = p / halfSize;                        // -1..1
      float depth = clamp(-d / (min(halfSize.x, halfSize.y) * 0.35), 0.0, 1.0);
      float fresnel = pow(1.0 - depth, 3.0) * 0.16; // thicker glass at the edge
      float spot = 1.0 - smoothstep(0.0, 0.75, length(n - vec2(-0.55, -0.6)));
      spot = spot * spot * 0.20;                    // the top-left highlight
      // Two thin diagonal streaks under the highlight.
      float diag = n.x + n.y;
      float streaks = (1.0 - smoothstep(0.0, 0.05, abs(diag + 0.85))) * 0.07
                    + (1.0 - smoothstep(0.0, 0.02, abs(diag + 0.62))) * 0.05;
      streaks *= 1.0 - smoothstep(0.2, 1.1, abs(n.x - n.y));
      // The glint: a soft band crossing every ~7 seconds.
      float sweep = mod(time / 7.0, 1.0) * 4.0 - 1.5;  // runs -1.5..2.5, shows -1..1
      float glint = (1.0 - smoothstep(0.0, 0.22, abs(diag * 0.5 - sweep))) * 0.10;
      float sheenA = (fresnel + spot + streaks + glint + 0.035) * sheen;

      float a = max(rimA, sheenA) * inside;
      vec3 tint = mix(vec3(0.82, 0.92, 1.0), vec3(1.0), rim);
      return vec4(tint, a) * color;
    }
  ]])
  return shader
end

local function getMesh()
  if mesh then return mesh end
  mesh = love.graphics.newMesh({
    { 0, 0, 0, 0 }, { 1, 0, 1, 0 }, { 1, 1, 1, 1 }, { 0, 1, 0, 1 },
  }, "fan", "static")
  return mesh
end

function GlassShield.use(hw, hh, corner, sheen, rimWidth)
  local s = getShader()
  s:send("halfSize", { hw, hh })
  s:send("corner", corner or 0)
  s:send("rimWidth", rimWidth or 4)
  s:send("sheen", sheen)
  s:send("time", love.timer.getTime())
  love.graphics.setShader(s)
end

function GlassShield.draw(planet, sheen, rimWidth)
  local hw, hh = planet.halfWidth, planet.halfHeight
  love.graphics.push("all")
  GlassShield.use(hw, hh, planet.cornerRadius, sheen, rimWidth)
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(getMesh(), planet.pos.x - hw, planet.pos.y - hh, 0, hw * 2, hh * 2)
  love.graphics.pop()
end

return GlassShield
