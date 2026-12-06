// tools/rpg-voxel-houses.mjs
//
// The RPG planet's houses (img/rpg/houses.png), built out of voxels and
// rendered four ways round, by tools/gen-rpg-tiles.mjs.
//
// Each house is a little 3D model on a grid of cubes, 48 x 48 of them
// across its three-tile (96-pixel) footprint, each cube 2 pixels: walls,
// windows, a door, a gable roof and a chimney. Since a face of the planet
// only ever turns in quarter turns, the game doesn't draw it in 3D: here
// it's turned to each of the four ways its door can face and drawn in a
// three-quarter view from the south (cube tops, and the sides facing
// south; up the screen is up), with the light always from the top left.
// The game picks the one for which way the door faces on screen (see
// RpgInterior:drawFace), so the house turns with the face, chimney and
// all, and is still always drawn the right way up.
//
// The sheet: a row per house (red clay, blue slate, thatch: RpgInterior's
// HOUSE_ROOFS order), a column per way its door faces (south, east, north,
// west). Each picture is 96 wide and 96 + room tall: its bottom 96 rows
// are its footprint, the room above for the walls and roof rising over the
// tiles behind it.

const N = 48;  // cubes across the footprint
const P = 2;   // pixels per cube (across, and up)
const FOOT = N * P;

// Where things are, in the model (door to the south, +y; ridge along x).
// Across, centered on the footprint; front to back, toward its front, so
// the door's near the step in front (which turns with it: the model's
// turned about the footprint's middle).
const WALL = { x0: 5, x1: 42, y0: 9, y1: 43 };
const WALL_TOP = 13;                       // walls' height, in cubes
const ROOF = { x0: 3, x1: 44, y0: 7, y1: 45 };
const ROOF_MID = (ROOF.y0 + ROOF.y1) / 2;
const ROOF_HALF = (ROOF.y1 - ROOF.y0) / 2;
const ROOF_PITCH = 0.45;                   // cubes up per cube in
const roofHeight = (y) => WALL_TOP + Math.round((ROOF_HALF - Math.abs(y - ROOF_MID)) * ROOF_PITCH);

// Toward the light: up and to the left on screen (and high above).
const LIGHT = (() => { const x = -0.6, y = -0.8, l = Math.hypot(x, y); return [x / l, y / l]; })();
const SHADOW_STEP = [-0.6, -0.8];          // a ground shadow's offset per cube of height

