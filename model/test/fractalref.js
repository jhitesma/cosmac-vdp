// FRACTAL's arithmetic (web/examples/fractal.asm), for its test: 24-bit two's
// complement, 20 fraction bits; a square sums the partial products of the
// magnitude's bytes but m0 m0 and keeps bits 20-43, as the 1802 does.
// Not a test file itself: no tests here.
export const M24 = 0xFFFFFF;

export function sqr(v) {
  const m = v & 0x800000 ? (0x1000000 - v) & M24 : v;
  const m0 = m & 255, m1 = (m >> 8) & 255, m2 = m >>> 16;
  const acc = 2 * m0 * m1 * 2 ** 8 + (m1 * m1 + 2 * m0 * m2) * 2 ** 16 + 2 * m1 * m2 * 2 ** 24 + m2 * m2 * 2 ** 32;
  return Math.floor(acc / 2 ** 20) % 2 ** 24;
}

const out2 = v => (((v >>> 16) + 0x20) & 255) >= 0x40;      // outside [-2, 2)

export function iter(zx, zy, cx, cy, maxit) {
  let n = 0;
  for (;;) {
    if (out2(zx) || out2(zy)) return n;
    const x2 = sqr(zx), y2 = sqr(zy), u = (x2 + y2) & M24;
    if ((u >>> 16) >= 0x40) return n;
    n = (n + 1) & 255;
    if (n === maxit) return n;
    const s = sqr((zx + zy) & M24);
    zy = (s - u + cy) & M24;
    zx = (x2 - y2 + cx) & M24;
  }
}

// the main cardioid or the disc left of it, as the program tests them
export function inside(cx, cy) {
  const ry = ((cy >>> 16) + 11) & 255, rx = ((cx >>> 16) + 20) & 255;
  if (ry >= 22 || rx >= 26) return false;
  const y2 = sqr(cy);
  if (rx >= 8) {
    const u = (cx - 0x040000) & M24, w = sqr(u);
    const sv = ((((w + y2) & M24) * 2) + u) & M24;
    const r = (sqr(sv) - w - y2) & M24;
    return (r & 0x800000) !== 0 || r === 0;
  }
  if (ry < 7 || ry >= 15) return false;
  return ((sqr((cx + 0x100000) & M24) + y2) & M24) <= 0x010000;
}

// a view from its centre and a pixel's width: the columns' x, the rows' y
export function view(cx, cy, d) {
  const u = (d << 3) & M24, w = (u << 2) & M24, s = (w << 2) & M24;
  const x0 = (cx - s - w) & M24, y0 = (cy + s - u) & M24;
  return { d, xs: Array.from({ length: 320 }, (_, i) => (x0 + i * d) & M24),
           ys: Array.from({ length: 240 }, (_, j) => (y0 - j * d) & M24) };
}

export const colour = (n, maxit) => (n === maxit ? 0 : 1 + (n & 63));

export function mandel(v, x, y, maxit) {
  const cx = v.xs[x], cy = v.ys[y];
  if (inside(cx, cy)) return 0;
  return colour(iter(cx, cy, cx, cy, maxit), maxit);
}

export function julia(v, x, y, jx, jy, maxit) {
  return colour(iter(v.xs[x], v.ys[y], jx, jy, maxit), maxit);
}
