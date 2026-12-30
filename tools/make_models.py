"""Генератор моделей и текстур: python3 tools/make_models.py (нужны numpy, scikit-image, Pillow)."""
import json, struct, os
import numpy as np
from PIL import Image
from skimage.measure import marching_cubes

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'models')
V = lambda *a: np.array(a, float)
def unit(v): return v / np.linalg.norm(v)
rng = np.random.default_rng(7)

# ---------------- сетки и запись GLB ----------------
class Mesh:
    def __init__(s): s.parts = {}
    def add(s, mat, pos, nor, col):
        p = s.parts.setdefault(mat, [[], [], []])
        p[0] += list(pos); p[1] += list(nor); p[2] += list(col)
    def tri(s, mat, a, b, c, out, color):
        n = np.cross(b - a, c - a)
        if np.linalg.norm(n) < 1e-12: return
        if np.dot(n, out) < 0: b, c, n = c, b, -n
        n = unit(n)
        s.add(mat, [a, b, c], [n] * 3, [color] * 3)
    def quad(s, mat, a, b, c, d, out, color):
        s.tri(mat, a, b, c, out, color); s.tri(mat, a, c, d, out, color)

def save(mesh, name):
    blob, views, accs, meshes, nodes = bytearray(), [], [], [], []
    for mat, (p, n, c) in mesh.parts.items():
        attrs = {}
        for key, data in (('POSITION', p), ('NORMAL', n), ('COLOR_0', c)):
            a = np.asarray(data, '<f4')
            views.append({'buffer': 0, 'byteOffset': len(blob), 'byteLength': a.nbytes})
            acc = {'bufferView': len(views) - 1, 'componentType': 5126, 'count': len(a), 'type': 'VEC3'}
            if key == 'POSITION': acc['min'] = a.min(0).tolist(); acc['max'] = a.max(0).tolist()
            accs.append(acc); attrs[key] = len(accs) - 1; blob += a.tobytes()
        meshes.append({'primitives': [{'attributes': attrs}]})
        nodes.append({'name': mat, 'mesh': len(meshes) - 1})
    doc = {'asset': {'version': '2.0'}, 'scene': 0, 'scenes': [{'nodes': list(range(len(nodes)))}],
           'nodes': nodes, 'meshes': meshes, 'accessors': accs, 'bufferViews': views, 'buffers': [{'byteLength': len(blob)}]}
    js = json.dumps(doc).encode(); js += b' ' * (-len(js) % 4)
    with open(os.path.join(ROOT, name + '.glb'), 'wb') as f:
        f.write(struct.pack('<III', 0x46546C67, 2, 28 + len(js) + len(blob)))
        f.write(struct.pack('<II', len(js), 0x4E4F534A) + js)
        f.write(struct.pack('<II', len(blob), 0x004E4942) + blob)
    print(name, sum(len(p[0]) for p in mesh.parts.values()) // 3, 'треугольников')

# ---------------- твёрдые детали ----------------
def area(p): return 0.5 * sum(p[i][0] * p[(i+1) % len(p)][1] - p[(i+1) % len(p)][0] * p[i][1] for i in range(len(p)))
def ears(p):
    idx, out = list(range(len(p))), []
    cr = lambda a, b, c: (b[0]-a[0])*(c[1]-a[1]) - (b[1]-a[1])*(c[0]-a[0])
    guard = 0
    while len(idx) > 3 and guard < 1000:
        guard += 1
        for k in range(len(idx)):
            i, j, l = idx[k-1], idx[k], idx[(k+1) % len(idx)]
            a, b, c = p[i], p[j], p[l]
            if cr(a, b, c) <= 1e-12: continue
            if any(cr(a,b,p[m]) >= 0 and cr(b,c,p[m]) >= 0 and cr(c,a,p[m]) >= 0 for m in idx if m not in (i,j,l)): continue
            out.append((i, j, l)); idx.pop(k); break
    out.append(tuple(idx[:3])); return out

def extrude(m, mat, prof, width, color, bevel=0.004, x=0.0, wear=1.7):
    """Профиль [(z, y)] выдавливается по X с фасками."""
    p = [np.array(q, float) for q in prof]
    if area(p) < 0: p = p[::-1]
    n = len(p); inner = []
    for i in range(n):
        d0, d1 = unit(p[i] - p[i-1]), unit(p[(i+1) % n] - p[i])
        n0, n1 = V(-d0[1], d0[0]), V(-d1[1], d1[0])
        inner.append(p[i] + (n0 + n1) * bevel / max(0.4, 1 + n0 @ n1))
    P = lambda q, xx: V(x + xx, q[1], q[0])
    h = width / 2
    for side in (-1, 1):
        for a, b, c in ears(inner):
            m.tri(mat, P(inner[a], side*h), P(inner[b], side*h), P(inner[c], side*h), V(side, 0, 0), color)
    for i in range(n):
        j = (i + 1) % n
        d = unit(p[j] - p[i]); o = V(0, -d[0], d[1])
        m.quad(mat, P(p[i], -h+bevel), P(p[j], -h+bevel), P(p[j], h-bevel), P(p[i], h-bevel), o, color)
        for side in (-1, 1):
            m.quad(mat, P(p[i], side*(h-bevel)), P(p[j], side*(h-bevel)), P(inner[j], side*h), P(inner[i], side*h),
                   o + V(side, 0, 0), np.minimum(color * wear, 1))

def box(m, mat, z0, z1, y0, y1, w, color, bevel=0.002, x=0.0):
    extrude(m, mat, [(z0, y0), (z1, y0), (z1, y1), (z0, y1)], w, color, bevel, x)

def lathe(m, mat, prof, origin, color, axis=2, seg=16, sx=1.0, sy=1.0):
    """Тело вращения вокруг оси Z (axis=2) или X (axis=0): [(позиция, радиус)]."""
    def pt(t, r, a):
        c, s = np.cos(a) * r * sx, np.sin(a) * r * sy
        return origin + (V(c, s, t) if axis == 2 else V(t, s, c))
    def rad(a):
        v = V(np.cos(a)/sx, np.sin(a)/sy, 0) if axis == 2 else V(0, np.sin(a)/sy, np.cos(a)/sx)
        return unit(v)
    for (t0, r0), (t1, r1) in zip(prof, prof[1:]):
        for k in range(seg):
            a0, a1 = 2*np.pi*k/seg, 2*np.pi*(k+1)/seg
            out = rad((a0+a1)/2)
            q = [pt(t0, r0, a0), pt(t0, r0, a1), pt(t1, r1, a1), pt(t1, r1, a0)]
            if abs(t1 - t0) < 1e-6:
                o = V(0,0,1) if axis == 2 else V(1,0,0)
                m.quad(mat, *q, o if r1 < r0 else -o, color)
                continue
            ax = V(0,0,1) if axis == 2 else V(1,0,0)
            slope = -(r1 - r0) / (t1 - t0)
            n0, n1 = unit(rad(a0) + ax*slope), unit(rad(a1) + ax*slope)
            ns = [n0, n1, n1, n0]
            for tri in ((0,1,2), (0,2,3)):
                i, j, l = tri
                if np.dot(np.cross(q[j]-q[i], q[l]-q[i]), out) < 0: j, l = l, j
                if np.linalg.norm(np.cross(q[j]-q[i], q[l]-q[i])) > 1e-12:
                    m.add(mat, [q[i], q[j], q[l]], [ns[i], ns[j], ns[l]], [color]*3)

METAL, DARK, POLY, PLUM = V(.30,.31,.33), V(.10,.10,.11), V(.17,.17,.18), V(.20,.12,.10)
STEEL, OLIVE = V(.78,.80,.84), V(.25,.29,.18)

def rifle():
    m, mag = Mesh(), Mesh()
    # ствольная коробка и крышка с рёбрами
    extrude(m,'metal',[(-.17,-.048),(.18,-.048),(.19,.035),(-.17,.035)], .062, METAL, .006)
    extrude(m,'metal',[(-.13,.035),(.17,.035),(.16,.070),(.12,.083),(-.13,.083)], .050, METAL*.95, .011)
    for i in range(6): box(m,'metal',-.085+i*.036,-.073+i*.036,.078,.088,.034,METAL*.9,.002)
    # окно выброса, затвор, рукоятка взведения, предохранитель, заклёпки
    box(m,'metal',-.07,.05,.012,.037,.004,DARK,.001,x=.0315)
    lathe(m,'steel',[(.028,0),(.028,.008),(.062,.008),(.068,.011),(.075,0)],V(0,.026,-.005),STEEL*.7,axis=0,seg=12)
    extrude(m,'metal',[(-.02,-.012),(.135,.008),(.135,.018),(-.02,.002)], .005, METAL*1.1, .001, x=.033)
    for side in (-1,1):
        for z,y in ((-.15,-.03),(-.15,.015),(-.03,-.035),(.09,-.035),(.155,-.02),(.155,.012)):
            lathe(m,'steel',[(0,0),(0,.0055),(.0025,.004),(.003,0)] if side>0 else [(-.003,0),(-.0025,.004),(0,.0055),(0,0)],V(side*.031,y,z),STEEL*.55,axis=0,seg=8)
    # прицельная планка
    box(m,'metal',-.19,-.13,.035,.078,.046,METAL,.005)
    extrude(m,'metal',[(-.185,.078),(-.075,.082),(-.075,.090),(-.185,.094)], .022, DARK*1.6, .002)
    for side in (-1,1): box(m,'metal',-.088,-.074,.086,.104,.006,METAL,.001,x=side*.008)
    # цевьё и накладка с вентиляционными прорезями
    extrude(m,'polymer',[(-.40,-.040),(-.36,-.048),(-.20,-.045),(-.18,-.036),(-.18,.018),(-.40,.018)], .076, POLY, .014)
    lathe(m,'polymer',[(-.385,0),(-.385,.023),(-.375,.026),(-.21,.026),(-.195,.022),(-.195,0)],V(0,.042,0),POLY,sx=1.15)
    for side in (-1,1):
        for i in range(3):
            z=-.355+i*.055
            box(m,'polymer',z,z+.032,.044,.056,.004,DARK*.6,.001,x=side*.0295)
        for y in (-.028,-.008): box(m,'polymer',-.375,-.205,y,y+.005,.004,POLY*.75,.001,x=side*.0385)
    box(m,'metal',-.418,-.398,-.043,.058,.064,METAL,.004); box(m,'metal',-.197,-.180,-.04,.062,.066,METAL,.004)
    # ствол, газовый блок, мушка, дульный тормоз, шомпол
    lathe(m,'metal',[(-.66,.0125),(-.62,.013),(-.54,.0135),(-.53,.016),(-.40,.017)],V(0,.006,0),METAL)
    lathe(m,'metal',[(-.50,.0105),(-.40,.0115)],V(0,.043,0),METAL)
    extrude(m,'metal',[(-.52,-.012),(-.48,-.012),(-.47,.052),(-.50,.058),(-.52,.040)], .034, METAL, .006)
    extrude(m,'metal',[(-.625,-.010),(-.585,-.010),(-.590,.040),(-.597,.075),(-.611,.075),(-.615,.040)], .024, METAL, .004)
    for side in (-1,1): extrude(m,'metal',[(-.618,.055),(-.590,.055),(-.596,.096),(-.610,.096)], .004, METAL, .001, x=side*.012)
    box(m,'steel',-.606,-.602,.070,.092,.004,STEEL*.6,.001)
    lathe(m,'metal',[(-.755,0),(-.755,.012),(-.755,.020),(-.735,.022),(-.725,.017),(-.705,.022),(-.690,.022),(-.682,.017),(-.668,.021),(-.66,.018),(-.66,.012)],V(0,.006,0),DARK*2.0)
    lathe(m,'steel',[(-.67,0),(-.67,.004),(-.40,.004)],V(0,-.014,0),STEEL*.5,seg=8)
    # спуск и скоба
    for z0,z1,y0,y1 in ((.008,.016,-.108,-.048),(.012,.085,-.108,-.101)): box(m,'metal',z0,z1,y0,y1,.022,METAL,.0015)
    extrude(m,'metal',[(.048,-.048),(.058,-.048),(.053,-.070),(.043,-.088),(.038,-.085),(.047,-.068)], .008, STEEL*.45, .001)
    # пистолетная рукоятка с насечкой
    extrude(m,'polymer',[(.077,-.046),(.135,-.046),(.150,-.075),(.182,-.165),(.175,-.180),(.128,-.176),(.118,-.150),(.092,-.085)], .048, PLUM, .012)
    for i in range(6):
        t=i/6; y=-.085-t*.082; z=.103+t*.037
        for side in (-1,1): extrude(m,'polymer',[(z,y),(z+.034,y+.008),(z+.036,y+.003),(z+.002,y-.005)], .002, PLUM*.65, .0005, x=side*.0245)
    # приклад с затыльником
    extrude(m,'polymer',[(.18,.028),(.23,.024),(.47,.006),(.485,-.005),(.485,-.135),(.455,-.140),(.30,-.075),(.22,-.050),(.18,-.045)], .052, POLY, .012)
    extrude(m,'polymer',[(.485,.006),(.505,.002),(.508,-.140),(.485,-.140)], .058, DARK, .005)
    for side in (-1,1): extrude(m,'polymer',[(.29,-.012),(.43,-.028),(.43,-.082),(.33,-.050)], .003, POLY*.6, .001, x=side*.0265)
    lathe(m,'steel',[(-.034,0),(-.034,.009),(-.028,.009),(-.028,0)],V(0,-.04,.36),STEEL*.5,axis=0,seg=10)
    # изогнутый магазин отдельной моделью (двигается при перезарядке)
    c = V(-.415, -.030)  # центр дуги в плоскости (z, y)
    def arc(r, a): return (c[0] + r*np.cos(a), c[1] + r*np.sin(a))
    angles = np.linspace(-0.02, -0.66, 10)
    body = [arc(.352, a) for a in angles] + [arc(.425, a) for a in angles[::-1]]
    extrude(mag,'polymer', body, .042, PLUM, .007)
    for r in (.368,.390,.408):
        rib = [arc(r, a) for a in angles[1:-1]] + [arc(r+.007, a) for a in angles[1:-1][::-1]]
        extrude(mag,'polymer', rib, .048, PLUM*.8, .0015)
    plate = [arc(.347,-.63), arc(.430,-.63), arc(.430,-.69), arc(.347,-.69)]
    extrude(mag,'polymer', plate, .050, DARK, .004)
    save(m, 'rifle'); save(mag, 'rifle_mag')
    return m, mag

def knife():
    m = Mesh()
    # клинок M9: скос обуха, дол, пила, заточка
    extrude(m,'steel',[(-.022,-.020),(-.170,-.022),(-.205,-.014),(-.232,.008),(-.175,.014),(-.160,.022),(-.022,.022)], .008, STEEL, .0033, wear=1.25)
    for side in (-1,1):
        extrude(m,'steel',[(-.040,.001),(-.150,.001),(-.160,.006),(-.150,.011),(-.040,.011)], .0012, STEEL*.55, .0004, x=side*.0042)
    for i in range(8):
        z=-.045-i*.011
        extrude(m,'steel',[(z,.021),(z-.008,.021),(z-.001,.029)], .006, STEEL*.8, .001)
    lathe(m,'steel',[(-.0048,0),(-.0048,.005),(.0048,.005),(.0048,0)],V(0,-.006,-.178),DARK,axis=0,seg=10)
    # гарда с кольцом
    extrude(m,'metal',[(-.022,-.040),(-.008,-.040),(-.008,.032),(-.022,.032)], .022, METAL, .004)
    n=20
    for k in range(n):
        a0,a1=2*np.pi*k/n,2*np.pi*(k+1)/n
        q=lambda r,a:(-.015+r*np.sin(a)*.8, .044+r*np.cos(a))
        extrude(m,'metal',[q(.009,a0),q(.009,a1),q(.015,a1),q(.015,a0)], .012, METAL, .001)
    # рукоять с кольцевыми канавками и навершие
    prof=[(-.008,.017)]
    for i in range(9):
        z=.004+i*.012; r=.0185+.0025*np.sin(np.pi*i/8)
        prof+=[(z,r),(z+.008,r),(z+.009,r-.0028),(z+.011,r-.0028)]
    prof+=[(.114,.018)]
    lathe(m,'polymer',prof,V(0,0,0),OLIVE,sx=.92,sy=1.12,seg=18)
    extrude(m,'metal',[(.112,-.024),(.140,-.022),(.146,-.010),(.146,.026),(.130,.030),(.112,.024)], .030, METAL, .006)
    box(m,'steel',.146,.152,-.006,.016,.018,STEEL*.6,.002)
    save(m,'knife'); return m

# ---------------- руки (поле расстояний + marching cubes) ----------------
def cone(P, a, b, ra, rb):
    ab = b - a
    t = np.clip(((P - a) @ ab) / (ab @ ab), 0, 1)
    return np.linalg.norm(P - a - t[..., None]*ab, axis=-1) - (ra + (rb-ra)*t)

def smin(a, b, k):
    h = np.clip(0.5 + 0.5*(b-a)/k, 0, 1)
    return b + (a-b)*h - k*h*(1-h)

def surface(field, lo, hi, step):
    axes = [np.arange(lo[i], hi[i]+step, step) for i in range(3)]
    P = np.stack(np.meshgrid(*axes, indexing='ij'), -1)
    vs, fs, _, _ = marching_cubes(field(P), 0.0, spacing=(step,)*3)
    vs = vs + lo
    e = 0.0015
    nor = np.stack([field(vs + d) - field(vs - d) for d in np.eye(3)*e], -1)
    nor /= np.linalg.norm(nor, axis=1, keepdims=True) + 1e-12
    out = np.cross(vs[fs[:,1]]-vs[fs[:,0]], vs[fs[:,2]]-vs[fs[:,0]])
    flip = np.einsum('ij,ij->i', out, nor[fs].sum(1)) < 0
    fs[flip] = fs[flip][:, ::-1]
    return vs, fs, nor

def hand(name, C, A, u, v, a, b, heights, forearm, wrist_deg, trigger=None, thumb_h=0.045, thumb_end=-185, start=15):
    C, A, u, v = V(*C), unit(V(*A)), unit(V(*u)), unit(V(*v))
    def ell(deg, h, off):
        t = np.radians(deg)
        return C + A*h + u*np.cos(t)*(a+off) + v*np.sin(t)*(b+off)
    def wrap(deg, h, lengths, off, sign):
        pts = [ell(deg, h, off + .004)]
        for L in lengths:
            d = deg
            while np.linalg.norm(ell(d, h, off) - pts[-1]) < L and abs(d-deg) < 200: d += sign*2
            deg = d; pts.append(ell(deg, h, off))
        return pts
    W = ell(wrist_deg, -.012, .034)
    fingers, scale = [], [1.0, 1.07, 1.0, .84]
    for i, h in enumerate(heights):
        L = [x*scale[i] for x in (.040, .026, .022)]
        rad = [r*(.93 if i == 3 else 1) for r in (.0118, .0108, .0099, .0088)]
        if i == 0 and trigger is not None:
            pts = [ell(start+12, h, .016)] + [V(*q) for q in trigger]
        else:
            pts = wrap(start, h, L, rad[1], 1)
        fingers.append((pts, rad))
    tb = W + (ell(wrist_deg-20, thumb_h*.7, .022) - W)*.6
    t1 = ell(-75, thumb_h, .020)
    tp = [tb, t1] + wrap(-105, thumb_h+.004, [.030, .026], .011, -1)[1:]
    if thumb_end is None: tp = [tb, t1, t1 + A*.028 - u*.012 + v*.01, t1 + A*.048 - u*.022 + v*.02]
    fingers.append((tp, [.020, .0150, .0125, .0103]))
    E = W + unit(V(*forearm))*.30
    def field(P):
        d = cone(P, W, W + (E-W)*.75, .029, .046)
        for i, (pts, rad) in enumerate(fingers[:4]):
            root = W + A*(heights[i] - np.mean(heights))*.55
            d = smin(d, cone(P, root, pts[0], .019, .0138), .011)
        for pts, rad in fingers:
            f = None
            for j in range(3):
                mid = (pts[j] + pts[j+1])/2
                for s0, s1, r0, r1 in ((pts[j], mid, rad[j], rad[j+1]*.93), (mid, pts[j+1], rad[j+1]*.93, rad[j+1])):
                    c = cone(P, s0, s1, r0, r1)
                    f = c if f is None else smin(f, c, .004)
            d = smin(d, f, .0075)
        d = smin(d, cone(P, W, tb, .026, .022), .016)
        return smin(d, cone(P, tb, fingers[0][0][0], .016, .010), .016)
    every = np.array([W] + [q for pts, _ in fingers for q in pts])
    vs, fs, nor = surface(field, np.minimum(every.min(0), W+(E-W)*.3) - .035, np.maximum(every.max(0), W+(E-W)*.3) + .035, .0046)
    # цвет кожи: тени в складках, румянец на суставах, ногти
    ao = np.clip(field(vs + nor*.010)/.010, .45, 1.0)
    col = V(.80,.57,.45) * (0.45 + 0.55*ao)[:, None]
    for pts, rad in fingers:
        for q, r in ((pts[0], .020), (pts[1], .017), (pts[2], .013), (pts[3], .014)):
            w = np.clip(1 - np.linalg.norm(vs - q, axis=1)/r, 0, 1)[:, None]
            col = col*(1 - .55*w) + V(.74,.40,.34)*ao[:, None]*.55*w
        d, t = pts[3]-pts[2], None
        t = np.clip(((vs - pts[2]) @ d)/(d @ d), 0, 1.15)
        radial = vs - pts[2] - t[:, None]*d
        outw = (pts[2]+pts[3])/2 - (C + A*((( pts[2]+pts[3])/2 - C) @ A))
        outw = unit(outw - d*(outw @ d)/(d @ d))
        nail = (t > .28) & (t < .98) & (np.linalg.norm(radial, axis=1) < rad[3]*1.7) & ((radial @ outw) > rad[3]*.66)
        col[nail] = V(.90,.66,.62); vs[nail] += nor[nail]*.0007
    col *= (1 + rng.normal(0, .025, len(vs)))[:, None]
    col = np.clip(col, 0, 1)
    m = Mesh()
    m.add('skin', vs[fs].reshape(-1,3), nor[fs].reshape(-1,3), col[fs].reshape(-1,3))
    # рукав с манжетой и складками
    s0, s1 = W + (E-W)*.36, E + (E-W)*.35
    axis = unit(s1 - s0)
    def sleeve(P):
        t = (P - s0) @ axis
        d = cone(P, s0, s1, .046, .066) + .0012*np.sin(t*120 + 2*np.sin((P @ u)*45))*np.clip(t/.05, 0, 1)
        return smin(d, cone(P, s0, s0 + axis*.025, .049, .049), .004)
    vs, fs, nor = surface(sleeve, np.minimum(s0, s1)-.075, np.maximum(s0, s1)+.075, .0075)
    col = np.tile(V(.24,.28,.19), (len(vs), 1))
    col[((vs - s0) @ axis) < .03] *= .7
    m.add('cloth', vs[fs].reshape(-1,3), nor[fs].reshape(-1,3), col[fs].reshape(-1,3))
    save(m, name); return m

def hands():
    gA = (0, .94, -.34)
    r = hand('hand_rifle_r', (0,-.108,.132), gA, (1,0,0), (0,-.34,-.94), .025, .031, [.036,.012,-.012,-.035],
             (.34,-.50,.80), -62, trigger=[(.030,-.072,.085),(.018,-.080,.062),(-.002,-.082,.052)], thumb_h=.040, start=28)
    l = hand('hand_rifle_l', (0,-.008,-.285), (0,0,-1), (0,-1,0), (1,0,0), .040, .038, [.036,.012,-.012,-.036],
             (-.55,-.50,.67), -48, thumb_h=.020, thumb_end=None, start=18)
    k = hand('hand_knife', (0,0,.055), (0,0,-1), (1,0,0), (0,-1,0), .019, .022, [.034,.011,-.012,-.034],
             (.45,-.45,.77), -38, thumb_h=.038, start=20)
    return r, l, k

# ---------------- бесшовные текстуры ----------------
def noise(size, cells):
    g = rng.random((cells, cells))
    t = np.arange(size)*cells/size; i = t.astype(int); f = t - i; f = f*f*(3-2*f); j = (i+1) % cells
    a = g[i][:, i]*(1-f) + g[i][:, j]*f
    b = g[j][:, i]*(1-f) + g[j][:, j]*f
    return a*(1-f[:, None]) + b*f[:, None]

def texture(name, height, albedo, strength):
    gx = (np.roll(height,-1,1) - np.roll(height,1,1))*strength
    gy = (np.roll(height,-1,0) - np.roll(height,1,0))*strength
    n = np.stack([-gx, gy, np.ones_like(gx)], -1); n /= np.linalg.norm(n, axis=-1, keepdims=True)
    Image.fromarray(((n*.5+.5)*255).astype(np.uint8)).save(os.path.join(ROOT, name+'_n.png'))
    Image.fromarray((np.clip(albedo,0,1)*255).astype(np.uint8)).save(os.path.join(ROOT, name+'.png'))

def textures():
    S = 256
    pores = noise(S,96)*.6 + noise(S,48)*.4; blot = noise(S,10)
    skin = np.stack([.97+.03*pores, .90+.07*blot+.04*pores, .89+.07*blot+.04*pores], -1)
    texture('skin', pores + noise(S,20)*.8, skin, 1.4)
    grain = noise(S,128)*.5 + noise(S,64)*.5
    scratch = np.zeros((S,S))
    for _ in range(90):
        x, y, L = rng.integers(S), rng.integers(S), rng.integers(6, 40)
        for t in range(L): scratch[(y + t//5) % S, (x+t) % S] = rng.uniform(.5, 1)
    g = .80 + .12*noise(S,8) + .06*grain + .18*scratch
    texture('metal', grain*.35 - scratch*.3, np.stack([g]*3, -1), 1.2)
    g = .86 + .14*grain
    texture('polymer', grain, np.stack([g]*3, -1), 1.6)
    x, y = np.meshgrid(np.arange(S), np.arange(S))
    weave = (np.sin(x*np.pi/3)*np.sin(y*np.pi/3))*.5 + .5
    g = .78 + .14*weave + .12*noise(S,12)
    texture('cloth', weave + noise(S,32), np.stack([g]*3, -1), 1.3)

if __name__ == '__main__':
    textures(); rifle(); knife(); hands()
