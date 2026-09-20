#!/usr/bin/env python3
"""Writes a binary STL of a molar-like tooth (rounded crown with cusps + two tapered roots), in mm.

Synthetic test data only: no patient data. Usage:
    python tool/generate_sample_tooth_stl.py out.stl [resolution]
resolution 24 -> ~4 k triangles (test fixture); 250 -> ~500 k triangles (performance check).
"""
import math, struct, sys

def crown_point(u, v):
    """u in [0, 2pi) around, v in [0, pi] from the top to the bottom. Superellipsoid with cusps."""
    e = 0.55
    def sgn_pow(x, p):
        return math.copysign(abs(x) ** p, x)
    cx = sgn_pow(math.sin(v), e) * sgn_pow(math.cos(u), e)
    cy = sgn_pow(math.sin(v), e) * sgn_pow(math.sin(u), e)
    cz = sgn_pow(math.cos(v), e)
    x, y, z = 5.2 * cx, 4.8 * cy, 3.6 * cz
    if z > 0:  # occlusal surface: four cusps and a central groove
        z += 0.9 * max(0.0, math.sin(x * 0.9) * math.sin(y * 0.9)) - 0.5 * math.exp(-(x * x + y * y) / 3.0)
    return (x, y, z + 3.6)

def root_point(u, t, cx, cy, r0, length):
    """Tapered cone hanging below the crown: t in [0,1] from the crown (0) to the tip (1)."""
    r = r0 * (1 - t) ** 0.8 + 0.15
    return (cx + r * math.cos(u) - 0.6 * t * cx, cy + r * math.sin(u), 0.4 - length * t)

def grid(fn, nu, nv, closed_u=True):
    pts = [[fn(2 * math.pi * i / nu, j / nv) for j in range(nv + 1)] for i in range(nu)]
    tris = []
    for i in range(nu):
        i2 = (i + 1) % nu
        for j in range(nv):
            a, b, c, d = pts[i][j], pts[i2][j], pts[i2][j + 1], pts[i][j + 1]
            tris.append((a, b, c)); tris.append((a, c, d))
    return tris

def main():
    out = sys.argv[1]
    res = int(sys.argv[2]) if len(sys.argv) > 2 else 24
    tris = []
    tris += grid(lambda u, v: crown_point(u, math.pi * v), res * 2, res)
    for cx, cy in ((-2.2, 0.0), (2.2, 0.0)):
        # shift so the root joins the crown's underside
        tris += grid(lambda u, t, cx=cx, cy=cy: root_point(u, t, cx, cy, 2.0, 11.0), res, max(4, res // 2))
    with open(out, 'wb') as f:
        f.write(b'synthetic sample tooth - test data' .ljust(80, b' '))
        f.write(struct.pack('<I', len(tris)))
        for a, b, c in tris:
            ux, uy, uz = b[0]-a[0], b[1]-a[1], b[2]-a[2]
            vx, vy, vz = c[0]-a[0], c[1]-a[1], c[2]-a[2]
            n = (uy*vz-uz*vy, uz*vx-ux*vz, ux*vy-uy*vx)
            l = math.sqrt(sum(k*k for k in n)) or 1.0
            f.write(struct.pack('<12fH', n[0]/l, n[1]/l, n[2]/l, *a, *b, *c, 0))
    print(f'{out}: {len(tris)} triangles, {84 + 50*len(tris)} bytes')

main()
