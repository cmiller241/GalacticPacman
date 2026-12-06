// tools/gen-rpg-tiles.mjs
//
// Paints the RPG planet's tileset (see lua/interiors/RpgInterior.lua):
// 32x32 pixel-art tiles, 8 to a row, written to img/rpg/tiles.png.
// Everything is drawn from code with a fixed seed, so running it again
// gives the same picture. No dependencies: the PNG is encoded by hand
// (node's zlib does the compressing).
//
//   node tools/gen-rpg-tiles.mjs
//
// The tile order here is the one RpgInterior.lua's TILES table indexes
// (from 0, left to right, top to bottom): keep the two in step.

import { writeFileSync, mkdirSync } from "node:fs";
import { deflateSync } from "node:zlib";
import { dirname, join } from "node:path";
import { buildHouseSheet } from "./rpg-voxel-houses.mjs";
import { fileURLToPath } from "node:url";

const T = 32;     // tile size, pixels
const COLS = 8;   // tiles per row in the atlas

// ---------------------------------------------------------------------
// A tiny pixel canvas
// ---------------------------------------------------------------------

function mulberry32(seed) {
  return function () {
    seed |= 0; seed = (seed + 0x6d2b79f5) | 0;
    let t = Math.imul(seed ^ (seed >>> 15), 1 | seed);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

const hex = (h, a = 255) => [parseInt(h.slice(1, 3), 16), parseInt(h.slice(3, 5), 16), parseInt(h.slice(5, 7), 16), a];

class Tile {
  // (size: pixels across; a tile unless it's something bigger, a house.)
  constructor(seed, size = T) {
    this.n = size;
    this.px = new Uint8ClampedArray(size * size * 4);
    this.rnd = mulberry32(seed * 9973 + 17);
  }
  // Blends color c (r, g, b, a) over the pixel at (x, y). Off the tile wraps
  // round (so ground textures tile seamlessly).
  set(x, y, c) {
    const n = this.n;
    x = ((Math.floor(x) % n) + n) % n; y = ((Math.floor(y) % n) + n) % n;
    const i = (y * n + x) * 4, a = c[3] / 255, p = this.px;
    const da = p[i + 3] / 255, oa = a + da * (1 - a);
    if (oa <= 0) return;
    for (let k = 0; k < 3; k++) p[i + k] = (c[k] * a + p[i + k] * da * (1 - a)) / oa;
    p[i + 3] = oa * 255;
  }
  // Like set, but nothing off the tile (for objects).
  put(x, y, c) {
    if (x < 0 || y < 0 || x >= this.n || y >= this.n) return;
    this.set(x, y, c);
  }
  fill(c) { for (let y = 0; y < this.n; y++) for (let x = 0; x < this.n; x++) this.set(x, y, c); }
  // A copy turned a quarter turn clockwise, `times` times.
  turned(times) {
    let src = this;
    for (let k = 0; k < times; k++) {
      const out = new Tile(0, src.n), n = src.n;
      for (let y = 0; y < n; y++) for (let x = 0; x < n; x++) {
        const i = (y * n + x) * 4, o = (x * n + (n - 1 - y)) * 4;
        for (let c = 0; c < 4; c++) out.px[o + c] = src.px[i + c];
      }
      src = out;
    }
    return src;
  }
  rect(x0, y0, w, h, c) { for (let y = y0; y < y0 + h; y++) for (let x = x0; x < x0 + w; x++) this.put(x, y, c); }
  // A filled ellipse (center cx, cy; radii rx, ry), optionally only where
  // pick(x, y) says.
  ellipse(cx, cy, rx, ry, c, pick) {
    for (let y = Math.floor(cy - ry); y <= Math.ceil(cy + ry); y++) {
      for (let x = Math.floor(cx - rx); x <= Math.ceil(cx + rx); x++) {
        const dx = (x + 0.5 - cx) / rx, dy = (y + 0.5 - cy) / ry;
        if (dx * dx + dy * dy <= 1 && (!pick || pick(x, y))) this.put(x, y, c);
      }
    }
  }
  disc(cx, cy, r, c, pick) { this.ellipse(cx, cy, r, r, c, pick); }
  // Speckles: n random pixels of color c.
  speckle(n, c, x0 = 0, y0 = 0, w = T, h = T) {
    for (let i = 0; i < n; i++) this.set(x0 + Math.floor(this.rnd() * w), y0 + Math.floor(this.rnd() * h), c);
  }
  // A ground texture: base color, then patches of the variants.
  ground(base, variants) {
    this.fill(base);
    for (const [c, n] of variants) this.speckle(n, c);
  }
  copyFrom(other) { this.px.set(other.px); return this; }
}

// ---------------------------------------------------------------------
// Palette
// ---------------------------------------------------------------------

const C = {
  outline: hex("#1b1b2a"),
  shadow: [10, 20, 20, 90],
  grass: hex("#4f9a3c"), grassLight: hex("#6cb84a"), grassDark: hex("#3d7f30"), grassDeep: hex("#2f6626"),
  dirt: hex("#a97c4f"), dirtLight: hex("#c39565"), dirtDark: hex("#8a6340"), pebble: hex("#d5c0a0"),
  sand: hex("#e3c77f"), sandLight: hex("#f0da9c"), sandDark: hex("#c9a95f"),
  snow: hex("#eef3fa"), snowShade: hex("#cfdcee"), snowDeep: hex("#b6c8e2"),
  ice: hex("#a6dcf0"), iceLight: hex("#dff5ff"), iceDark: hex("#7fc2df"),
  stone: hex("#8a8c96"), stoneLight: hex("#a3a6b0"), stoneDark: hex("#6c6e78"), mortar: hex("#55565f"),
  water: hex("#2f74c8"), waterLight: hex("#4f95e0"), waterDark: hex("#245ca6"), foam: hex("#d8f0ff"),
  lava: hex("#d8471a"), lavaLight: hex("#ffa22a"), lavaHot: hex("#ffe36a"), lavaDark: hex("#8f2410"),
  wood: hex("#9a6634"), woodLight: hex("#b88148"), woodDark: hex("#6e4522"),
  leaf: hex("#2f7a34"), leafLight: hex("#4ea047"), leafHi: hex("#78c45f"), leafDark: hex("#1f5626"),
  pine: hex("#24614a"), pineLight: hex("#33805f"), pineDark: hex("#173f31"),
  rock: hex("#8d8a86"), rockLight: hex("#b3afa8"), rockDark: hex("#625f5b"),
  cactus: hex("#4c9a52"), cactusLight: hex("#71bf6c"), cactusDark: hex("#33703a"),
  roof: hex("#b9443a"), roofLight: hex("#d9675a"), roofDark: hex("#842b25"),
  plaster: hex("#e9dcc0"), plasterDark: hex("#cdbb98"), glass: hex("#7ec4ea"), glassLight: hex("#c6ecff"),
  brick: hex("#6d5a6e"), brickLight: hex("#86718a"), brickDark: hex("#4a3c4c"),
  gold: hex("#f2c53d"), goldDark: hex("#b88a1e"),
  rune: hex("#c46cff"), runeLight: hex("#f0c8ff"),
  flowers: [hex("#f5e04a"), hex("#ff8fb2"), hex("#ffffff"), hex("#9ab8ff")],
};

// ---------------------------------------------------------------------
// Grounds
// ---------------------------------------------------------------------

function grass(t) {
  t.ground(C.grass, [[C.grassLight, 60], [C.grassDark, 70]]);
  // Little blade tufts.
  for (let i = 0; i < 9; i++) {
    const x = Math.floor(t.rnd() * T), y = Math.floor(t.rnd() * T);
    t.set(x, y, C.grassDeep); t.set(x + 1, y - 1, C.grassDark); t.set(x - 1, y - 1, C.grassDark);
    t.set(x, y - 1, C.grassLight);
  }
}
function flowers(t) {
  grass(t);
  for (let i = 0; i < 7; i++) {
    const x = 2 + Math.floor(t.rnd() * 28), y = 2 + Math.floor(t.rnd() * 28);
    const c = C.flowers[Math.floor(t.rnd() * C.flowers.length)];
    t.set(x, y - 1, c); t.set(x - 1, y, c); t.set(x + 1, y, c); t.set(x, y + 1, c);
    t.set(x, y, C.gold);
  }
}
function tallGrass(t) {
  grass(t);
  for (let i = 0; i < 14; i++) {
    const x = Math.floor(t.rnd() * T), y = 4 + Math.floor(t.rnd() * 26);
    for (let k = 0; k < 4; k++) { t.set(x - 2 + k * 0.5, y - k, C.grassDeep); t.set(x + 2 - k * 0.5, y - k, C.grassDeep); }
    t.set(x, y - 4, C.leafHi); t.set(x - 1, y - 3, C.grassLight); t.set(x + 1, y - 3, C.grassLight);
  }
}
function dirt(t) {
  t.ground(C.dirt, [[C.dirtLight, 70], [C.dirtDark, 70]]);
  for (let i = 0; i < 6; i++) {
    const x = Math.floor(t.rnd() * T), y = Math.floor(t.rnd() * T);
    t.set(x, y, C.pebble); t.set(x + 1, y, C.dirtLight); t.set(x, y + 1, C.dirtDark);
  }
}
function sand(t) {
  t.ground(C.sand, [[C.sandLight, 80], [C.sandDark, 50]]);
  // Wind ripples.
  for (let r = 0; r < 4; r++) {
    const y0 = 4 + r * 8 + Math.floor(t.rnd() * 3), x0 = Math.floor(t.rnd() * T);
    for (let k = 0; k < 12; k++) t.set(x0 + k, y0 + Math.round(Math.sin(k / 2) * 1), C.sandDark);
  }
}
function snow(t) {
  t.ground(C.snow, [[C.snowShade, 70], [hex("#ffffff"), 40]]);
  for (let i = 0; i < 5; i++) {
    const x = Math.floor(t.rnd() * T), y = Math.floor(t.rnd() * T);
    t.set(x, y, C.snowDeep); t.set(x + 1, y, C.snowShade);
  }
}
function stoneFloor(t) {
  t.fill(C.stone);
  t.speckle(80, C.stoneLight); t.speckle(70, C.stoneDark);
  // Four flagstones, offset like brickwork.
  for (let x = 0; x < T; x++) { t.set(x, 0, C.mortar); t.set(x, 16, C.mortar); }
  for (let y = 0; y < 16; y++) { t.set(0, y, C.mortar); t.set(16, y, C.mortar); }
  for (let y = 16; y < T; y++) { t.set(8, y, C.mortar); t.set(24, y, C.mortar); }
  // A highlight along each stone's top edge.
  for (let x = 1; x < T; x++) { if (x !== 16) t.set(x, 1, C.stoneLight); if (x !== 8 && x !== 24) t.set(x, 17, C.stoneLight); }
  // A crack.
  let cx = 20, cy = 4;
  for (let k = 0; k < 7; k++) { t.set(cx, cy, C.mortar); cx += t.rnd() < 0.5 ? 1 : 0; cy += 1; }
}
function ice(t) {
  t.ground(C.ice, [[C.iceLight, 40], [C.iceDark, 40]]);
  // Glints, diagonal streaks.
  for (let s = 0; s < 3; s++) {
    const x0 = Math.floor(t.rnd() * T), y0 = Math.floor(t.rnd() * T), len = 5 + Math.floor(t.rnd() * 6);
    for (let k = 0; k < len; k++) t.set(x0 + k, y0 - k, C.iceLight);
  }
  for (let s = 0; s < 2; s++) {
    const x0 = Math.floor(t.rnd() * T), y0 = Math.floor(t.rnd() * T);
    for (let k = 0; k < 6; k++) t.set(x0 + k, y0 + Math.floor(k / 2), C.iceDark);
  }
}
// Water, frame 0 or 1 (the waves shifted half a tile, for a slow shimmer).
function water(t, frame) {
  t.ground(C.water, [[C.waterDark, 60], [C.waterLight, 30]]);
  const rnd = mulberry32(4242);
  for (let i = 0; i < 7; i++) {
    const x0 = Math.floor(rnd() * T) + frame * 5, y0 = Math.floor(rnd() * T) + frame * 2;
    for (let k = 0; k < 5; k++) t.set(x0 + k, y0 + (k === 0 || k === 4 ? 1 : 0), C.waterLight);
    t.set(x0 + 2, y0 - 1 + frame, C.foam);
  }
}
function lava(t, frame) {
  t.ground(C.lava, [[C.lavaDark, 70], [C.lavaLight, 40]]);
  const rnd = mulberry32(777);
  for (let i = 0; i < 5; i++) {
    const x0 = Math.floor(rnd() * T), y0 = Math.floor(rnd() * T);
    const r = 2 + Math.floor(rnd() * 3) + frame;
    t.ellipse(x0, y0, r + 1, r, C.lavaLight);
    t.disc(x0, y0, Math.max(1, r - 1.5), C.lavaHot);
  }
  t.speckle(14, C.lavaDark);
}

// ---------------------------------------------------------------------
// Things on the ground
// ---------------------------------------------------------------------

const shadow = (t, cx, cy, rx, ry) => t.ellipse(cx, cy, rx, ry, C.shadow);

function tree(t) {
  grass(t);
  shadow(t, 18, 25, 13, 6);
  t.rect(14, 20, 4, 7, C.woodDark);
  t.rect(15, 20, 2, 6, C.wood);
  // The canopy: an outline, then dark, mid, light lumps, light from the top-left.
  t.disc(16, 13, 13, C.outline);
  t.disc(16, 13, 12, C.leafDark);
  t.disc(15, 12, 10.5, C.leaf);
  for (const [x, y, r] of [[11, 9, 4], [18, 8, 4], [13, 15, 4], [20, 14, 3.5]]) t.disc(x, y, r, C.leafLight);
  for (const [x, y] of [[10, 7], [17, 6], [12, 13], [19, 12], [11, 8]]) { t.put(x, y, C.leafHi); t.put(x + 1, y, C.leafHi); }
  t.speckle(12, C.leafDark, 6, 4, 20, 18);
}
function pine(t) {
  snow(t);
  shadow(t, 18, 26, 11, 5);
  // A top-down fir: a star of needle tiers, with snow caught on top.
  const cx = 16, cy = 14;
  for (let r = 13; r >= 3; r -= 3) {
    const col = r > 10 ? C.pineDark : r > 6 ? C.pine : C.pineLight;
    for (let a = 0; a < 360; a += 4) {
      const rad = a * Math.PI / 180, spike = r * (0.78 + 0.22 * Math.abs(Math.cos(rad * 4)));
      for (let k = 0; k <= spike; k++) t.put(cx + Math.cos(rad) * k, cy + Math.sin(rad) * k, col);
    }
  }
  for (const [x, y] of [[11, 8], [16, 5], [20, 9], [12, 14], [18, 13], [15, 10], [9, 12], [22, 15]]) {
    t.put(x, y, C.snow); t.put(x + 1, y, C.snowShade);
  }
  t.disc(cx, cy, 1.5, C.woodDark);
}
function rockOn(t, groundFn, light = C.rockLight, mid = C.rock, dark = C.rockDark) {
  groundFn(t);
  shadow(t, 18, 24, 12, 5);
  t.ellipse(16, 18, 12, 9, C.outline);
  t.ellipse(16, 18, 11, 8, dark);
  t.ellipse(15, 16, 9.5, 6.5, mid);
  t.ellipse(12, 14, 5, 3, light);
  t.put(10, 13, hex("#ffffff", 180)); t.put(11, 13, hex("#ffffff", 120));
  // A crack.
  for (let k = 0; k < 5; k++) t.put(19 + (k % 2), 14 + k, dark);
}
function snowRock(t) {
  rockOn(t, snow, C.rockLight, C.rock, C.rockDark);
  // Snow capping its top.
  t.ellipse(14, 12.5, 8, 3, C.snow);
  t.ellipse(13, 12, 5, 2, hex("#ffffff"));
}
function cactus(t) {
  sand(t);
  shadow(t, 18, 27, 9, 4);
  const body = (x, y, w, h) => {
    t.rect(x - 1, y - 1, w + 2, h + 2, C.outline);
    t.rect(x, y, w, h, C.cactus);
    t.rect(x + 1, y, 2, h, C.cactusLight);
    t.rect(x + w - 2, y, 1, h, C.cactusDark);
  };
  body(9, 10, 5, 8);    // left arm
  body(19, 7, 5, 9);    // right arm
  body(9, 16, 6, 4);
  body(18, 14, 6, 4);
  body(13, 4, 7, 23);   // trunk
  // Rounded tops (a pixel off each corner).
  for (const [x, y] of [[12, 3], [20, 3], [8, 9], [14, 9], [18, 6], [24, 6]]) t.put(x, y, [0, 0, 0, 0]);
  for (let y = 6; y < 26; y += 4) { t.put(14, y, C.sandLight); t.put(18, y + 2, C.sandLight); }
  t.disc(16.5, 4.5, 1.5, hex("#ff8fb2")); // a flower on top
  t.put(16, 4, C.gold);
}
function palm(t) {
  sand(t);
  shadow(t, 19, 24, 12, 5);
  // A bent trunk, drawn as bands.
  for (let k = 0; k < 12; k++) {
    const x = 14 + Math.sin(k / 4) * 2, y = 28 - k;
    t.rect(Math.round(x) - 1, y, 4, 1, k % 3 === 0 ? C.woodDark : C.wood);
  }
  // Fronds, radiating from the crown.
  const cx = 15, cy = 13;
  for (let f = 0; f < 7; f++) {
    const a = f / 7 * Math.PI * 2 + 0.3;
    for (let k = 0; k < 12; k++) {
      const droop = k * k * 0.03;
      const x = cx + Math.cos(a) * k, y = cy + Math.sin(a) * k * 0.7 + droop;
      t.put(x, y, C.leafDark); t.put(x, y - 1, k < 9 ? C.leafLight : C.leaf);
      if (k > 3 && k % 2 === 0) t.put(x + Math.sin(a) * 2, y - Math.cos(a) * 2 + 1, C.leaf);
    }
  }
  t.disc(cx, cy, 2.5, C.woodDark);
  t.put(cx - 1, cy + 2, hex("#5a3a1a")); t.put(cx + 1, cy + 2, hex("#5a3a1a")); // coconuts
}
// A fence post, on nothing (drawn over grass, with rails toward whichever
// neighbors are fences too: see fenceRail).
function fencePost(t) {
  shadow(t, 18, 23, 5, 2.5);
  t.rect(13, 7, 6, 16, C.outline);
  t.rect(14, 8, 4, 14, C.wood);
  t.rect(14, 8, 1, 14, C.woodLight);
  t.rect(13, 6, 6, 2, C.woodDark); // its cap
}
// Two rails from the middle out to one side ("n", "s", "w", "e"), on
// nothing: the fence's look is put together from its neighbors on screen.
function fenceRail(t, side) {
  if (side === "w" || side === "e") {
    const x0 = side === "w" ? 0 : 16;
    shadow(t, x0 + 8, 21, 9, 2);
    for (const y of [11, 17]) { t.rect(x0, y - 1, 16, 4, C.outline); t.rect(x0, y, 16, 2, C.woodLight); }
  } else {
    const y0 = side === "n" ? 0 : 16;
    for (const x of [12, 19]) { t.rect(x - 1, y0, 3, 16, C.outline); t.rect(x, y0, 1, 16, C.woodLight); }
    t.rect(21, y0, 2, 16, C.shadow);
  }
}
// The step up to a house's door, at the edge of the tile next to it (the
// house to the north of it; the others are this turned): worn
// flagstones and a doormat.
function doorstep(t) {
  t.rect(6, 0, 20, 10, C.outline);
  t.rect(7, 0, 18, 9, C.stoneLight);
  t.rect(7, 7, 18, 2, C.stoneDark);
  t.rect(16, 0, 1, 7, C.stoneDark);
  t.rect(10, 11, 12, 6, C.outline);
  t.rect(11, 12, 10, 4, hex("#9a3d33"));
  for (let x = 12; x < 21; x += 2) t.put(x, 13, hex("#c25a4c"));
}
// Blends color a toward b (f: 0..1).
function mix(a, b, f) { return [0, 1, 2].map((k) => a[k] + (b[k] - a[k]) * f).concat([255]); }
function brick(t) {
  t.fill(C.mortar);
  for (let row = 0; row < 4; row++) {
    const y0 = row * 8, off = row % 2 ? 8 : 0;
    for (let col = -1; col < 3; col++) {
      const x0 = col * 16 + off;
      t.rect(x0 + 1, y0 + 1, 14, 6, C.brick);
      t.rect(x0 + 1, y0 + 1, 14, 1, C.brickLight);
      t.rect(x0 + 1, y0 + 6, 14, 1, C.brickDark);
      t.speckle(3, C.brickDark, x0 + 2, y0 + 2, 12, 4);
    }
  }
  // Moss.
  t.speckle(10, hex("#5c7d48", 200), 0, 24, T, 8);
}
function bridge(t, vertical) {
  water(t, 0);
  // Planks across the way you walk, rope rails along the sides.
  for (let k = 0; k < 8; k++) {
    const c = k % 2 ? C.wood : C.woodLight;
    if (vertical) { t.rect(4, k * 4, 24, 3, c); t.rect(4, k * 4 + 3, 24, 1, C.woodDark); }
    else { t.rect(k * 4, 4, 3, 24, c); t.rect(k * 4 + 3, 4, 1, 24, C.woodDark); }
  }
  for (let k = 0; k < T; k++) {
    if (vertical) { t.set(4, k, C.woodDark); t.set(27, k, C.woodDark); }
    else { t.set(k, 4, C.woodDark); t.set(k, 27, C.woodDark); }
  }
  for (const p of [6, 22]) {
    if (vertical) { t.rect(2, p, 4, 4, C.woodDark); t.rect(26, p, 4, 4, C.woodDark); }
    else { t.rect(p, 2, 4, 4, C.woodDark); t.rect(p, 26, 4, 4, C.woodDark); }
  }
}
function chest(t) {
  stoneFloor(t);
  shadow(t, 17, 25, 12, 4);
  t.rect(5, 9, 22, 16, C.outline);
  t.rect(6, 10, 20, 14, C.wood);
  t.rect(6, 10, 20, 5, C.woodLight);   // the lid
  t.rect(6, 15, 20, 1, C.woodDark);
  for (const x of [8, 22]) t.rect(x, 10, 2, 14, C.goldDark);
  t.rect(14, 13, 4, 5, C.gold);
  t.put(15, 16, C.outline); t.put(16, 16, C.outline);
}
function chestOpen(t) {
  stoneFloor(t);
  shadow(t, 17, 25, 12, 4);
  t.rect(5, 13, 22, 12, C.outline);
  t.rect(6, 14, 20, 10, C.wood);
  t.rect(6, 14, 20, 3, C.outline);     // looking in: empty, dark
  t.rect(7, 15, 18, 1, C.woodDark);
  t.rect(5, 4, 22, 9, C.outline);      // the lid, swung up
  t.rect(6, 5, 20, 7, C.woodLight);
  for (const x of [8, 22]) { t.rect(x, 5, 2, 7, C.goldDark); t.rect(x, 17, 2, 7, C.goldDark); }
  t.speckle(4, C.gold, 9, 15, 14, 2);  // a few coins left glinting
}
function sign(t) {
  grass(t);
  shadow(t, 17, 26, 8, 3);
  t.rect(15, 16, 3, 11, C.woodDark);
  t.rect(5, 6, 22, 12, C.outline);
  t.rect(6, 7, 20, 10, C.woodLight);
  t.rect(6, 15, 20, 2, C.wood);
  // Lines of writing.
  t.rect(8, 9, 12, 1, C.woodDark); t.rect(8, 11, 15, 1, C.woodDark); t.rect(8, 13, 8, 1, C.woodDark);
}
function well(t) {
  grass(t);
  shadow(t, 18, 20, 14, 12);
  t.disc(16, 16, 13, C.outline);
  t.disc(16, 16, 12, C.stoneDark);
  t.disc(16, 16, 11, C.stone);
  for (let a = 0; a < 12; a++) {
    const r = a / 12 * Math.PI * 2;
    t.put(16 + Math.cos(r) * 10, 16 + Math.sin(r) * 10, C.mortar);
  }
  t.disc(15, 15, 10, C.stoneLight, (x, y) => (x - 16) * (x - 16) + (y - 16) * (y - 16) > 64 && y < 14);
  t.disc(16, 16, 7, C.outline);
  t.disc(16, 16, 6, C.waterDark);
  t.disc(15, 15, 2, C.waterLight);
  // The crossbeam and bucket.
  t.rect(2, 15, 28, 3, C.woodDark); t.rect(2, 15, 28, 1, C.woodLight);
  t.rect(14, 18, 5, 4, C.wood); t.rect(14, 18, 5, 1, C.woodLight);
}
function exitPad(t) {
  stoneFloor(t);
  // A magic circle: two rings, a star in it, runes round the edge.
  t.disc(16, 16, 14, C.outline);
  t.disc(16, 16, 13, hex("#3a2a52"));
  t.disc(16, 16, 12, C.rune, (x, y) => (x + 0.5 - 16) ** 2 + (y + 0.5 - 16) ** 2 > 100);
  t.disc(16, 16, 7, C.rune, (x, y) => (x + 0.5 - 16) ** 2 + (y + 0.5 - 16) ** 2 > 30);
  for (let p = 0; p < 5; p++) {
    const a = -Math.PI / 2 + p * 2 * Math.PI * 2 / 5, b = a + 2 * Math.PI * 2 / 5;
    for (let k = 0; k <= 20; k++) {
      const f = k / 20;
      t.put(16 + Math.cos(a) * 9 * (1 - f) + Math.cos(b) * 9 * f, 16 + Math.sin(a) * 9 * (1 - f) + Math.sin(b) * 9 * f, C.runeLight);
    }
  }
  for (let r = 0; r < 8; r++) {
    const a = r / 8 * Math.PI * 2;
    t.put(16 + Math.cos(a) * 11, 16 + Math.sin(a) * 11, C.runeLight);
  }
  t.disc(16, 16, 1.5, hex("#ffffff"));
}
// Foam along one edge of a water tile (side: "n", "s", "w", "e"), on
// nothing: drawn over water next to land.
function shore(t, side) {
  for (let k = 0; k < T; k++) {
    const wob = Math.round(Math.sin(k * 0.7) * 0.8 + 0.5);
    for (let d = 0; d < 4 + wob; d++) {
      const c = d < 2 ? C.foam : hex("#9fd0f5", 150 - d * 25);
      if (side === "n") t.set(k, d, c);
      if (side === "s") t.set(k, T - 1 - d, c);
      if (side === "w") t.set(d, k, c);
      if (side === "e") t.set(T - 1 - d, k, c);
    }
  }
}

// ---------------------------------------------------------------------
// The atlas, in TILES order (see RpgInterior.lua)
// ---------------------------------------------------------------------

const TILES = [
  grass, flowers, tallGrass, dirt, sand, snow, stoneFloor, ice,                       //  0-7
  (t) => water(t, 0), (t) => water(t, 1), (t) => lava(t, 0), (t) => lava(t, 1),        //  8-11
  (t) => bridge(t, true), (t) => bridge(t, false), exitPad, brick,                    // 12-15
  tree, pine, (t) => rockOn(t, grass), (t) => rockOn(t, sand), cactus, palm, fencePost, // 16-22
  (t) => fenceRail(t, "n"), (t) => fenceRail(t, "s"), (t) => fenceRail(t, "w"), (t) => fenceRail(t, "e"), // 23-26
  chest, sign, well, snowRock,                                                        // 27-30
  (t) => shore(t, "n"), (t) => shore(t, "s"), (t) => shore(t, "w"), (t) => shore(t, "e"), // 31-34
  chestOpen,                                                                          // 35
  // Doorsteps, by which side of them the house is: n, s, w, e (36-39).
  (t) => { doorstep(t); }, (t) => { doorstep(t); return t.turned(2); },
  (t) => { doorstep(t); return t.turned(3); }, (t) => { doorstep(t); return t.turned(1); },
];

const rows = Math.ceil(TILES.length / COLS);
const W = COLS * T, H = rows * T;
const image = new Uint8ClampedArray(W * H * 4);
TILES.forEach((paint, i) => {
  // (A painter may hand back a different tile: a turned copy.)
  const fresh = new Tile(i + 1);
  const t = paint(fresh) || fresh;
  const ox = (i % COLS) * T, oy = Math.floor(i / COLS) * T;
  for (let y = 0; y < T; y++) {
    image.set(t.px.subarray(y * T * 4, (y + 1) * T * 4), ((oy + y) * W + ox) * 4);
  }
});

// ---------------------------------------------------------------------
// PNG
// ---------------------------------------------------------------------

const CRC_TABLE = new Uint32Array(256).map((_, n) => {
  let c = n;
  for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
  return c >>> 0;
});
function crc32(buf) {
  let c = 0xffffffff;
  for (const b of buf) c = CRC_TABLE[(c ^ b) & 0xff] ^ (c >>> 8);
  return (c ^ 0xffffffff) >>> 0;
}
function chunk(type, data) {
  const len = Buffer.alloc(4); len.writeUInt32BE(data.length);
  const body = Buffer.concat([Buffer.from(type, "ascii"), data]);
  const crc = Buffer.alloc(4); crc.writeUInt32BE(crc32(body));
  return Buffer.concat([len, body, crc]);
}
function encodePng(pixels, w, h) {
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(w, 0); ihdr.writeUInt32BE(h, 4);
  ihdr[8] = 8; ihdr[9] = 6; // 8-bit RGBA
  const raw = Buffer.alloc(h * (w * 4 + 1));
  for (let y = 0; y < h; y++) {
    raw[y * (w * 4 + 1)] = 0;
    Buffer.from(pixels.buffer, y * w * 4, w * 4).copy(raw, y * (w * 4 + 1) + 1);
  }
  return Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    chunk("IHDR", ihdr), chunk("IDAT", deflateSync(raw, { level: 9 })), chunk("IEND", Buffer.alloc(0)),
  ]);
}

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const out = join(root, "img", "rpg", "tiles.png");
mkdirSync(dirname(out), { recursive: true });
writeFileSync(out, encodePng(image, W, H));
console.log(`wrote ${out} (${TILES.length} tiles, ${W}x${H})`);

