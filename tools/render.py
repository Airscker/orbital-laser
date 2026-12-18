#!/usr/bin/env python3
"""Renders the Orbital Laser art from scratch: cannon sprites, beam, impact, reticles, icons,
technology art and thumbnail.

A small numpy ray-caster with analytic primitives (boxes, cylinders, cones, spheres) and Factorio's
camera: an oblique projection where ground tiles stay square and height rises up the screen, a
warm key light from the upper left, cool ambient, self-shadowing, a separate cast-shadow layer and
an additive glow layer. Output follows vanilla conventions: high-resolution sprites at 64 px per
tile (used with scale 0.5), frame sheets 8 frames wide, plain square icons.

    python3 tools/render.py [--mod MOD_DIR] [--frames N] [--preview]
"""
import argparse
import math
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
ap = argparse.ArgumentParser()
ap.add_argument("--mod", default=os.path.join(HERE, "..", "orbital-laser"))
ap.add_argument("--frames", type=int, default=16)
ap.add_argument("--preview", action="store_true", help="only render a frame-0 preview of the cannon")
ap.add_argument("--only", default=None, help="cannon, effects or art")
ARGS = ap.parse_args()
MOD = os.path.abspath(ARGS.mod)

K = 1.0                        # screen rise per unit of height
PPT = 64                       # pixels per tile (hr)
SS = 2                         # supersampling
INF = np.float32(1e9)
EPS = 1e-4


def norm(v):
    v = np.asarray(v, np.float64)
    return v / np.linalg.norm(v)


SUN = norm((-0.70, -0.55, 0.85))            # direction towards the sun
VIEW = norm((0.0, K, 1.0))                  # direction towards the camera
HALF = norm(SUN + VIEW)
SUN_COL = np.array([1.00, 0.95, 0.86])
SKY_COL = np.array([0.70, 0.75, 0.86])

# ----------------------------------------------------------------------------------------------
# Noise and palette
# ----------------------------------------------------------------------------------------------
_rng = np.random.default_rng(7)


def _noise_tex(size, blur):
    img = Image.fromarray((_rng.random((size, size)) * 255).astype(np.uint8))
    a = np.asarray(img.filter(ImageFilter.GaussianBlur(blur)), np.float32) / 255
    return (a - a.mean()) / (a.std() + 1e-6)


NOISE_FINE = _noise_tex(512, 1.2)
NOISE_COARSE = _noise_tex(512, 7)


def sample(tex, a, b, scale):
    i = (np.floor(a * scale).astype(np.int64)) % tex.shape[0]
    j = (np.floor(b * scale).astype(np.int64)) % tex.shape[1]
    return tex[i, j]


def surface_coords(P, N):
    """Two coordinates spanning the surface, for texturing."""
    top = np.abs(N[:, 2]) > 0.7
    a = np.where(top, P[:, 0], P[:, 0] + P[:, 1] * 0.7)
    b = np.where(top, P[:, 1], P[:, 2] * 1.3 + P[:, 1] * 0.3)
    return a, b


def c(*rgb):
    return np.array(rgb, np.float64) / 255


STEEL = c(172, 168, 152)
STEEL_DARK = c(104, 104, 98)
GUNMETAL = c(74, 76, 80)
BED = c(34, 32, 40)
RUST = c(132, 86, 52)
HAZARD = c(206, 162, 40)
COPPER = c(188, 112, 62)
BRASS = c(176, 146, 72)
LASER = c(255, 64, 40)
LASER_HOT = c(255, 190, 140)
LASER_DEEP = c(150, 20, 16)
LENS = c(60, 22, 26)


def mat_metal(base, seams=0.5, rust=0.25, grime=0.10, spec=0.35, gloss=24):
    """Painted metal with panel seams, rivets, grime and rust towards the bottom."""
    def shade(P, N, frame):
        a, b = surface_coords(P, N)
        col = np.tile(base, (len(P), 1))
        n1 = sample(NOISE_FINE, a, b, 96)
        n2 = sample(NOISE_COARSE, a, b, 40)
        col *= (1 + grime * 0.6 * n1 + grime * n2)[:, None]
        if seams:
            fa, fb = (a * 2 / seams) % 1, (b * 2 / seams) % 1
            seam = ((fa < 0.025) | (fb < 0.025))
            col[seam] *= 0.62
            hi = ((fa > 0.025) & (fa < 0.05)) | ((fb > 0.025) & (fb < 0.05))
            col[hi] *= 1.12
            rivet = ((np.abs(fa - 0.09) < 0.022) & ((fb % 0.25) < 0.05))
            col[rivet] *= 0.55
        if rust:
            low = np.clip(1 - P[:, 2] / 0.6, 0, 1)
            amt = np.clip((n2 * 0.5 + 0.2) + low * 0.6, 0, 1) * rust
            col = col * (1 - amt[:, None]) + RUST * amt[:, None]
        return np.clip(col, 0, 1)
    shade.spec, shade.gloss = spec, gloss
    return shade


def mat_hazard(P, N, frame):
    a, b = surface_coords(P, N)
    stripe = ((a + b) * 3.2) % 1 < 0.5
    col = np.where(stripe[:, None], HAZARD, c(36, 34, 30))
    col = col * (1 + 0.08 * sample(NOISE_FINE, a, b, 96))[:, None]
    return np.clip(col, 0, 1)


mat_hazard.spec, mat_hazard.gloss = 0.2, 16