export function buildHouseSheet(C, hex, mix) {
  const shade = (c, f) => [c[0] * f, c[1] * f, c[2] * f];
  const STYLES = [
    { // red clay roof, white plaster walls, timber framing
      roof: C.roof, roofLight: C.roofLight, roofDark: C.roofDark,
      wall: (x, y, z, r) => mix(C.plaster, C.plasterDark, r * 0.35),
      timber: true,
    },
    { // blue slate roof, stone walls
      roof: hex("#5b6f9c"), roofLight: hex("#7f95c4"), roofDark: hex("#3e4c72"),
      wall: (x, y, z, r) => {
        // Courses of stone blocks, the joints darker.
        const along = x + y, course = Math.floor(z / 2);
        if (z % 2 === 1 && z < WALL_TOP - 1) return C.mortar;
        if ((along + course * 3) % 6 === 0) return C.mortar;
        return mix(C.stone, r > 0.5 ? C.stoneLight : C.stoneDark, Math.abs(r - 0.5));
      },
    },
    { // thatch roof, log walls
      roof: hex("#b38b48"), roofLight: hex("#d6b066"), roofDark: hex("#7f602d"),
      wall: (x, y, z, r) => (z % 2 ? mix(C.wood, C.woodDark, r * 0.4) : mix(C.woodLight, C.wood, r * 0.4)),
      shaggy: true,
    },
  ];

  // ----- The model: a voxel per (x, y, z), each { c: color, roofN: its roof slope's way } or undefined.
  function buildModel(style, seed) {
    let s = seed;
    const rnd = () => { s = (s * 16807) % 2147483647; return s / 2147483647; };
    const vox = new Map();
    const key = (x, y, z) => (z * N + y) * N + x;
    const set = (x, y, z, v) => vox.set(key(x, y, z), v);
    const get = (x, y, z) => vox.get(key(x, y, z));
    let topZ = 0;

    // Walls (solid inside, never seen), stone footing.
    for (let y = WALL.y0; y <= WALL.y1; y++) for (let x = WALL.x0; x <= WALL.x1; x++) {
      const gableTop = (x === WALL.x0 || x === WALL.x1) ? roofHeight(y) - 2 : WALL_TOP;
      for (let z = 0; z < gableTop; z++) {
        let c = z === 0 ? mix(C.stoneDark, C.stone, rnd()) : style.wall(x, y, z, rnd());
        if (style.timber) {
          const corner = (x === WALL.x0 || x === WALL.x1) && (y === WALL.y0 || y === WALL.y1);
          if (corner || z === WALL_TOP - 1 || z === 1) c = C.woodDark;
        }
        set(x, y, z, { c });
      }
    }
    // Windows (with frames, and a flower box under the south ones) and the door, on the walls.
    const window = (pts) => {
      for (const [x, y, z, frame] of pts) set(x, y, z, { c: frame ? C.woodDark : (z === 7 ? C.glassLight : C.glass) });
    };
    const winOnX = (x0, y) => { // a window across x, in the wall at row y
      const pts = [];
      for (let x = x0 - 1; x <= x0 + 4; x++) for (let z = 4; z <= 8; z++) {
        pts.push([x, y, z, x === x0 - 1 || x === x0 + 4 || z === 4 || z === 8]);
      }
      window(pts);
    };
    const winOnY = (x, y0) => {
      const pts = [];
      for (let y = y0 - 1; y <= y0 + 4; y++) for (let z = 4; z <= 8; z++) {
        pts.push([x, y, z, y === y0 - 1 || y === y0 + 4 || z === 4 || z === 8]);
      }
      window(pts);
    };
    winOnX(10, WALL.y1); winOnX(34, WALL.y1);
    winOnX(10, WALL.y0); winOnX(34, WALL.y0);
    winOnY(WALL.x0, 24); winOnY(WALL.x1, 24);
    // Flower boxes under the south windows.
    const FLOWERS = [hex("#e8536a"), hex("#f2c53d"), hex("#f0f0f0"), hex("#b06ae0")];
    for (const x0 of [10, 34]) for (let x = x0 - 1; x <= x0 + 4; x++) {
      set(x, WALL.y1 + 1, 3, { c: C.wood });
      set(x, WALL.y1 + 1, 4, { c: (x % 2) ? FLOWERS[(x >> 1) % FLOWERS.length] : C.leafLight });
    }
    // The door: planks in a dark frame, a gold knob, a step.
    for (let x = 21; x <= 26; x++) for (let z = 1; z <= 10; z++) {
      const frame = x === 21 || x === 26 || z === 10;
      set(x, WALL.y1, z, { c: frame ? C.woodDark : (x % 2 ? C.wood : C.woodLight) });
    }
    set(25, WALL.y1, 5, { c: C.gold });
    for (let x = 21; x <= 26; x++) set(x, WALL.y1 + 1, 0, { c: C.stoneLight });

    // The roof: two cubes thick, overhanging the walls; a ridge along the top.
    for (let y = ROOF.y0; y <= ROOF.y1; y++) {
      const h = roofHeight(y);
      const roofN = y < ROOF_MID ? [0, -1] : y > ROOF_MID ? [0, 1] : [0, 0];
      for (let x = ROOF.x0; x <= ROOF.x1; x++) {
        for (let z = h - 2; z < h; z++) {
          const r = rnd();
          // Rows of tiles (or straw) down the slope.
          const row = Math.abs(y - ROOF_MID) % 3;
          let c = row === 0 ? style.roofDark : style.roof;
          if (style.shaggy) c = mix(style.roof, r < 0.5 ? style.roofDark : style.roofLight, r * 0.6);
          else if (row !== 0 && (x + Math.floor(Math.abs(y - ROOF_MID) / 3) * 2) % 4 === 0) c = mix(c, style.roofDark, 0.35);
          set(x, y, z, { c, roofN });
        }
        topZ = Math.max(topZ, h);
      }
    }
    for (let x = ROOF.x0; x <= ROOF.x1; x++) {
      for (const y of [Math.floor(ROOF_MID), Math.ceil(ROOF_MID)]) {
        set(x, y, roofHeight(y), { c: style.shaggy ? style.roofDark : style.roofLight, roofN: [0, 0] });
      }
    }
    // The chimney, on the back slope.
    const chimneyTop = roofHeight(ROOF_MID) + 4;
    for (let y = 15; y <= 19; y++) for (let x = 31; x <= 35; x++) for (let z = WALL_TOP; z < chimneyTop; z++) {
      const top = z === chimneyTop - 1, hole = top && x > 31 && x < 35 && y > 15 && y < 19;
      set(x, y, z, { c: hole ? hex("#2a2a30") : top ? C.stoneLight : (z % 2 ? C.stone : mix(C.stone, C.stoneDark, 0.5)) });
    }
    topZ = Math.max(topZ, chimneyTop);
    return { get, vox, topZ };
  }

  // ----- Turned k quarter turns clockwise (as seen from above).
  function turned(model, k) {
    const out = new Map();
    for (const [key, v] of model.vox) {
      let x = key % N, y = Math.floor(key / N) % N;
      const z = Math.floor(key / (N * N));
      let n = v.roofN;
      for (let i = 0; i < k; i++) {
        [x, y] = [N - 1 - y, x];
        if (n) n = [-n[1], n[0]];
      }
      out.set((z * N + y) * N + x, n === v.roofN ? v : { c: v.c, roofN: n });
    }
    return { get: (x, y, z) => out.get((z * N + y) * N + x), topZ: model.topZ };
  }

  // How far above the footprint the tallest of them reaches, in pixels.
  const models = STYLES.map((st, i) => buildModel(st, 1234 + i * 777));
  let room = 0;
  for (const m of models) for (let k = 0; k < 4; k++) {
    const t = turned(m, k);
    for (let y = 0; y < N; y++) for (let x = 0; x < N; x++) for (let z = 0; z <= m.topZ; z++) {
      if (t.get(x, y, z)) room = Math.max(room, (z + 1) * P - y * P);
    }
  }
  room += 2;
  const W = FOOT, H = FOOT + room;

  // ----- Drawn, from the south and above.
  function render(model) {
    const px = new Uint8ClampedArray(W * H * 4);
    const solid = new Uint8Array(W * H);
    const put = (x, y, c, a = 255) => {
      if (x < 0 || y < 0 || x >= W || y >= H) return;
      const i = (y * W + x) * 4;
      px[i] = c[0]; px[i + 1] = c[1]; px[i + 2] = c[2]; px[i + 3] = a;
    };
    const rect = (x0, y0, w, h, c) => {
      for (let y = y0; y < y0 + h; y++) for (let x = x0; x < x0 + w; x++) {
        put(x, y, c); if (x >= 0 && y >= 0 && x < W && y < H) solid[y * W + x] = 1;
      }
    };
    const { get, topZ } = model;
    // The shadow it casts on the ground, down and to the right.
    for (let y = 0; y < N; y++) for (let x = 0; x < N; x++) {
      if (get(x, y, 0)) continue;
      let dark = false;
      for (let z = 1; z <= topZ && !dark; z++) {
        const sx = Math.round(x + SHADOW_STEP[0] * z), sy = Math.round(y + SHADOW_STEP[1] * z);
        if (sx >= 0 && sy >= 0 && sx < N && sy < N && get(sx, sy, z)) dark = true;
      }
      if (dark) for (let j = 0; j < P; j++) for (let i = 0; i < P; i++) put(x * P + i, y * P + room + j, [10, 20, 20], 80);
    }
    // Back to front, bottom to top: each cube's top, and its south side.
    for (let y = 0; y < N; y++) for (let z = 0; z <= topZ; z++) for (let x = 0; x < N; x++) {
      const v = get(x, y, z);
      if (!v) continue;
      const tilt = v.roofN ? 1 + 0.12 * (v.roofN[0] * LIGHT[0] + v.roofN[1] * LIGHT[1]) : 1;
      const sx = x * P, top = y * P + room - (z + 1) * P;
      if (!get(x, y, z + 1)) rect(sx, top, P, P, shade(v.c, Math.min(1.15, tilt)));
      if (!get(x, y + 1, z)) {
        // (Darker under the eaves: roof just above and in front.)
        const eave = !v.roofN && (get(x, y + 1, z + 1) || get(x, y + 2, z + 2) || get(x, y + 1, z + 2));
        const f = (v.roofN ? 0.86 : 0.76) * (eave ? 0.72 : 1);
        rect(sx, top + P, P, P, shade(v.c, f));
      }
    }
    // An outline round it all (over the shadow, not the ground).
    const edge = [];
    for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
      if (solid[y * W + x]) continue;
      const near = (x > 0 && solid[y * W + x - 1]) || (x < W - 1 && solid[y * W + x + 1]) ||
        (y > 0 && solid[(y - 1) * W + x]) || (y < H - 1 && solid[(y + 1) * W + x]);
      if (near) edge.push([x, y]);
    }
    for (const [x, y] of edge) put(x, y, C.outline);
    return px;
  }

  // The sheet: a row per house, a column per way its door faces.
  const DOOR_SIDES = ["s", "e", "n", "w"];
  const TURNS = { s: 0, w: 1, n: 2, e: 3 }; // (quarter turns clockwise that put the door there)
  const SW = W * DOOR_SIDES.length, SH = H * models.length;
  const sheet = new Uint8ClampedArray(SW * SH * 4);
  models.forEach((m, row) => DOOR_SIDES.forEach((side, col) => {
    const px = render(turned(m, TURNS[side]));
    for (let y = 0; y < H; y++) sheet.set(px.subarray(y * W * 4, (y + 1) * W * 4), ((row * H + y) * SW + col * W) * 4);
  }));
  return { pixels: sheet, width: SW, height: SH, room, count: models.length };
}