// The houses: voxel models, each drawn four ways round, in their own sheet
// (img/rpg/houses.png: see tools/rpg-voxel-houses.mjs).
const sheet = buildHouseSheet(C, hex, mix);
const houses = sheet.pixels, HW = sheet.width, HOUSE = sheet.height;
const housesOut = join(root, "img", "rpg", "houses.png");
writeFileSync(housesOut, encodePng(houses, HW, HOUSE));
console.log(`wrote ${housesOut} (${sheet.count} houses x 4 ways, ${HW}x${HOUSE}, ${sheet.room}px above each footprint)`);

// `--preview <file>`: also copies 4x the size, to look at (transparent
// pixels on a checker, so the overlays show): the tiles, and the houses
// beside it (<file> with -houses before the .png).
function preview(pixels, w, h, file) {
  const S = 4, big = new Uint8ClampedArray(w * S * h * S * 4);
  for (let y = 0; y < h * S; y++) for (let x = 0; x < w * S; x++) {
    const i = (Math.floor(y / S) * w + Math.floor(x / S)) * 4, o = (y * w * S + x) * 4;
    const a = pixels[i + 3] / 255, bg = ((x >> 4) + (y >> 4)) % 2 ? 90 : 60;
    for (let k = 0; k < 3; k++) big[o + k] = pixels[i + k] * a + bg * (1 - a);
    big[o + 3] = 255;
  }
  writeFileSync(file, encodePng(big, w * S, h * S));
}
const at = process.argv.indexOf("--preview");
if (at > 0 && process.argv[at + 1]) {
  preview(image, W, H, process.argv[at + 1]);
  preview(houses, HW, HOUSE, process.argv[at + 1].replace(/\.png$/, "-houses.png"));
}