def mat_flat(rgb, spec=0.25, gloss=20, noise=0.05):
    def shade(P, N, frame):
        a, b = surface_coords(P, N)
        col = np.tile(rgb, (len(P), 1)) * (1 + noise * sample(NOISE_FINE, a, b, 96))[:, None]
        return np.clip(col, 0, 1)
    shade.spec, shade.gloss = spec, gloss
    return shade


def mat_copper_coil(P, N, frame):
    band = (P[:, 2] * 22) % 1 < 0.72
    col = np.where(band[:, None], COPPER, c(70, 40, 24))
    return np.clip(col * (1 + 0.06 * sample(NOISE_FINE, P[:, 0], P[:, 2], 80))[:, None], 0, 1)


mat_copper_coil.spec, mat_copper_coil.gloss = 0.7, 30


# ----------------------------------------------------------------------------------------------
# Primitives
# ----------------------------------------------------------------------------------------------
class Prim:
    def __init__(self, kind, p, mat=None, emit=None, glass=None, shadow=True):
        self.kind, self.p, self.mat, self.emit, self.glass, self.casts = kind, p, mat, emit, glass, shadow


def Box(lo, hi, **kw): return Prim("box", (np.array(lo, float), np.array(hi, float)), **kw)
def VCyl(cx, cy, r, z0, z1, **kw): return Prim("vcyl", (cx, cy, r, z0, z1), **kw)
def XCyl(cy, cz, r, x0, x1, **kw): return Prim("xcyl", (cy, cz, r, x0, x1), **kw)
def YCyl(cx, cz, r, y0, y1, **kw): return Prim("ycyl", (cx, cz, r, y0, y1), **kw)
def Sphere(cx, cy, cz, r, **kw): return Prim("sphere", (np.array([cx, cy, cz], float), r), **kw)
def Cone(cx, cy, r0, r1, z0, z1, **kw): return Prim("cone", (cx, cy, r0, r1, z0, z1), **kw)


def _quad(a, b, cc):
    disc = b * b - 4 * a * cc
    ok = disc >= 0
    sq = np.sqrt(np.where(ok, disc, 0))
    a_safe = np.where(np.abs(a) < 1e-12, 1e-12, a)
    return ok, (-b - sq) / (2 * a_safe), (-b + sq) / (2 * a_safe)


def intersect(pr, O, D):
    """Returns (t, normal) for rays O + tD; t = INF on miss."""
    n = len(O)
    D = np.broadcast_to(D, O.shape)
    t = np.full(n, INF)
    Nn = np.zeros((n, 3))
    if pr.kind == "box":
        lo, hi = pr.p
        Ds = np.where(np.abs(D) < 1e-9, 1e-9, D)
        t1, t2 = (lo - O) / Ds, (hi - O) / Ds
        tmin, tmax = np.minimum(t1, t2), np.maximum(t1, t2)
        tnear, tfar = tmin.max(1), tmax.min(1)
        hit = (tnear <= tfar) & (tnear > EPS)
        axis = tmin.argmax(1)
        t[hit] = tnear[hit]
        idx = np.nonzero(hit)[0]
        Nn[idx, axis[idx]] = -np.sign(Ds[idx, axis[idx]])
        return t, Nn
    if pr.kind in ("vcyl", "xcyl", "ycyl"):
        if pr.kind == "vcyl":
            cx, cy, r, z0, z1 = pr.p; ax, i, j = 2, 0, 1; c0, c1 = cx, cy
        elif pr.kind == "xcyl":
            cy, cz, r, z0, z1 = pr.p; ax, i, j = 0, 1, 2; c0, c1 = cy, cz
        else:
            cx, cz, r, z0, z1 = pr.p; ax, i, j = 1, 0, 2; c0, c1 = cx, cz
        pi, pj = O[:, i] - c0, O[:, j] - c1
        a = D[:, i] ** 2 + D[:, j] ** 2
        b = 2 * (pi * D[:, i] + pj * D[:, j])
        cc = pi ** 2 + pj ** 2 - r * r
        ok, ta, _ = _quad(a, b, cc)
        za = O[:, ax] + ta * D[:, ax]
        side = ok & (ta > EPS) & (za >= z0) & (za <= z1) & (a > 1e-12)
        t = np.where(side, ta, INF)
        Pi, Pj = pi + ta * D[:, i], pj + ta * D[:, j]
        Nn[:, i], Nn[:, j] = Pi / r, Pj / r
        for zc, sgn in ((z1, 1), (z0, -1)):
            Dz = np.where(np.abs(D[:, ax]) < 1e-9, 1e-9, D[:, ax])
            tc = (zc - O[:, ax]) / Dz
            qi, qj = pi + tc * D[:, i], pj + tc * D[:, j]
            cap = (tc > EPS) & (qi ** 2 + qj ** 2 <= r * r) & (tc < t)
            t = np.where(cap, tc, t)
            Nn[cap] = 0
            Nn[cap, ax] = sgn
        Nn[t >= INF] = 0
        return t, Nn
    if pr.kind == "sphere":
        C, r = pr.p
        L = O - C
        a = (D * D).sum(1)
        b = 2 * (L * D).sum(1)
        cc = (L * L).sum(1) - r * r
        ok, ta, _ = _quad(a, b, cc)
        hit = ok & (ta > EPS)
        t = np.where(hit, ta, INF)
        P = O + ta[:, None] * D
        Nn = np.where(hit[:, None], (P - C) / r, 0)
        return t, Nn
    if pr.kind == "cone":
        cx, cy, r0, r1, z0, z1 = pr.p
        s = (r1 - r0) / (z1 - z0)
        px, py = O[:, 0] - cx, O[:, 1] - cy
        R0 = r0 + s * (O[:, 2] - z0)
        a = D[:, 0] ** 2 + D[:, 1] ** 2 - (s * D[:, 2]) ** 2
        b = 2 * (px * D[:, 0] + py * D[:, 1] - R0 * s * D[:, 2])
        cc = px ** 2 + py ** 2 - R0 ** 2
        ok, ta, tb = _quad(a, b, cc)
        best = np.full(n, INF)
        for tt in (np.minimum(ta, tb), np.maximum(ta, tb)):
            z = O[:, 2] + tt * D[:, 2]
            R = r0 + s * (z - z0)
            good = ok & (tt > EPS) & (z >= z0) & (z <= z1) & (R >= 0) & (tt < best)
            best = np.where(good, tt, best)
        P = O + best[:, None] * D
        R = r0 + s * (P[:, 2] - z0)
        g = np.stack([P[:, 0] - cx, P[:, 1] - cy, -R * s], 1)
        Nn = g / (np.linalg.norm(g, axis=1, keepdims=True) + 1e-9)
        Dz = np.where(np.abs(D[:, 2]) < 1e-9, 1e-9, D[:, 2])
        tc = (z1 - O[:, 2]) / Dz
        qx, qy = px + tc * D[:, 0], py + tc * D[:, 1]
        cap = (tc > EPS) & (qx ** 2 + qy ** 2 <= r1 * r1) & (tc < best)
        best = np.where(cap, tc, best)
        Nn[cap] = (0, 0, 1)
        Nn[best >= INF] = 0
        return best, Nn
    raise ValueError(pr.kind)


