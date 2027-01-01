#!/usr/bin/env python3
"""Generate the original UlingDots wallpaper (3840x2160 PNG).

Concept: "Charcoal Lump" — a single solid, irregular piece of charcoal
("uling" in Tagalog) sitting right of centre, sculpted from a 3D faceted
polyhedron lit from one side and rendered strictly through a uniform
24 px dot matrix. Thin branching fissures radiate from a small cluster
of #2F6AFF accent-blue ember dots deep inside the lump and fade out
before reaching the silhouette.

Pitch 24 px divides both 3840x2160 (160x90) and its common downscales
cleanly: 16 px at 2560x1440 (exact 2/3) and 12 px at 1920x1080 (exact
1/2), preventing moire after scaling.

Usage:
    python3 shell/assets/wallpaper/generate.py
"""
from __future__ import annotations

import math
from pathlib import Path
import numpy as np
from PIL import Image

W, H = 3840, 2160
PITCH = 24
COLS = W // PITCH  # 160
ROWS = H // PITCH  # 90

# Palette aligned with shell/tokens.json (near-black, charcoal greys, 1 accent)
BG = np.array([0, 0, 0], dtype=np.float32)               # color.well (#000000)
ACCENT = np.array([0x2F, 0x6A, 0xFF], dtype=np.float32)  # color.accent (#2F6AFF)

# Light companion: warm neutral daylight background for Light and Paper, same coal lump,
# Light's blue (#1D56E8) embers.
BG_LIGHT = np.array([232, 228, 219], dtype=np.float32)              # warm neutral light
ACCENT_LIGHT = np.array([0x1D, 0x56, 0xE8], dtype=np.float32)       # Light accent blue

SEED = 42
OUT_PATH = Path(__file__).parent / "uling-dots.png"
OUT_LIGHT_PATH = Path(__file__).parent / "uling-dots-light.png"


def smoothstep(edge0: float, edge1: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - edge0) / (edge1 - edge0 + 1e-12), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def value_noise(x: np.ndarray, y: np.ndarray, seed: int) -> np.ndarray:
    rng = np.random.default_rng(seed)
    table = rng.random((256, 256), dtype=np.float32)
    xi = np.floor(x).astype(np.int32)
    yi = np.floor(y).astype(np.int32)
    xf = x - xi
    yf = y - yi
    u = xf * xf * (3.0 - 2.0 * xf)
    v = yf * yf * (3.0 - 2.0 * yf)
    x0 = xi & 255
    x1 = (xi + 1) & 255
    y0 = yi & 255
    y1 = (yi + 1) & 255
    n00 = table[y0, x0]
    n10 = table[y0, x1]
    n01 = table[y1, x0]
    n11 = table[y1, x1]
    return (n00 * (1.0 - u) + n10 * u) * (1.0 - v) + (
        n01 * (1.0 - u) + n11 * u
    ) * v


def fbm(x: np.ndarray, y: np.ndarray, seed: int, octaves: int = 4) -> np.ndarray:
    val = np.zeros_like(x, dtype=np.float32)
    amp = 0.5
    freq = 1.0
    norm = 0.0
    for i in range(octaves):
        val += amp * value_noise(x * freq, y * freq, seed + i * 19)
        norm += amp
        freq *= 2.05
        amp *= 0.5
    return val / norm


