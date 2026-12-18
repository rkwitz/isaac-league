"""How tall each champion's idle pose is drawn on Isaac's screen (points), to size C.modelScale against Isaac.

Skins the first frame of the champion's shortest-named idle clip from its .l3d (visible submeshes only), projects it
with the .l3d's camera pitch as native/renderer.cpp does (facing the camera), and prints the height from the lowest
point to the 99.5th percentile top, and that top above the feet. Isaac's own sprite is 33 points (head top 31).

    python scripts/measure_heights.py mod/resources/gfx/generated 1.375 aatrox pyke kogmaw
"""
import struct, sys, pathlib, math
import numpy as np
GEN = pathlib.Path(sys.argv[1]); SCALE = float(sys.argv[2]); names = sys.argv[3:]
def measure(path):
    b = path.read_bytes(); o = 8
    nv, ni, nj, ns, nt, na = struct.unpack_from("<6I", b, o); o += 24
    selfillum, pitch, u2p = struct.unpack_from("<3f", b, o); o += 12
    vt = np.dtype([("p", "<f4", 3), ("n", "<f4", 3), ("uv", "<f4", 2), ("j", "u1", 4), ("w", "<f4", 4)])
    V = np.frombuffer(b, vt, nv, o); o += nv * vt.itemsize
    I = np.frombuffer(b, "<u2", ni, o); o += ni * 2
    vis = np.zeros(nv, bool)
    for _ in range(ns):
        st, cnt = struct.unpack_from("<2I", b, o); hidden = b[o + 20]; o += 8 + 12 + 3 + 16
        if not hidden & 1: vis[I[st:st + cnt]] = True
    for _ in range(nt):
        w, h = struct.unpack_from("<2I", b, o); o += 8 + w * h * 4
    anims = {}
    for _ in range(na):
        name = b[o:o+32].split(b"\0")[0].decode(); o += 32
        fr, fps = struct.unpack_from("<If", b, o); o += 8
        anims[name] = (o, fr); o += fr * nj * 48
    idle = sorted([n for n in anims if "idle" in n.lower()], key=len)
    if not idle: return None
    ao, fr = anims[idle[0]]
    M = np.frombuffer(b, "<f4", nj * 12, ao).reshape(nj, 3, 4)
    P = np.c_[V["p"], np.ones(nv)]
    sk = np.zeros((nv, 3))
    for k in range(4):
        sk += V["w"][:, k:k+1] * np.einsum("nij,nj->ni", M[V["j"][:, k]], P)
    used = (V["w"].sum(1) > 0) & vis
    sk = sk[used]
    pr = math.radians(pitch); y2 = math.cos(pr) * sk[:, 1] - math.sin(pr) * sk[:, 2]
    k = u2p * SCALE
    return (np.percentile(y2, 99.5) - y2.min()) * k, np.percentile(y2, 99.5) * k, sk[:, 1].max(), idle[0], u2p, pitch
for n in names:
    r = measure(GEN / f"{n}.l3d")
    print(n, r and "height %.1f pt (top %.1f above feet) raw-up %.0f units, anim %s, u2p %.4f pitch %.0f" % r)