# ----------------------------------------------------------------------------------------------
# Renderer
# ----------------------------------------------------------------------------------------------
def camera_rays(u0, u1, v0, v1, ppt):
    w, h = int(round((u1 - u0) * ppt)), int(round((v1 - v0) * ppt))
    us = u0 + (np.arange(w) + 0.5) / ppt
    vs = v0 + (np.arange(h) + 0.5) / ppt
    U, V = np.meshgrid(us, vs)
    Z0 = 8.0
    O = np.stack([U.ravel(), V.ravel() + K * Z0, np.full(U.size, Z0)], 1)
    D = np.array([0.0, -K, -1.0])
    return O, D, w, h


def render(prims, frame, bounds, ppt, effects=None):
    """Returns colour (h,w,4) floats premultiplied, glow (h,w,4), at supersampled resolution."""
    u0, u1, v0, v1 = bounds
    O, D, w, h = camera_rays(u0, u1, v0, v1, ppt)
    n = len(O)
    opaque = [p for p in prims if p.glass is None]
    glass = [p for p in prims if p.glass is not None]

    tbest = np.full(n, INF); nbest = np.zeros((n, 3)); ibest = np.full(n, -1)
    for k, pr in enumerate(opaque):
        t, Nn = intersect(pr, O, D)
        better = t < tbest
        tbest = np.where(better, t, tbest); ibest = np.where(better, k, ibest)
        nbest[better] = Nn[better]
    hit = tbest < INF
    P = O + np.where(hit, tbest, 0)[:, None] * D

    col = np.zeros((n, 3)); glow = np.zeros((n, 3))
    idx = np.nonzero(hit)[0]
    Ph, Nh = P[idx], nbest[idx]
    # Self shadowing: march towards the sun.
    lit = np.ones(len(idx))
    So = Ph + Nh * 2e-3
    for pr in opaque:
        if not pr.casts:
            continue
        t, _ = intersect(pr, So, SUN)
        lit = np.where(t < INF, 0.0, lit)
    diff = np.clip(Nh @ SUN, 0, 1) * lit
    sky = 0.55 + 0.45 * np.clip(Nh[:, 2], 0, 1)
    ao = np.where(Nh[:, 2] < 0.6, 0.62 + 0.38 * np.clip(Ph[:, 2] / 0.45, 0, 1), 1.0)
    base = np.zeros((len(idx), 3)); spec = np.zeros(len(idx)); emit = np.zeros((len(idx), 3))
    for k, pr in enumerate(opaque):
        sel = ibest[idx] == k
        if not sel.any():
            continue
        if pr.mat is not None:
            base[sel] = pr.mat(Ph[sel], Nh[sel], frame)
            s = np.clip(Nh[sel] @ HALF, 0, 1) ** getattr(pr.mat, "gloss", 20)
            spec[sel] = s * getattr(pr.mat, "spec", 0.3) * lit[sel]
        if pr.emit is not None:
            emit[sel] = pr.emit(Ph[sel], Nh[sel], frame)
    shaded = base * (SKY_COL * 0.58 * sky[:, None] + SUN_COL * 0.92 * diff[:, None]) * ao[:, None]
    shaded += spec[:, None] * SUN_COL
    col[idx] = shaded + emit * 0.85
    glow[idx] = emit
    alpha = hit.astype(np.float64)

    # Part outlines and top-edge bevel highlights, like hand-painted sprites.
    ids = ibest.reshape(h, w)
    nz = nbest[:, 2].reshape(h, w)
    edge = np.zeros((h, w), bool)
    edge[:, 1:] |= ids[:, 1:] != ids[:, :-1]
    edge[1:, :] |= ids[1:, :] != ids[:-1, :]
    crease = np.zeros((h, w), bool)
    crease[1:, :] |= (nz[1:, :] < 0.5) & (nz[:-1, :] > 0.8) & (ids[1:, :] == ids[:-1, :])
    c2 = col.reshape(h, w, 3)
    c2[edge & (ids >= 0)] *= 0.62
    c2[crease] = np.clip(c2[crease] * 1.35 + 0.04, 0, 1)
    col = c2.reshape(n, 3)

    # Glass: blended over what is behind it, with a strong sheen.
    for pr in glass:
        t, Nn = intersect(pr, O, D)
        front = (t < tbest)
        if not front.any():
            continue
        tint, a = pr.glass
        g_idx = np.nonzero(front)[0]
        Ng = Nn[g_idx]
        fres = 0.25 + 0.75 * (1 - np.clip(np.abs(Ng @ VIEW), 0, 1)) ** 3
        sheen = np.clip(Ng @ HALF, 0, 1) ** 40 * 0.9
        aa = np.clip(a + fres * 0.35, 0, 0.9)
        col[g_idx] = col[g_idx] * (1 - aa[:, None]) + (tint * (0.6 + 0.5 * np.clip(Ng @ SUN, 0, 1)[:, None])) * aa[:, None] + sheen[:, None]
        alpha[g_idx] = np.maximum(alpha[g_idx], aa)
        if pr.emit is not None:
            Pg = O[g_idx] + t[g_idx, None] * D
            e = pr.emit(Pg, Ng, frame)
            col[g_idx] += e * 0.6
            glow[g_idx] += e

    col = np.clip(col, 0, 1).reshape(h, w, 3)
    glow = np.clip(glow, 0, 1).reshape(h, w, 3)
    alpha = alpha.reshape(h, w)
    layers = {"col": col, "alpha": alpha, "glow": glow, "w": w, "h": h, "bounds": bounds, "ppt": ppt,
              "ids": ids, "opaque": opaque}
    if effects:
        effects(layers, frame)
    return layers


