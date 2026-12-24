"""Generate an offline inspection sheet from iPadOrcaCheck's pyramid run."""
import json, sys, math
from pathlib import Path
def verify(filename, cube):
    layers = json.loads(Path(filename).read_text())
    assert len(layers)==100
    previous = None
    changes = 0
    for i,l in enumerate(layers):
        assert l['index']==i+1 and abs(l['sliceZ'] - (.1+i*.2)) < .000002
        side = 20 if cube else 20 - l['sliceZ']
        assert abs(l['area'] - side**2) < .0001
        assert len(l['contours']) == 1
        # Independent oracle from the square geometry, including the closing edge.
        outer, inner = (0.50, 0.50) if i == 0 else (0.42, 0.45)
        def bead(width):
            return 0.2 * (width - 0.2) + math.pi * 0.1**2
        # For a square the classic two-step offset collapses at this side length.
        clearance = 0.78 * bead(outer) / 0.2
        if side <= outer + clearance and side**2 < (outer + clearance) * 10:
            outer -= 0.11 * bead(outer) / 0.2
        wall_side = side - (0.15 if i == 0 else 0)
        outside = max(0, 4 * (wall_side - outer))
        # Precise wall with Inner/Outer uses half the sum of the two widths.
        inside = outside - 4 * (outer + inner)
        if (cube and i == 99) or inside / 4 <= 0.6 * bead(inner) / 0.2:
            inside = 0
        assert len(l['inner']) == int(inside > 0)
        assert abs(l['wallLengthMM'] - (outside + inside)) < 0.0001
        assert abs(l['wallVolumeMM3'] - (outside * bead(outer) + inside * bead(inner))) < 0.0001
        for polygon in l['contours'] + l['inner'] + l['outer']:
            assert all(0 <= v <= 20 and math.isfinite(v) for p in polygon for v in p)
        # Material estimates exclude contours, travel and aggregate wall
        # fields. The checker may run with or without a filament diameter.
        material = l['estimatedMaterial']
        roles = material['volumeByRoleMM3']
        assert set(roles) == {'innerWall', 'outerWall', 'gyroid', 'topShell', 'bottomShell',
                              'solidInfill', 'internalBridge'}
        assert math.isclose(roles['innerWall'] + roles['outerWall'], l['wallVolumeMM3'])
        assert math.isclose(math.fsum(roles.values()), material['modelVolumeMM3'])
        if 'filamentDiameterMM' in material:
            cross_section = math.pi * (material['filamentDiameterMM'] / 2)**2
            assert not material['missingInputs']
            assert math.isclose(material['modelVolumeMM3'], cross_section * material['filamentLengthMM'])
        else:
            assert material['missingInputs'] == ['filamentDiameterMM']
            assert 'filamentLengthMM' not in material
        # Straight travel links must begin and end at material path endpoints.
        endpoints = {tuple(p) for role in ('outer','inner','bottom','top','solid','bridge','gyroid')
                     for line in l[role] for p in (line[0],line[-1])}
        assert all(tuple(p) in endpoints and tuple(q) in endpoints and p != q for p,q in l['travel'])
        assert abs(sum(math.dist(p,q) for p,q in l['travel']) - l['travelMM']) < 1e-6
        assert bool(l['travel']) == bool(l['inner'] or l['top'])
        # Reconstruct role lengths from unplanned geometry, including
        # implicit wall closures and every explicit solid turn exactly once.
        mapping = dict(outer='outerWall', inner='innerWall', gyroid='gyroid', bottom='bottomShell',
                       top='topShell', solid='solidInfill', bridge='internalBridge')
        motion = l['motion']
        distances = motion['materialByRoleMM']
        assert set(distances) == {name for key,name in mapping.items() if l[key]}
        for key, name in mapping.items():
            segments = (line + line[:1] if key in ('inner','outer') else line for line in l[key])
            expected = math.fsum(math.dist(p,q) for line in segments for p,q in zip(line,line[1:]))
            assert math.isclose(expected, distances.get(name, 0), abs_tol=1e-8)
        link = motion.get('incoming')
        if endpoints and previous:
            z, exits = previous
            assert link and link['fromZ'] == z and link['toZ'] == l['printZ']
            assert tuple(link['start']) in exits and link['end'] == (l['inner'] or l['outer'])[0][0]
            distance = math.dist([*link['start'],z], [*link['end'],l['printZ']])
            assert math.isclose(distance, link['lengthMM'])
            changes += 1
        else:
            assert link is None
        if endpoints:
            previous = l['printZ'], endpoints
        # Desktop layer membership for the standard cube and pyramid.
        mixed = not cube and 3 <= i < 68
        tip = not cube and i in (86,87)
        assert bool(l['bottom']) == (i < 3)
        rim = cube and i == 94
        assert bool(l['top']) == (cube and i >= 96)
        assert bool(l['bridge']) == (i == (95 if cube else 68))
        assert bool(l['solid']) == (rim or (not cube and 3 <= i < 88 and i != 68))
        assert bool(l['gyroid']) == (3 <= i < (95 if cube else 68))
        inner_pitch, solid_pitch = bead(0.45)/0.2, bead(0.42)/0.2
        wall = 0.42/2 + (0.42+0.45)/2
        no_overlap = wall + inner_pitch/2
        fill_edge = no_overlap - 0.15*(inner_pitch+solid_pitch)/2
        # The pyramid narrows 0.1 mm per side per layer. Four projected
        # layers plus the shell regularization overlap bound sparse fill.
        boundary = fill_edge + (0.4 + 0.2*1.05*solid_pitch if mixed else 0)
        def strokes(paths, pitch):
            for path in paths:
                assert len(path) % 2 == 0
                for a, b in zip(path[1::2], path[2::2]):
                    assert 0 < math.dist(a,b) <= 2*pitch + 0.00001
                    assert min(abs(a[i]-b[i]) for i in (0,1)) < 0.00001
                yield from zip(path[::2], path[1::2])

        solid = l['bottom'] + l['top'] + l['solid']
        if rim:
            boundary += solid_pitch
        if mixed or tip or rim:
            loop, = l['solid']
            assert len(loop) == 5 and loop[0] == loop[-1]
            radius = (side/2 - (no_overlap+boundary)/2 if mixed or rim else (side/2-no_overlap)/2)
            for x,y in loop:
                assert abs(abs(x-10)-radius) < 0.003 and abs(abs(y-10)-radius) < 0.003
            assert abs(sum(map(math.dist,loop,loop[1:])) - 8*radius) < 0.024
        elif solid:
            margin = 0.825 + 0.75*bead(0.50)/0.2 if i == 0 else fill_edge + solid_pitch/2
            if cube and i == 99:
                margin = 0.21 + 0.30 * solid_pitch
            if l['solid']:
                margin = no_overlap + solid_pitch/2
            room = side - 2 * margin
            sign = (-1)**i
            positions = []
            for j, ((x,y),(u,v)) in enumerate(strokes(solid, bead(outer)/0.2)):
                if cube:
                    assert (v > y) == ((j % 2 == 0) != (i == 99))
                assert abs((u-x)-sign*(v-y)) < 0.00001
                assert max(abs(c-10) for c in (x,y,u,v)) <= room/2 + 0.00001
                positions.append((x-sign*y) / math.sqrt(2))
            nominal = bead(outer)/0.2
            span = room * math.sqrt(2)
            intervals = math.floor(span / nominal)
            gap = min(nominal * 1.2, span / intervals) if intervals else nominal
            assert all(abs(abs(q-p)-gap) < 0.00001 for p,q in zip(positions,positions[1:]))
            if cube:
                assert len(positions) == intervals
        if l['bridge']:
            # Parallel straight passes with alternating direction, 0.4 mm
            # nozzle plus Orca's 0.05 mm extra bridge spacing.
            rows = list(strokes(l['bridge'], 0.45))
            assert len(rows) > 1
            (x,y),(u,v) = rows[0]
            length = math.hypot(u-x,v-y)
            dx, dy = (u-x)/length, (v-y)/length
            last = None
            for j, ((x,y),(u,v)) in enumerate(rows):
                assert max(abs(c-10) for c in (x,y,u,v)) <= side/2 - fill_edge - 0.225 + 1e-5
                assert abs((u-x)*dy - (v-y)*dx) < 0.0001
                assert ((u-x)*dx + (v-y)*dy) * (-1)**j > 0
                pos = x*dy - y*dx
                if last is not None:
                    assert abs(abs(pos-last) - 0.45) < 0.0001
                last = pos
        reach = side/2 - boundary - inner_pitch/2
        for line in l['gyroid']:
            assert len(line) >= 2 and line[0] != line[-1]
            assert all(abs(v-10) <= reach + 0.00001 for p in line for v in p)
            assert sum(math.dist(x,y) for x,y in zip(line,line[1:])) >= 0.8*bead(0.45)/0.2-0.00001
    # Compare identical waves starting after the last wall or solid ring.
    # Exclude travel to that ring from both measurements.
    raw = planned = 0
    for layer in layers:
        if not layer['gyroid']:
            continue
        anchor = layer['outer'][0][0]
        lead = math.dist(layer['inner'][0][0], anchor)
        for ring in layer['solid']:
            lead += math.dist(anchor, ring[0])
            anchor = ring[-1]
        planned += layer['travelMM'] - lead
        for wave in layer['gyroid']:
            raw += math.dist(anchor, wave[0])
            anchor = wave[-1]
    assert 0 < planned < raw
    assert changes == (99 if cube else 97)
    print(f"{'Cube' if cube else 'Pyramid'} Gyroid travel, raw {raw:.2f} mm, planned {planned:.2f} mm")
    return layers