def poly_sdf_and_normal(
    lx: np.ndarray, ly: np.ndarray
) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """Compute a 3D faceted charcoal lump via front/back half-space planes.

    Returns: (inside_mask, dist_from_edge, nx, ny, nz)
    where dist_from_edge > 0 inside the lump.
    """
    # Angular, asymmetric broken lump of charcoal (flatter base, steeper cliffs,
    # chiseled crown — avoids looking like a smooth oval or egg).
    raw_planes = [
        # Front-facing sculpted facets (nz > 0)
        (-0.62, -0.56, 0.55, 0.192),  # broad upper-left lit face
        (-0.14, -0.86, 0.49, 0.188),  # top steep crown bevel
        ( 0.44, -0.74, 0.51, 0.186),  # upper-right chiseled drop
        ( 0.86, -0.22, 0.46, 0.214),  # right upper cliff
        ( 0.82,  0.34, 0.46, 0.212),  # right lower cliff
        ( 0.32,  0.78, 0.54, 0.182),  # flatter lower-right base
        (-0.24,  0.80, 0.55, 0.178),  # flatter lower-left base
        (-0.78,  0.42, 0.46, 0.205),  # lower-left steep flank
        (-0.88, -0.06, 0.47, 0.218),  # left shoulder wall
        (-0.08, -0.20, 0.98, 0.158),  # main upper-center cleavage plane
        ( 0.34,  0.04, 0.94, 0.154),  # right-center tilted plane
        (-0.38,  0.18, 0.91, 0.162),  # left-center angled plane
        ( 0.12, -0.46, 0.88, 0.172),  # upper-middle ridge plane
        (-0.04,  0.46, 0.89, 0.168),  # lower-middle step plane
        # Rear bounding plane (forms crisp angular silhouette against background)
        ( 0.00,  0.00, -1.00, 0.095),
    ]

    # Slightly stronger fractured warp + one subtle concave notch on upper-right edge
    wx = lx + (fbm(lx * 7.8 + 2.3, ly * 7.8 + 1.1, seed=11, octaves=3) - 0.5) * 0.032
    wy = ly + (fbm(lx * 7.8 + 5.7, ly * 7.8 + 4.2, seed=17, octaves=3) - 0.5) * 0.032

    z_front = np.full_like(lx, 1e9)
    z_back = np.full_like(lx, -1e9)
    nx_out = np.zeros_like(lx)
    ny_out = np.zeros_like(lx)
    nz_out = np.ones_like(lx)

    for a, b, c, d in raw_planes:
        norm = math.sqrt(a * a + b * b + c * c)
        a, b, c, d = a / norm, b / norm, c / norm, d / norm
        z_plane = (d - a * wx - b * wy) / c
        if c > 0.0:
            closer = z_plane < z_front
            z_front = np.where(closer, z_plane, z_front)
            nx_out = np.where(closer, a, nx_out)
            ny_out = np.where(closer, b, ny_out)
            nz_out = np.where(closer, c, nz_out)
        else:
            z_back = np.maximum(z_back, z_plane)

    # Subtract a small chiseled chip on the upper-right shoulder for realism
    chip = np.exp(-(((lx - 0.17) / 0.065) ** 2 + ((ly + 0.145) / 0.055) ** 2)) * 0.065
    # Subtract a small angular bite on the lower-left flank
    chip2 = np.exp(-(((lx + 0.185) / 0.06) ** 2 + ((ly - 0.075) / 0.065) ** 2)) * 0.055
    depth = z_front - z_back - chip - chip2
    inside = depth > 0.0
    return inside, np.maximum(depth, 0.0), nx_out, ny_out, nz_out


def polyline_distance(
    px: np.ndarray, py: np.ndarray, pts: list[tuple[float, float]]
) -> np.ndarray:
    """Minimum distance from each grid point to a polyline."""
    best = np.full_like(px, 1e9)
    for (x1, y1), (x2, y2) in zip(pts[:-1], pts[1:]):
        vx, vy = x2 - x1, y2 - y1
        seg_len2 = vx * vx + vy * vy + 1e-12
        t = np.clip(((px - x1) * vx + (py - y1) * vy) / seg_len2, 0.0, 1.0)
        dx = px - (x1 + t * vx)
        dy = py - (y1 + t * vy)
        best = np.minimum(best, np.sqrt(dx * dx + dy * dy))
    return best


def render_dot_field(radii: np.ndarray, colors: np.ndarray, bg: np.ndarray = BG) -> Image.Image:
    """Render ROWS x COLS dots onto W x H with analytical 1 px AA."""
    img = np.empty((H, W, 3), dtype=np.float32)
    img[:, :] = bg

    # Tile-centered coordinates stay aligned under 1/2 (1080p) and 2/3 (1440p) scaling
    py, px = np.mgrid[0:PITCH, 0:PITCH].astype(np.float32)
    center = (PITCH - 1) * 0.5
    dist = np.sqrt((px - center) ** 2 + (py - center) ** 2)

    for r in range(ROWS):
        y0 = r * PITCH
        for c in range(COLS):
            rad = float(radii[r, c])
            if rad <= 0.05:
                continue
            col = colors[r, c]
            alpha = np.clip(rad + 0.5 - dist, 0.0, 1.0)[..., None]
            x0 = c * PITCH
            img[y0 : y0 + PITCH, x0 : x0 + PITCH] = (
                bg * (1.0 - alpha) + col * alpha
            )

    return Image.fromarray(np.clip(np.round(img), 0, 255).astype(np.uint8), mode="RGB")


