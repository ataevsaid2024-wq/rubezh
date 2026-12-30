"""Три персонажа со скелетом: python3 tools/make_characters.py (после make_models.py)."""
import json, struct, os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_models import V, unit, cone, surface, ROOT

BONES = [('hips', None, (0, .93, 0)), ('spine', 'hips', (0, 1.04, 0)), ('chest', 'spine', (0, 1.20, 0)),
         ('neck', 'chest', (0, 1.41, 0)), ('head', 'neck', (0, 1.49, 0))]
for s, x in (('l', -1), ('r', 1)):
    BONES += [('upper_' + s, 'chest', (x*.165, 1.35, 0)), ('fore_' + s, 'upper_' + s, (x*.215, 1.10, 0)),
              ('hand_' + s, 'fore_' + s, (x*.255, .87, 0)),
              ('thigh_' + s, 'hips', (x*.088, .90, 0)), ('shin_' + s, 'thigh_' + s, (x*.095, .50, 0)),
              ('foot_' + s, 'shin_' + s, (x*.10, .09, 0))]
NAMES = [b[0] for b in BONES]
J = {n: V(*p) for n, _, p in BONES}

def prim(a, b, ra, rb, bone, sz=1.0):
    return (V(*a), V(*b), ra, rb, NAMES.index(bone), sz)

def dist(P, p):
    a, b, ra, rb, _, sz = p
    if sz != 1.0:                       # сплющивание по глубине
        k = V(1, 1, 1/sz)
        return cone(P*k, a*k, b*k, ra, rb) * min(1.0, sz)
    return cone(P, a, b, ra, rb)

def part(prims, color, step=.012, blend=.022, shade=True):
    def field(P):
        d = dist(P, prims[0])
        for p in prims[1:]:
            x = dist(P, p)
            h = np.clip(.5 + .5*(x-d)/blend, 0, 1)
            d = x + (d-x)*h - blend*h*(1-h)
        return d
    ends = np.array([q for p in prims for q in (p[0], p[1])])
    r = max(max(p[2], p[3]) for p in prims) + .03
    step *= 1.9 if step >= .0065 else 1.3
    vs, fs, nor = surface(field, ends.min(0) - r, ends.max(0) + r, step)
    D = np.stack([dist(vs, p) for p in prims], 1)
    W = np.exp(-(D - D.min(1, keepdims=True)) / .018)
    bw = np.zeros((len(vs), len(NAMES)))
    for i, p in enumerate(prims): bw[:, p[4]] += W[:, i]
    joints = np.argsort(-bw, 1)[:, :4]
    weights = np.take_along_axis(bw, joints, 1)
    weights[weights < .02] = 0
    weights /= weights.sum(1, keepdims=True)
    col = np.tile(color, (len(vs), 1))
    if shade:
        ao = np.clip(field(vs + nor*.025)/.025, .6, 1)
        col = col * (.55 + .45*ao)[:, None]
    return vs, fs, nor, col, joints, weights

def save(name, meshes):
    blob, views, accs, out_meshes = bytearray(), [], [], []
    def acc(a, comp, typ, minmax=False):
        views.append({'buffer': 0, 'byteOffset': len(blob), 'byteLength': a.nbytes})
        d = {'bufferView': len(views)-1, 'componentType': comp, 'count': len(a), 'type': typ}
        if minmax: d['min'] = a.min(0).tolist(); d['max'] = a.max(0).tolist()
        accs.append(d); blob.extend(a.tobytes()); blob.extend(b'\0' * (-len(blob) % 4))
        return len(accs)-1
    nodes = [{'name': n, 'translation': (J[n] - (J[p] if p else 0)).tolist()} for n, p, _ in BONES]
    for i, (n, p, _) in enumerate(BONES):
        if p: nodes[NAMES.index(p)].setdefault('children', []).append(i)
    ibm = np.array([np.array([1,0,0,0, 0,1,0,0, 0,0,1,0, *(-J[n]), 1]) for n in NAMES], '<f4')
    ibm_acc = acc(ibm, 5126, 'MAT4')
    roots = [0]
    for mname, plist in meshes.items():
        P, N, C, Jn, Wg, I, base = [], [], [], [], [], [], 0
        for vs, fs, nor, col, jo, we in plist:
            P.append(vs); N.append(nor); C.append(col); Jn.append(jo); Wg.append(we)
            I.append(fs + base); base += len(vs)
        f32 = lambda x: np.concatenate(x).astype('<f4')
        attrs = {'POSITION': acc(f32(P), 5126, 'VEC3', True), 'NORMAL': acc(f32(N), 5126, 'VEC3'),
                 'COLOR_0': acc(f32(C), 5126, 'VEC3'), 'JOINTS_0': acc(np.concatenate(Jn).astype('<u2'), 5123, 'VEC4'),
                 'WEIGHTS_0': acc(f32(Wg), 5126, 'VEC4')}
        idx = acc(np.concatenate(I).astype('<u4').reshape(-1), 5125, 'SCALAR')
        out_meshes.append({'primitives': [{'attributes': attrs, 'indices': idx}]})
        nodes.append({'name': mname, 'mesh': len(out_meshes)-1, 'skin': 0})
        roots.append(len(nodes)-1)
    doc = {'asset': {'version': '2.0'}, 'scene': 0, 'scenes': [{'nodes': roots}], 'nodes': nodes,
           'skins': [{'joints': list(range(len(NAMES))), 'inverseBindMatrices': ibm_acc, 'skeleton': 0}],
           'meshes': out_meshes, 'accessors': accs, 'bufferViews': views, 'buffers': [{'byteLength': len(blob)}]}
    js = json.dumps(doc).encode(); js += b' ' * (-len(js) % 4)
    with open(os.path.join(ROOT, name + '.glb'), 'wb') as f:
        f.write(struct.pack('<III', 0x46546C67, 2, 28+len(js)+len(blob)))
        f.write(struct.pack('<II', len(js), 0x4E4F534A) + js)
        f.write(struct.pack('<II', len(blob), 0x004E4942) + blob)
    print(name, sum(len(p[1]) for l in meshes.values() for p in l), 'треугольников')