def path(polys, closed=True):
    end = ' Z' if closed else ''
    return ''.join('M'+' L'.join(f'{x:.5f} {y:.5f}' for x,y in loop)+end for loop in polys)
def dataset(layers):
    return [[l['sliceZ'],l['printZ'],l['area'],path(l['contours']),path(l['outer']),path(l['inner']),
             l['wallLengthMM'],l['wallVolumeMM3'],path(l['gyroid'],False),
             path(l['bottom'],False),path(l['top'],False),path(l['solid'],False),
             path(l['travel'],False),l['travelMM'],path(l['bridge'],False)] for l in layers]

models = {'Pyramid': dataset(verify(sys.argv[1], False))}
if len(sys.argv) > 3:
    models['Cube'] = dataset(verify(sys.argv[3], True))
default = 'Cube' if 'Cube' in models else 'Pyramid'
number = 100 if default == 'Cube' else 50
initial = models[default][number-1]
html = '''<!doctype html>
<html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>iPad Orca 0.0.3 · __MODEL__.stl</title>
<style>
*{box-sizing:border-box}body{margin:0;background:#f1f5f7;color:#10273a;font:16px -apple-system,BlinkMacSystemFont,Arial,sans-serif}
main{max-width:980px;margin:3vw auto;padding:16px}header,.row{display:flex;align-items:center;justify-content:space-between;gap:10px}
header{margin-bottom:20px}b{color:#00785e}h1{font-size:clamp(22px,4vw,36px);letter-spacing:-.03em;margin:10px 0}
small,footer{color:#485f72;line-height:1.55}section{display:grid;grid-template-columns:minmax(0,1.35fr) minmax(290px,1fr);background:white;overflow:hidden;border-radius:20px;border:1px solid #d5e0e6}
svg{display:block;width:100%;height:auto}.bed{background:#0b1c2a;align-content:center}aside{padding:24px;align-self:center}
h2{font-size:24px;margin:0 0 12px}.row{padding:12px 0;border-bottom:1px solid #e6eaed;font-variant-numeric:tabular-nums}
input{display:block;width:100%;accent-color:#008260;margin:14px 0;height:32px}
button{color:#066954;background:#e6f4ef;border:none;border-radius:9px;font:inherit;font-weight:bold;min-width:45px;padding:12px;cursor:pointer}
button:disabled{opacity:.42}.key{display:flex;gap:9px;align-items:center;margin:14px 0}i{width:24px;height:5px;border-radius:3px}
footer{padding:18px 0;font-size:14px}#notice{min-height:36px;font-size:14px;color:#86511b}
@media(max-width:680px){section{grid-template-columns:auto}aside{padding:18px}svg{max-height:42vh}main{margin:0 auto}header{flex-wrap:wrap}}
</style><main><header><div><b>iPad Orca &nbsp; / &nbsp; 0.0.3</b><h1 id="model">__MODEL__.stl</h1>
<small>Bambu Lab A1 · 0.4 mm nozzle · 0.20mm Standard @BBL A1</small></div><b>__COUNT__ layers verified</b></header>
<nav style="display:flex;flex-wrap:wrap;gap:8px;margin-bottom:12px">
__MODELS__
<button data-layer="1">Bottom · 1</button><button data-layer="50">Middle · 50</button><button data-layer="100">Last · 100</button>
<button id="beforeBridge">Before bridge</button><button id="atBridge">Internal bridge</button>
</nav>
<section><div class="bed">
<svg viewBox="-2 -2 24 24" role="img" aria-label="Top view on a 1 mm grid">
<defs><pattern id="grid" width="1" height="1" patternUnits="userSpaceOnUse"><path d="M1 0H0V1" fill="none" stroke="#304655" stroke-width=".038"/></pattern></defs>
<rect width="20" height="20" fill="url(#grid)" stroke="#8495a0" stroke-width=".04"/>
<g transform="translate(0 20) scale(1 -1)" stroke-width=".09" fill="none">
<path id="contour" d="__C__" fill="#204340" fill-opacity=".72" stroke="#52e4bc"/>
<g id="shells" stroke-width=".15">
<path id="bottom" d="__BOTTOM__" stroke="#ff80af"/>
<path id="top" d="__TOP__" stroke="#a2ec69"/>
<path id="solid" d="__SOLID__" stroke="#c598ff"/>
</g>
<path id="bridge" d="__BRIDGE__" stroke="#ff615c" stroke-width=".15"/>
<path id="gyroid" d="__G__" stroke="#54c8ff" stroke-width=".105" stroke-linejoin="round"/>
<path id="outer" d="__O__" stroke="#ff9b53"/><path id="inner" d="__I__" stroke="#ffe46e"/>
<path id="travel" stroke="white" stroke-width=".06" stroke-dasharray=".22 .16" style="display:none"/></g>
<text x="10" y="21.25" fill="#c6d9df" font-size=".66" text-anchor="middle">20 mm</text></svg></div>
<aside><h2>Layer <span id="number">__N__</span> / 100</h2>
<div class="row"><button id="prev" aria-label="Previous layer">−</button>
<input id="level" type="range" min="1" max="100" step="1" value="__N__" aria-label="Layer">
<button id="next" aria-label="Next layer">+</button></div>
<div class="row">Section height<strong id="z">__Z__ mm</strong></div>
<div class="row">Print height<strong id="print">__PZ__ mm</strong></div>
<div class="row">Cross section<strong id="area">__A__ mm²</strong></div>
<div class="row">Wall length (est.)<strong id="length">__L__ mm</strong></div>
<div class="row">Wall volume (est.)<strong id="volume">__V__ mm³</strong></div>
<div class="key"><i style="background:#52e4bc"></i>Contour</div>
<div class="key"><i style="background:#ff9b53"></i>Outer wall</div>
<div class="key"><i style="background:#ffe46e"></i>Inner wall</div>
<div class="key"><i style="background:#54c8ff"></i>Gyroid · 15%<input id="showGyroid" type="checkbox" checked aria-label="Show Gyroid" style="width:22px;height:22px;margin:0 0 0 auto"></div>
<div class="key"><i id="swatch" style="background:#a2ec69"></i><span id="role">__ROLE__</span><input id="showSolid" type="checkbox" checked aria-label="Show solid lines" style="width:22px;height:22px;margin:0 0 0 auto"></div>
<div class="key"><i style="background:#ff615c"></i>Internal bridge<input id="showBridge" type="checkbox" checked aria-label="Show internal bridge" style="width:22px;height:22px;margin:0 0 0 auto"></div>
<div class="key"><i style="height:0;border-top:3px dashed #485f72"></i>Travel · <span id="travelLength"></span><input id="showTravel" type="checkbox" aria-label="Show layer travel" style="width:22px;height:22px;margin:0 0 0 auto"></div>
<div id="notice"></div></aside></section>
<footer>Local Swift and C++ test run. Grid spacing is 1 mm. Wall estimates exclude all infill. Dashed lines show estimated travel between all paths on this layer, including hidden paths. No collision checks. This report contains no printer commands.</footer></main>
<script>
const models=__DATA__, el=id=>document.getElementById(id), slider=el('level');
let model='__MODEL__';
const fmt=x=>x.toFixed(2);
function draw(n){
 n=Math.max(1,Math.min(n,100)); slider.value=n;
 const [z,p,a,c,o,i,length,volume,gyroid,bottom,top,solid,travel,travelMM,bridge]=models[model][n-1];
 el('model').textContent=model+'.stl';
 el('bottom').setAttribute('d',bottom);el('top').setAttribute('d',top);el('solid').setAttribute('d',solid);
 el('role').textContent=bottom?'Bottom · Monotonic':top?'Top · Monotonic line':solid?'Internal solid':'Solid fill';
 el('swatch').style.background=bottom?'#ff80af':top?'#a2ec69':'#c598ff';
 el('number').textContent=n; el('z').textContent=fmt(z)+' mm';el('print').textContent=fmt(p)+' mm';
 el('area').textContent=fmt(a)+' mm²';
 el('length').textContent=fmt(length)+' mm';el('volume').textContent=volume.toFixed(3)+' mm³';
 el('travel').setAttribute('d',travel);
 el('travelLength').textContent=fmt(travelMM)+' mm';
 el('bridge').setAttribute('d',bridge);
 el('gyroid').setAttribute('d',gyroid);
 el('contour').setAttribute('d',c);el('inner').setAttribute('d',i);el('outer').setAttribute('d',o);
 el('prev').disabled=n===1;el('next').disabled=n===100;
 el('notice').textContent=!o?'The tip is narrower than one outer wall.':bridge?'Internal bridge over Gyroid · estimated direction':model==='Cube'&&n===100?'Single outer wall on the top surface.':model==='Cube'&&n===95?'Solid rim below the bridge.':!i?'Only the outer wall fits here.':bottom?'Bottom shell · 3 layers':top?'Top shell · 5 layers':solid&&gyroid?'Solid band under sloping walls with Gyroid inside.':solid?'Solid core near the tip.':gyroid?'Sparse infill.':'No room for fill.';
}
document.querySelectorAll('[data-model]').forEach(b=>b.onclick=()=>{model=b.dataset.model;draw(model==='Cube'?100:50)});
document.querySelectorAll('[data-layer]').forEach(b=>b.onclick=()=>draw(+b.dataset.layer));
el('showTravel').onchange=e=>el('travel').style.display=e.target.checked?'':'none';
el('beforeBridge').onclick=()=>draw(model==='Cube'?95:68);
el('atBridge').onclick=()=>draw(model==='Cube'?96:69);
el('showBridge').onchange=e=>el('bridge').style.display=e.target.checked?'':'none';
el('showSolid').onchange=e=>el('shells').style.display=e.target.checked?'':'none';
el('showGyroid').onchange=e=>el('gyroid').style.display=e.target.checked?'':'none';
slider.oninput=()=>draw(+slider.value);el('prev').onclick=()=>draw(+slider.value-1);el('next').onclick=()=>draw(+slider.value+1);
draw(__N__);
</script></html>'''
buttons = ''.join(f'<button data-model="{m}">{m}.stl</button>' for m in models)
values = dict(MODEL=default, MODELS=buttons, N=number, COUNT=len(models)*100,
              ROLE='Top · Monotonic line' if default == 'Cube' else 'Solid fill',
              Z=f'{initial[0]:.2f}', PZ=f'{initial[1]:.2f}', A=f'{initial[2]:.2f}',
              L=f'{initial[6]:.2f}', V=f'{initial[7]:.3f}', DATA=json.dumps(models))
for key, idx in zip(('C','O','I','G','BOTTOM','TOP','SOLID','BRIDGE'), (3,4,5,8,9,10,11,14)):
    values[key] = initial[idx]
for key, value in values.items():
    html = html.replace(f'__{key}__', str(value))
Path(sys.argv[2]).write_text(html)