def build_wallpaper(light: bool = False) -> Image.Image:
    rs, cs = np.mgrid[0:ROWS, 0:COLS].astype(np.float32)
    gx = (cs + 0.5) / COLS
    gy = (rs + 0.5) / ROWS
    aspect = W / H
    ax = gx * aspect
    ay = gy

    # Place the lump right of centre:
    # - upper-left widgets stay calm
    # - top 5% and bottom-center dock stay clear
    # - fits comfortably inside 16:10 crop (x in [0.05, 0.95])
    cx, cy = 0.625 * aspect, 0.505
    scale = 1.08
    # Gentle clockwise tilt for a natural resting chunk of coal
    angle = -0.22
    ca, sa = math.cos(angle), math.sin(angle)
    dx = (ax - cx) / (scale * 1.18)  # slightly wider than tall
    dy = (ay - cy) / (scale * 0.94)
    lx = ca * dx + sa * dy
    ly = -sa * dx + ca * dy

    inside, depth, nx, ny, nz = poly_sdf_and_normal(lx, ly)

    # Subtle conchoidal coal fracture micro-relief on facet normals
    n_micro_x = (fbm(lx * 14.0, ly * 14.0, seed=31, octaves=3) - 0.5) * 0.24
    n_micro_y = (fbm(lx * 14.0 + 3.0, ly * 14.0 + 2.0, seed=37, octaves=3) - 0.5) * 0.24
    nx_p = nx + n_micro_x
    ny_p = ny + n_micro_y
    nz_p = nz
    n_len = np.sqrt(nx_p * nx_p + ny_p * ny_p + nz_p * nz_p) + 1e-12
    nx_p, ny_p, nz_p = nx_p / n_len, ny_p / n_len, nz_p / n_len

    # Strong single-side key light from upper-left-front -> clear 3D facets
    L = np.array([-0.62, -0.52, 0.59], dtype=np.float32)
    L /= np.linalg.norm(L)
    ndotl = np.clip(nx_p * L[0] + ny_p * L[1] + nz_p * L[2], 0.0, 1.0)

    # Subtle cool sheen on the lit charcoal faces (specular-like cleavage glint)
    H_vec = L + np.array([0.0, 0.0, 1.0], dtype=np.float32)
    H_vec /= np.linalg.norm(H_vec)
    spec = np.power(np.clip(nx_p * H_vec[0] + ny_p * H_vec[1] + nz_p * H_vec[2], 0.0, 1.0), 10.0)

    # Coal surface grain (matte carbon + tiny glassy planes)
    grain = fbm(lx * 11.0 + 1.5, ly * 11.0 + 0.7, seed=43, octaves=3)

    # Ensure even the shadowed side of the lump reads distinctly brighter than BG
    body_val = (
        0.18                     # solid dark-charcoal base mass
        + 0.44 * ndotl           # strong directional 3D facet shading
        + 0.12 * spec            # subtle charcoal cleavage glint
        + 0.09 * (grain - 0.5)   # rough mineral variation
    )
    # Softly darken very rim of the lump slightly for volumetric rounding
    edge_ao = smoothstep(0.0, 0.045, depth)
    body_val = np.clip(body_val * (0.68 + 0.32 * edge_ao), 0.13, 0.78)

    # --- Internal glowing spot + thin asymmetric cracks ---
    # Glowing pocket sits slightly right-of-center on a recessed cleavage seam
    hx, hy = 0.042, 0.022
    dist_hot = np.sqrt((lx - hx) ** 2 + (ly - hy) ** 2)
    hot_glow = np.exp(-(dist_hot / 0.055) ** 2)

    # Organic fracture wiggle
    crack_warp_x = (fbm(lx * 17.0, ly * 17.0, seed=53, octaves=2) - 0.5) * 0.016
    crack_warp_y = (fbm(lx * 17.0 + 4.0, ly * 17.0 + 1.0, seed=59, octaves=2) - 0.5) * 0.016
    clx = lx + crack_warp_x
    cly = ly + crack_warp_y

    # One jagged diagonal fracture passing through the ember core, plus a single
    # subtle offset hairline crack (natural coal cleavage, zero symmetry).
    cracks = [
        [(-0.140, 0.068), (-0.072, 0.052), (-0.022, 0.012), (0.016, 0.028), (hx, hy), (0.098, -0.010), (0.142, -0.058)],
        [(-0.022, 0.012), (-0.048, -0.052), (-0.085, -0.082)],
        [(0.052, 0.036), (0.072, 0.092), (0.056, 0.126)],
    ]
    crack_d = np.full_like(lx, 1e9)
    for pts in cracks:
        crack_d = np.minimum(crack_d, polyline_distance(clx, cly, pts))

    # Taper & fade completely before reaching the silhouette
    interior_fade = smoothstep(0.028, 0.088, depth)
    dist_fade = np.exp(-(dist_hot / 0.138) ** 2)
    crack_mask = np.exp(-(crack_d / 0.0095) ** 2) * interior_fade * (0.24 + 0.76 * dist_fade)
    crack_glow = np.clip(crack_mask + hot_glow * 0.34 * interior_fade, 0.0, 1.0)

    # Combine solid lump body + thin internal ember cracks
    lump_strength = np.where(inside, np.clip(body_val + crack_glow * 0.58, 0.0, 1.0), 0.0)

    # Quiet uniform ambient dot grid across the whole canvas
    base_rad = np.full((ROWS, COLS), 1.05, dtype=np.float32)
    radii = base_rad.copy()

    # Inside the lump: solid, crisp charcoal dots with clear 3D facet step
    lump_rad = 3.2 + 5.0 * np.power(lump_strength, 0.92)
    radii = np.where(inside, np.clip(lump_rad, 3.0, 8.1), radii)

    # A few loose small charcoal crumbs resting near the lower-right base
    crumbs = [
        (114, 59, 3.4, 118.0),
        (117, 61, 2.5, 86.0),
        (112, 63, 2.3, 74.0),
        (120, 58, 2.1, 64.0),
        (84,  62, 2.6, 82.0),
        (81,  59, 2.0, 62.0),
        (109, 27, 2.2, 72.0),
        (112, 30, 1.8, 56.0),
    ]

    if light:
        # Warm light background: ambient dots are a quiet shade darker, the charcoal lump
        # is dark with lighter lit facets, and the embers use Light's blue.
        base = np.array([219.0, 215.0, 207.0], dtype=np.float32)
        colors = np.broadcast_to(base, (ROWS, COLS, 3)).copy()
        lump_lum = 24.0 + 125.0 * np.power(lump_strength, 1.04)
        lump_lum = np.where(inside, np.clip(lump_lum, 24.0, 150.0), 0.0)
        colors = np.where(inside[..., None], np.stack(
            [lump_lum * 0.965, lump_lum * 0.98, lump_lum], axis=-1), colors)
        accent = ACCENT_LIGHT
    else:
        base_bri = np.full((ROWS, COLS), 21.0, dtype=np.float32)
        lum = base_bri.copy()
        lump_lum = 44.0 + 178.0 * np.power(lump_strength, 1.04)
        lum = np.where(inside, np.clip(lump_lum, 44.0, 224.0), lum)
        # Cool mineral charcoal grey (no purple, no orange filler)
        colors = np.stack([lum * 0.978, lum * 0.989, lum], axis=-1)
        accent = ACCENT

    # Small cluster of 8 accent dots nestled inside the fissure core
    hot_candidates = np.where(inside, dist_hot, 1e9).ravel()
    cluster_indices = np.argsort(hot_candidates)[:8]
    for rank, flat_idx in enumerate(cluster_indices):
        br, bc = divmod(int(flat_idx), COLS)
        if rank < 4:
            radii[br, bc] = 7.6 - rank * 0.25
            colors[br, bc] = accent
        else:
            radii[br, bc] = 6.3 - (rank - 4) * 0.25
            colors[br, bc] = accent * (0.88 - (rank - 4) * 0.06)

    for cc, rr, crad, clum in crumbs:
        if 0 <= rr < ROWS and 0 <= cc < COLS and not inside[rr, cc]:
            radii[rr, cc] = crad
            if light:
                value = 176.0 - clum * 0.72
                colors[rr, cc] = np.array([value * 0.975, value * 0.985, value], dtype=np.float32)
            else:
                colors[rr, cc] = np.array([clum * 0.978, clum * 0.989, clum], dtype=np.float32)

    return render_dot_field(radii, colors, bg=BG_LIGHT if light else BG)


def main() -> None:
    img = build_wallpaper()
    img.save(OUT_PATH, format="PNG", optimize=True)
    size_kb = OUT_PATH.stat().st_size / 1024
    print(f"Wrote {OUT_PATH} ({img.width}x{img.height}, {size_kb:.1f} KB)")
    light = build_wallpaper(light=True)
    light.save(OUT_LIGHT_PATH, format="PNG", optimize=True)
    light_kb = OUT_LIGHT_PATH.stat().st_size / 1024
    print(f"Wrote {OUT_LIGHT_PATH} ({light.width}x{light.height}, {light_kb:.1f} KB)")


if __name__ == "__main__":
    main()