def shadow_layer(prims, bounds, ppt):
    """Cast shadow on the ground plane (z = 0), as a black sprite for draw_as_shadow."""
    u0, u1, v0, v1 = bounds
    w, h = int(round((u1 - u0) * ppt)), int(round((v1 - v0) * ppt))
    us = u0 + (np.arange(w) + 0.5) / ppt
    vs = v0 + (np.arange(h) + 0.5) / ppt
    U, V = np.meshgrid(us, vs)
    O = np.stack([U.ravel(), V.ravel(), np.full(U.size, 1e-3)], 1)
    shade = np.zeros(len(O))
    for pr in prims:
        if not pr.casts:
            continue
        t, _ = intersect(pr, O, SUN)
        shade = np.where(t < INF, 1.0 if pr.glass is None else np.maximum(shade, 0.35), shade)
    return shade.reshape(h, w)


def to_screen(layers, x, y, z):
    u0, _, v0, _ = layers["bounds"]
    ppt = layers["ppt"]
    return ((x - u0) * ppt, (y - K * z - v0) * ppt)


def downsample(a, f):
    h, w = a.shape[0] // f * f, a.shape[1] // f * f
    a = a[:h, :w]
    return a.reshape(h // f, f, w // f, f, *a.shape[2:]).mean((1, 3))


def to_rgba(col, alpha):
    pm = col * alpha[..., None]
    pm, a = downsample(pm, SS), downsample(alpha, SS)
    rgb = np.where(a[..., None] > 1e-4, pm / np.maximum(a[..., None], 1e-4), 0)
    out = np.dstack([np.clip(rgb, 0, 1) * 255, np.clip(a, 0, 1) * 255]).astype(np.uint8)
    return Image.fromarray(out)


def glow_rgba(glow):
    g = downsample(glow, SS)
    a = np.clip(g.max(-1), 0, 1)
    rgb = np.where(a[..., None] > 1e-4, g / np.maximum(a[..., None], 1e-4), 0)
    img = Image.fromarray(np.dstack([np.clip(rgb, 0, 1) * 255, a * 255]).astype(np.uint8))
    soft = img.filter(ImageFilter.GaussianBlur(3))
    out = Image.new("RGBA", img.size, (0, 0, 0, 0))
    out.alpha_composite(soft)
    out.alpha_composite(img)
    return out


def additive_line(layers, pts, colour, width, intensity=1.0, also_colour=True):
    """Draw an additive glowing polyline into the glow (and colour) buffers."""
    h, w = layers["h"], layers["w"]
    m = Image.new("L", (w, h), 0)
    d = ImageDraw.Draw(m)
    d.line(pts, fill=255, width=max(1, int(width)), joint="curve")
    core = np.asarray(m, np.float64) / 255
    halo = np.asarray(m.filter(ImageFilter.GaussianBlur(width * 2.5)), np.float64) / 255
    amt = np.clip(core + halo * 0.8, 0, 1) * intensity
    layers["glow"] = np.clip(layers["glow"] + amt[..., None] * colour, 0, 1)
    if also_colour:
        layers["col"] = np.clip(layers["col"] + core[..., None] * colour * intensity, 0, 1)
        layers["alpha"] = np.maximum(layers["alpha"], core * 0.9)


def additive_dot(layers, x, y, r, colour, intensity=1.0):
    h, w = layers["h"], layers["w"]
    m = Image.new("L", (w, h), 0)
    ImageDraw.Draw(m).ellipse((x - r, y - r, x + r, y + r), fill=255)
    core = np.asarray(m, np.float64) / 255
    halo = np.asarray(m.filter(ImageFilter.GaussianBlur(r * 2)), np.float64) / 255
    amt = np.clip(core + halo, 0, 1) * intensity
    layers["glow"] = np.clip(layers["glow"] + amt[..., None] * colour, 0, 1)
    layers["col"] = np.clip(layers["col"] + core[..., None] * colour * intensity * 0.8, 0, 1)
    layers["alpha"] = np.maximum(layers["alpha"], core)




def emit_const(colour, strength=1.0):
    return lambda P, N, f: np.tile(colour * strength, (len(P), 1))


def save(img, rel):
    path = os.path.join(MOD, rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save(path, optimize=True)
    print("wrote", rel, img.size)


# ----------------------------------------------------------------------------------------------
# The cannon: 4x4 tiles, centred on the origin. x east, y south, z up.
# `charge` is None for the idle picture, else a phase 0..1 of the charging animation.
# ----------------------------------------------------------------------------------------------
def cannon(charge=None, lit=0.0):
    steel = mat_metal(STEEL, seams=0.55, rust=0.12)
    dark = mat_metal(GUNMETAL, seams=0.0, rust=0.06, spec=0.5, gloss=30)
    base_dark = mat_metal(STEEL_DARK, seams=0.8, rust=0.22)
    yellow = mat_metal(HAZARD * 0.95, seams=0, rust=0.10, spec=0.45)
    P = []
    # Foundation with hazard trim along the front edge, and a darker inset deck.
    P.append(Box((-1.92, -1.92, 0), (1.92, 1.92, 0.18), mat=base_dark))
    P.append(Box((-1.90, 1.80, 0.02), (1.90, 1.921, 0.15), mat=mat_hazard, shadow=False))
    P.append(Box((-1.55, -1.55, 0.18), (1.55, 1.55, 0.22), mat=mat_flat(c(48, 47, 52), spec=0.3)))

    # Capacitor towers in the corners: the charge visibly climbs their bands.
    def band_emit(z0, z1, phase):
        def e(Pp, N, f):
            u = (Pp[:, 2] - z0) / (z1 - z0)
            groove = ((u * 6) % 1) < 0.34
            if charge is None:
                k = np.full(len(Pp), 0.10 + 0.9 * lit)
            else:
                d = (u - ((charge + phase) % 1.0)) % 1.0
                k = 0.18 + 0.82 * np.exp(-((np.minimum(d, 1 - d)) / 0.12) ** 2)
            return np.where(groove[:, None], LASER * k[:, None], LASER_DEEP * 0.04)
        return e
    for i, (x, y) in enumerate(((-1.42, -1.42), (1.42, -1.42), (-1.42, 1.42), (1.42, 1.42))):
        P.append(Box((x - 0.40, y - 0.40, 0.18), (x + 0.40, y + 0.40, 0.34), mat=dark))
        P.append(VCyl(x, y, 0.30, 0.34, 1.12, mat=mat_flat(c(58, 30, 30), spec=0.5, gloss=40),
                      emit=band_emit(0.38, 1.08, i * 0.25)))
        P.append(VCyl(x, y, 0.335, 0.34, 0.42, mat=steel))
        P.append(VCyl(x, y, 0.335, 1.06, 1.20, mat=steel))
        P.append(VCyl(x, y, 0.16, 1.20, 1.28, mat=dark))
    # Bus bars from each capacitor towards the emitter.
    for s in (-1, 1):
        P.append(Box((-1.05, s * 1.42 - 0.10, 0.22), (1.05, s * 1.42 + 0.10, 0.36), mat=yellow))
        P.append(Box((s * 1.42 - 0.10, -1.05, 0.22), (s * 1.42 + 0.10, 1.05, 0.36), mat=yellow))
    # Turntable and emitter housing.
    P.append(VCyl(0, 0, 1.18, 0.22, 0.52, mat=steel))
    P.append(VCyl(0, 0, 1.22, 0.46, 0.56, mat=dark))
    P.append(Cone(0, 0, 1.00, 0.70, 0.56, 1.30, mat=mat_metal(STEEL, seams=0.0, rust=0.06, spec=0.45, gloss=28)))
    for z, r in ((0.74, 0.935), (0.96, 0.86), (1.16, 0.79)):
        P.append(VCyl(0, 0, r, z, z + 0.05, mat=dark))
    for k in range(8):
        a = 2 * math.pi * k / 8
        px, py = 0.98 * math.cos(a), 0.98 * math.sin(a)
        P.append(Box((px - 0.09, py - 0.09, 0.52), (px + 0.09, py + 0.09, 0.70), mat=dark))
    P.append(VCyl(0, 0, 0.76, 1.24, 1.38, mat=yellow))
    P.append(VCyl(0, 0, 0.60, 1.30, 1.40, mat=dark))
    # Focusing prongs in a ring, their tips glowing.
    for k in range(6):
        a = 2 * math.pi * (k + 0.5) / 6
        px, py = 0.70 * math.cos(a), 0.70 * math.sin(a)
        P.append(Box((px - 0.07, py - 0.07, 1.30), (px + 0.07, py + 0.07, 1.86), mat=dark))
        tip = 0.15 + 0.55 * lit if charge is None else 0.3 + 0.4 * math.sin(2 * math.pi * (charge * 2 + k / 6)) ** 2
        P.append(Sphere(px, py, 1.89, 0.055, mat=mat_flat(LASER_DEEP), emit=emit_const(LASER, tip), shadow=False))

    # The lens: a dark crystal dome lit from inside.
    def lens_emit(Pp, N, f):
        r = np.sqrt(Pp[:, 0] ** 2 + Pp[:, 1] ** 2) / 0.36
        k = 0.25 + 0.75 * lit if charge is None else 0.45 + 0.4 * (0.5 + 0.5 * math.sin(2 * math.pi * charge))
        core = np.clip(1 - r, 0, 1) ** 1.5
        return LASER * (0.08 + 0.72 * core ** 2)[:, None] * k + LASER_HOT * (core ** 6)[:, None] * k
    P.append(Sphere(0, 0, 1.12, 0.46, mat=mat_flat(LENS, spec=0.8, gloss=70), emit=lens_emit))
    # Radiator fins along the sides.
    for s in (-1, 1):
        for j in range(7):
            y = -0.75 + j * 0.25
            P.append(Box((s * 1.92 - (0.30 if s > 0 else 0), y - 0.04, 0.18), (s * 1.92 + (0.30 if s < 0 else 0), y + 0.04, 0.62),
                         mat=mat_metal(STEEL_DARK, seams=0, rust=0.1, spec=0.5)))
    # A small status panel at the front.
    P.append(Box((0.55, 1.35, 0.18), (1.05, 1.62, 0.50), mat=dark))
    for i, colr in enumerate((c(90, 255, 120), c(255, 200, 60), LASER)):
        P.append(Sphere(0.65 + i * 0.15, 1.63, 0.38, 0.035, mat=mat_flat(colr), emit=emit_const(colr, 0.8), shadow=False))
    return P


# Entity sprite framing (tiles): u -2.25..2.25, v -4.35..2.25 -> 288 x 422 px at 64 px/tile.
SPRITE = (-2.25, 2.25, -4.35, 2.25)
SHADOW = (-2.1, 4.3, -2.1, 2.6)
ANCHOR_SHIFT = ((SPRITE[0] + SPRITE[1]) / 2, (SPRITE[2] + SPRITE[3]) / 2)
SHADOW_SHIFT = ((SHADOW[0] + SHADOW[1]) / 2, (SHADOW[2] + SHADOW[3]) / 2)


def composite(layers, glow_strength=0.7):
    base = to_rgba(layers["col"], layers["alpha"])
    g = glow_rgba(layers["glow"])
    arr = np.asarray(base, np.float64)
    ga = np.asarray(g, np.float64)
    add = ga[..., :3] * (ga[..., 3:] / 255) * glow_strength
    arr[..., :3] = np.clip(arr[..., :3] + add, 0, 255)
    arr[..., 3] = np.clip(np.maximum(arr[..., 3], ga[..., 3] * 0.6), 0, 255)
    return Image.fromarray(arr.astype(np.uint8))


def render_cannon_sprites():
    frames = ARGS.frames
    L = render(cannon(None, 0.0), 0, SPRITE, PPT * SS)
    save(to_rgba(L["col"], L["alpha"]), "graphics/entity/cannon/cannon.png")
    if ARGS.preview:
        save(composite(render(cannon(0.3), 0, SPRITE, PPT * SS)), "../preview-cannon.png")
        return
    sh = downsample(shadow_layer(cannon(None), SHADOW, PPT * SS), SS)
    save(Image.fromarray(np.dstack([np.zeros(sh.shape + (3,)), sh * 255]).astype(np.uint8)),
         "graphics/entity/cannon/cannon-shadow.png")
    # Charging glow: an additive animation drawn over the picture while power flows in.
    cols = 8
    rows = math.ceil(frames / cols)
    sheet = None
    for f in range(frames):
        Lf = render(cannon(f / frames), f, SPRITE, PPT * SS)
        g = glow_rgba(Lf["glow"])
        if sheet is None:
            fw, fh = g.size
            sheet = Image.new("RGBA", (fw * cols, fh * rows), (0, 0, 0, 0))
        sheet.alpha_composite(g, ((f % cols) * fw, (f // cols) * fh))
    save(sheet, "graphics/entity/cannon/cannon-charge-glow.png")
    # Fully charged: a steady bright glow, drawn by the script while it waits or locks on.
    Lr = render(cannon(None, 1.0), 0, SPRITE, PPT * SS)
    save(glow_rgba(Lr["glow"]), "graphics/entity/cannon/cannon-ready-glow.png")
    write_meta(fw, fh)


def write_meta(fw, fh):
    sh = Image.open(os.path.join(MOD, "graphics/entity/cannon/cannon-shadow.png")).size
    path = os.path.join(MOD, "graphics/entity/cannon/sprite-meta.lua")
    with open(path, "w") as f:
        f.write("-- Generated by tools/render.py: sprite sizes and shifts (64 px per tile, used at scale 0.5).\n")
        f.write("return {width = %d, height = %d, shift = {%g, %g}, frames = %d, line_length = 8,\n"
                "  shadow_width = %d, shadow_height = %d, shadow_shift = {%g, %g}}\n"
                % (fw, fh, ANCHOR_SHIFT[0], ANCHOR_SHIFT[1], ARGS.frames, sh[0], sh[1], SHADOW_SHIFT[0], SHADOW_SHIFT[1]))
    print("wrote sprite-meta.lua")


def render_square(size, margin=0.06, charge=0.35, lit=None):
    prims = cannon(None, lit) if lit is not None else cannon(charge)
    big = render(prims, 0, (-2.05, 2.05, -4.1, 2.05), size * SS / 4.3)
    img = composite(big, 0.9)
    img = img.crop(img.split()[3].point(lambda a: 255 if a > 40 else 0).getbbox())
    inner = int(size * (1 - 2 * margin))
    scale = inner / max(img.size)
    img = img.resize((max(1, int(img.width * scale)), max(1, int(img.height * scale))), Image.LANCZOS)
    sq = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    sq.alpha_composite(img, ((size - img.width) // 2, (size - img.height) // 2))
    return sq


# ----------------------------------------------------------------------------------------------
# 2D effects: beam, impact, reticles (drawn with numpy, additive-friendly RGBA)
# ----------------------------------------------------------------------------------------------
def rgba_from_intensity(inten, colour_fn):
    """inten: (h,w) 0..1+, colour_fn(inten) -> (h,w,3) 0..1. Returns an RGBA image."""
    a = np.clip(inten, 0, 1)
    rgb = colour_fn(inten)
    return Image.fromarray(np.dstack([np.clip(rgb, 0, 1) * 255, a * 255]).astype(np.uint8))


def heat_colour(inten):
    """Black-body-ish ramp: deep red halo, red, orange, white-hot core."""
    t = np.clip(inten, 0, 1.6)[..., None]
    r = np.clip(t * 2.2, 0, 1)
    g = np.clip((t - 0.45) * 1.25, 0, 1)
    b = np.clip((t - 0.85) * 1.6, 0, 1)
    return np.concatenate([np.ones_like(r) * 1.0, 0.18 * r + 0.82 * g, 0.12 * r * 0.5 + 0.88 * b], -1)


def beam_sheet(frames=8, w=128, h=512):
    rng = np.random.default_rng(11)
    sheet = Image.new("RGBA", (w * frames, h), (0, 0, 0, 0))
    x = (np.arange(w) - w / 2 + 0.5)[None, :]
    y = np.arange(h)[:, None] / h            # 0 top (sky) .. 1 bottom (ground)
    base_noise = rng.random((frames, 64))
    for f in range(frames):
        # Width shimmer travelling down the beam.
        phase = f / frames
        wob = 1 + 0.16 * np.sin(2 * math.pi * (y * 7 - phase * 2)) + 0.08 * np.sin(2 * math.pi * (y * 23 + phase * 3))
        flick = np.interp(y[:, 0] * 63, np.arange(64), base_noise[f])[:, None]
        core = np.exp(-(x / (3.2 * wob)) ** 2) * (1.25 + 0.25 * flick)
        halo = np.exp(-(x / (13 * wob)) ** 2) * 0.62
        outer = np.exp(-(x / (34 * wob)) ** 2) * 0.22
        fade = np.clip(y / 0.35, 0, 1) ** 1.4      # dissolves into the sky
        foot = 1 + 0.6 * np.clip((y - 0.9) / 0.1, 0, 1)  # brighter where it meets the ground
        inten = (core + halo + outer) * fade * foot
        sheet.alpha_composite(rgba_from_intensity(inten, heat_colour), (f * w, 0))
    return sheet


def impact_sheet(frames=16, size=256, cols=4):
    rows = math.ceil(frames / cols)
    sheet = Image.new("RGBA", (size * cols, size * rows), (0, 0, 0, 0))
    yy, xx = np.mgrid[0:size, 0:size]
    # Ground is seen at an angle: squash vertically a little.
    r = np.sqrt(((xx - size / 2 + 0.5)) ** 2 + ((yy - size / 2 + 0.5) / 0.78) ** 2) / (size / 2)
    ang = np.arctan2(yy - size / 2, xx - size / 2)
    rng = np.random.default_rng(5)
    spikes = rng.random(48)
    for f in range(frames):
        t = f / (frames - 1)
        ring_r = 0.15 + 0.78 * (1 - (1 - t) ** 2)
        ring = np.exp(-((r - ring_r) / (0.05 + 0.05 * t)) ** 2) * (1 - t) ** 1.2 * 0.9
        flash = np.exp(-(r / (0.32 * (1 - 0.5 * t))) ** 2) * (1.5 * (1 - t) ** 2.0)
        streak = np.interp((ang + math.pi) / (2 * math.pi) * 47, np.arange(48), spikes)
        rays = np.exp(-(r / (0.55 + 0.3 * t)) ** 2) * (streak ** 6) * (1 - t) ** 2 * 0.8
        inten = ring + flash + rays
        img = rgba_from_intensity(inten, heat_colour)
        sheet.alpha_composite(img, ((f % cols) * size, (f // cols) * size))
    return sheet


def reticle(kind, size=256, ss=4):
    """Original target reticles. 'locked': red brackets + ring; 'queued': amber dashed ring."""
    S = size * ss
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    cx = cy = S / 2
    if kind == "locked":
        col = (255, 60, 40, 255)
        w = int(S * 0.028)
        R = S * 0.40
        d.ellipse((cx - R, cy - R, cx + R, cy + R), outline=col, width=w)
        R2 = S * 0.18
        d.ellipse((cx - R2, cy - R2, cx + R2, cy + R2), outline=(255, 140, 110, 255), width=int(w * 0.6))
        # Corner brackets.
        B, L = S * 0.47, S * 0.14
        for sx in (-1, 1):
            for sy in (-1, 1):
                x0, y0 = cx + sx * B, cy + sy * B
                d.line((x0, y0, x0 - sx * L, y0), fill=col, width=w)
                d.line((x0, y0, x0, y0 - sy * L), fill=col, width=w)
        # Cross ticks crossing the ring.
        for a in range(4):
            ang = a * math.pi / 2
            r0, r1 = S * 0.26, S * 0.47
            d.line((cx + r0 * math.cos(ang), cy + r0 * math.sin(ang), cx + r1 * math.cos(ang), cy + r1 * math.sin(ang)),
                   fill=col, width=w)
        d.ellipse((cx - S * 0.025, cy - S * 0.025, cx + S * 0.025, cy + S * 0.025), fill=(255, 220, 200, 255))
    else:
        col = (255, 184, 40, 235)
        w = int(S * 0.03)
        R = S * 0.36
        for k in range(12):
            a0 = k * 30 + 4
            d.arc((cx - R, cy - R, cx + R, cy + R), a0, a0 + 20, fill=col, width=w)
        for a in range(4):
            ang = a * math.pi / 2 + math.pi / 4
            r0, r1 = S * 0.40, S * 0.48
            d.line((cx + r0 * math.cos(ang), cy + r0 * math.sin(ang), cx + r1 * math.cos(ang), cy + r1 * math.sin(ang)),
                   fill=col, width=w)
        d.ellipse((cx - S * 0.03, cy - S * 0.03, cx + S * 0.03, cy + S * 0.03), fill=col)
    img = img.resize((size, size), Image.LANCZOS)
    # A dark outline so the marker reads on bright ground and on the map.
    a = np.asarray(img, np.float64)
    al = Image.fromarray(a[..., 3].astype(np.uint8)).filter(ImageFilter.MaxFilter(5)).filter(ImageFilter.GaussianBlur(1.5))
    out = Image.new("RGBA", img.size, (0, 0, 0, 0))
    out.paste((12, 8, 8, 170), (0, 0), al)
    out.alpha_composite(img)
    return out


def render_effects():
    save(beam_sheet(), "graphics/entity/beam/orbital-beam.png")
    save(impact_sheet(), "graphics/entity/beam/orbital-impact.png")
    save(reticle("locked"), "graphics/reticle/locked.png")
    save(reticle("queued"), "graphics/reticle/queued.png")
    save(reticle("locked", 64), "graphics/reticle/locked-small.png")
    save(reticle("queued", 64), "graphics/reticle/queued-small.png")


def render_art():
    # Icon: plain 64x64 square.
    save(render_square(256, margin=0.03, lit=0.8).resize((64, 64), Image.LANCZOS), "graphics/icons/orbital-laser-cannon.png")
    # Technology: the cannon firing, over a dark planet limb.
    T = 256
    tech = Image.new("RGBA", (T, T), (0, 0, 0, 0))
    beam = beam_sheet(1, 128, 512).crop((0, 0, 128, 512)).resize((70, 256), Image.LANCZOS).transpose(Image.FLIP_TOP_BOTTOM)
    tech.alpha_composite(beam, ((T - 70) // 2, 60))
    tech.alpha_composite(render_square(208, margin=0.02, lit=1.0), (24, 0))
    save(tech, "graphics/technology/orbital-laser.png")
    # Thumbnail: cannon on a platform above a planet, beam going down.
    S = 144
    bg = Image.new("RGBA", (S, S), (14, 14, 22, 255))
    rng = np.random.default_rng(3)
    d = ImageDraw.Draw(bg)
    for _ in range(60):
        x, y, b = rng.random() * S, rng.random() * S, int(90 + rng.random() * 140)
        d.point((x, y), fill=(b, b, min(255, b + 20), 255))
    planet = Image.new("L", (S, S), 0)
    ImageDraw.Draw(planet).ellipse((-S * 0.6, S * 0.72, S * 1.6, S * 2.6), fill=255)
    bg.paste((54, 84, 64, 255), (0, 0), planet)
    rim = Image.new("L", (S, S), 0)
    ImageDraw.Draw(rim).ellipse((-S * 0.6, S * 0.72, S * 1.6, S * 2.6), outline=255, width=3)
    bg.paste((150, 200, 230, 255), (0, 0), rim.filter(ImageFilter.GaussianBlur(1.5)))
    beam = beam_sheet(1, 128, 512).crop((0, 0, 128, 512)).resize((44, 120), Image.LANCZOS).transpose(Image.FLIP_TOP_BOTTOM)
    bg.alpha_composite(beam, ((S - 44) // 2, 52))
    hit = impact_sheet(16, 256).crop((256, 0, 512, 256)).resize((70, 70), Image.LANCZOS)
    bg.alpha_composite(hit, ((S - 70) // 2, 100))
    bg.alpha_composite(render_square(104, margin=0.02, lit=1.0), (20, 0))
    save(bg.convert("RGB"), "thumbnail.png")


def main():
    if ARGS.only in (None, "cannon"):
        render_cannon_sprites()
    if ARGS.preview:
        return
    if ARGS.only in (None, "effects"):
        render_effects()
    if ARGS.only in (None, "art"):
        render_art()


if __name__ == "__main__":
    main()