SKIN, LIP, DARK, WHITE = V(.93,.73,.63), V(.80,.42,.45), V(.08,.07,.10), V(.90,.90,.92)

def character(name, top, top2, pants, shoes, hair, eye, style):
    upper, legs = [], []
    # голова и лицо
    head = [prim((0,1.585,0),(0,1.615,.005),.098,.103,'head'), prim((0,1.55,-.025),(0,1.515,-.055),.072,.034,'head'),
            prim((0,1.40,0),(0,1.52,0),.042,.040,'neck')]
    upper.append(part(head, SKIN, .0065, .03))
    for x in (-1, 1):
        upper.append(part([prim((x*.029,1.585,-.096),(x*.046,1.585,-.092),.0115,.0105,'head')], WHITE, .0035, .004, False))
        upper.append(part([prim((x*.035,1.586,-.105),(x*.036,1.582,-.105),.0085,.0085,'head')], eye, .0028, .003, False))
        upper.append(part([prim((x*.019,1.598,-.103),(x*.052,1.601,-.094),.0032,.0024,'head')], DARK, .0022, .002, False))
        upper.append(part([prim((x*.020,1.618,-.100),(x*.054,1.622,-.089),.0035,.0025,'head')], hair*.6, .0022, .002, False))
    upper.append(part([prim((0,1.570,-.102),(0,1.553,-.108),.005,.007,'head')], SKIN*.97, .003, .004, False))
    upper.append(part([prim((-.016,1.528,-.093),(.016,1.528,-.093),.0045,.0045,'head')], LIP, .0025, .003, False))
    # волосы
    h = [prim((0,1.655,.018),(0,1.665,.03),.105,.102,'head')]
    for x in (-.075,-.040,-.004,.034,.070):          # чёлка
        h.append(prim((x*.7,1.705,-.045),(x*1.15,1.628 - .006*(x > 0),-.102),.030,.008,'head'))
    for x in (-1, 1):
        h.append(prim((x*.088,1.66,-.01),(x*.104,1.50,-.028),.033,.012,'head'))
    if style == 'bob':
        for a in np.linspace(.6, 2.55, 6):
            h.append(prim((np.cos(a)*.07,1.65,np.sin(a)*.075),(np.cos(a)*.115,1.49,np.sin(a)*.105),.045,.022,'head'))
    elif style == 'tail':
        h += [prim((0,1.68,.09),(0,1.62,.17),.040,.050,'head'), prim((0,1.62,.17),(0,1.40,.20),.050,.034,'head'),
              prim((0,1.40,.20),(.02,1.22,.17),.034,.008,'head')]
    else:
        for a in np.linspace(.4, 2.75, 7):
            h.append(prim((np.cos(a)*.07,1.66,np.sin(a)*.08),(np.cos(a)*.11,1.55,np.sin(a)*.12),.040,.008,'head'))
    upper.append(part(h, hair, .0075, .012))
    if style == 'tail':
        upper.append(part([prim((0,1.665,.135),(0,1.65,.147),.047,.047,'head')], top2, .006, .004))
    if style == 'short':                                  # наушники с ушками
        band = [(np.sin(a)*.122, 1.60 + np.cos(a)*.122, .012) for a in np.linspace(-1.57, 1.57, 9)]
        acc_ = [prim(p, q, .011, .011, 'head') for p, q in zip(band, band[1:])]
        for x in (-1, 1):
            acc_ += [prim((x*.108,1.592,.012),(x*.135,1.592,.012),.038,.032,'head'),
                     prim((x*.072,1.715,.012),(x*.092,1.775,.012),.028,.003,'head')]
        upper.append(part(acc_, top2, .006, .006))
    # торс и рукава
    torso = [prim((0,.99,0),(0,1.10,0),.103,.100,'spine',.72), prim((0,1.10,0),(0,1.27,0),.100,.128,'chest',.70),
             prim((-.095,1.33,.005),(.095,1.33,.005),.063,.063,'chest',.85), prim((0,1.36,0),(0,1.42,0),.075,.05,'chest')]
    if style == 'bob':                                     # капюшон и свободный низ худи
        torso += [prim((0,1.01,0),(0,1.09,0),.122,.110,'spine',.75), prim((-.06,1.38,.085),(.06,1.38,.085),.055,.055,'chest')]
    fat = {'bob': 1.18, 'tail': 1.08, 'short': 1.0}[style]
    for s in 'lr':
        a, b, c = J['upper_'+s], J['fore_'+s], J['hand_'+s]
        torso += [prim(a, b, .050*fat, .038*fat, 'upper_'+s), prim(b, c + (b-c)*.08, .040*fat, .032*fat, 'fore_'+s)]
    upper.append(part(torso, top, .0095, .03))
    # отделка: воротник, молния, манжеты
    trim = [prim((-.04,1.415,-.028),(.04,1.415,-.028),.022,.022,'chest')]
    if style == 'tail':
        trim.append(prim((0,1.40,-.082),(0,1.02,-.076),.008,.008,'spine'))
    for s in 'lr':
        b, c = J['fore_'+s], J['hand_'+s]
        trim.append(prim(c + (b-c)*.16, c + (b-c)*.05, .037*fat, .036*fat, 'fore_'+s))
    upper.append(part(trim, top2, .0065, .008))
    for s, x in (('l', -1), ('r', 1)):                     # кисти с пальцами
        w = J['hand_'+s]
        hp = [prim(w, w + V(x*.008,-.055,-.004), .027, .029, 'hand_'+s, .7)]
        for i, dz in enumerate((-.024,-.008,.008,.022)):
            hp.append(prim(w + V(x*.008,-.055,dz), w + V(x*.004,-.108 + .008*(i == 3),dz-.012), .0095, .0075, 'hand_'+s))
        hp.append(prim(w + V(-x*.012,-.025,-.018), w + V(-x*.025,-.070,-.038), .012, .009, 'hand_'+s))
        upper.append(part(hp, SKIN, .0048, .008))
    # ноги и обувь
    lp = [prim((0,.93,0),(0,.99,0),.098,.096,'hips',.74), prim((-.05,.91,.008),(.05,.91,.008),.070,.070,'hips',.9)]
    for s in 'lr':
        a, b, c = J['thigh_'+s], J['shin_'+s], J['foot_'+s]
        lp += [prim(a, b, .080, .052, 'thigh_'+s), prim(b, c + V(0,.03,0), .053, .041, 'shin_'+s)]
    legs.append(part(lp, pants, .0095, .022))
    belt = [prim((-.075,.985,0),(.075,.985,0),.034,.034,'hips',1.9)]
    if style == 'bob':
        for s, x in (('l', -1), ('r', 1)):
            belt.append(prim(J['thigh_'+s] + V(x*.068,-.17,0), J['thigh_'+s] + V(x*.064,-.27,0), .035, .033, 'thigh_'+s))
    legs.append(part(belt, pants*.6, .0085, .008))
    boot = .20 if style == 'tail' else .13
    for s in 'lr':
        c = J['foot_'+s]
        sh = [prim((c[0],boot,0),(c[0],.075,.005),.047,.050,'foot_'+s), prim((c[0],.055,.015),(c[0],.042,-.115),.052,.040,'foot_'+s)]
        legs.append(part(sh, shoes, .007, .016))
        legs.append(part([prim((c[0],.018,.02),(c[0],.018,-.115),.048,.042,'foot_'+s)], top2 if style != 'tail' else DARK, .0065, .008))
    save(name, {'upper': upper, 'legs': legs})

if __name__ == '__main__':
    # Мика: розовое худи и каре
    character('char0', V(.93,.55,.68), V(.97,.90,.93), V(.16,.15,.21), V(.92,.91,.94), V(.95,.48,.66), V(.28,.45,.85), 'bob')
    # Рен: бирюзовый бомбер и хвост
    character('char1', V(.09,.52,.55), V(.95,.72,.20), V(.09,.10,.12), V(.16,.11,.10), V(.20,.30,.72), V(.75,.50,.10), 'tail')
    # Сора: лавандовый свитер и наушники
    character('char2', V(.62,.52,.82), V(.22,.18,.32), V(.72,.63,.50), V(.30,.24,.40), V(.90,.89,.95), V(.55,.25,.70), 'short')
