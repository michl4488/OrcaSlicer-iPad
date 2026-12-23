"""Generate an offline inspection sheet from iPadOrcaCheck's pyramid run."""
import json, sys, math
from pathlib import Path
layers = json.loads(Path(sys.argv[1]).read_text())
assert len(layers)==100
for i,l in enumerate(layers):
    assert l['index']==i+1 and abs(l['sliceZ'] - (.1+i*.2)) < .000002
    assert abs(l['area'] - (20-l['sliceZ'])**2) < .0001
    assert len(l['contours']) == 1
    # Independent oracle from the square geometry, including the closing edge.
    side = 20 - l['sliceZ']
    outer, inner = (0.50, 0.50) if i == 0 else (0.42, 0.45)
    def bead(width):
        return 0.2 * (width - 0.2) + math.pi * 0.1**2
    # For a square the classic two-step offset collapses at this side length.
    clearance = 0.78 * bead(outer) / 0.2
    if side <= outer + clearance and side**2 < (outer + clearance) * 10:
        outer -= 0.11 * bead(outer) / 0.2
    outside = max(0, 4 * (side - outer))
    # Precise wall with Inner/Outer uses half the sum of the two widths.
    inside = outside - 4 * (outer + inner)
    if inside / 4 <= 0.6 * bead(inner) / 0.2:
        inside = 0
    assert len(l['inner']) == int(inside > 0)
    assert abs(l['wallLengthMM'] - (outside + inside)) < 0.0001
    assert abs(l['wallVolumeMM3'] - (outside * bead(outer) + inside * bead(inner))) < 0.0001
    for polygon in l['contours'] + l['inner'] + l['outer']:
        assert all(0 <= v <= 20 and math.isfinite(v) for p in polygon for v in p)
    # Standard pyramid. The innermost wall center is 0.645 mm from
    # the edge and the preview reserves another 0.45 mm for the two beads.
    room = side - 2 * (0.645 + 0.45)
    assert bool(l['gyroid']) == (3 <= i < 95 and room >= math.sqrt(15))
    for line in l['gyroid']:
        assert len(line) >= 2 and line[0] != line[-1]
        assert all(abs(v-10) <= room/2 + 0.00001 for p in line for v in p)
        assert sum(math.dist(x,y) for x,y in zip(line,line[1:])) >= 0.8*bead(0.45)/0.2-0.00001
def path(polys, closed=True):
    end = ' Z' if closed else ''
    return ''.join('M'+' L'.join(f'{x:.5f} {y:.5f}' for x,y in loop)+end for loop in polys)
data = [[l['sliceZ'],l['printZ'],l['area'],path(l['contours']),path(l['outer']),path(l['inner']),
         l['wallLengthMM'],l['wallVolumeMM3'],path(l['gyroid'],False)] for l in layers]
html = '''<!doctype html>
<html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>iPad Orca 0.0.3 · Pyramid.stl</title>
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
</style><main><header><div><b>iPad Orca &nbsp; / &nbsp; 0.0.3</b><h1>Pyramid.stl</h1>
<small>Bambu Lab A1 · 0.4 mm nozzle · 0.20mm Standard @BBL A1</small></div><b>100 layers verified</b></header>
<section><div class="bed">
<svg viewBox="-2 -2 24 24" role="img" aria-label="Top view on a 1 mm grid">
<defs><pattern id="grid" width="1" height="1" patternUnits="userSpaceOnUse"><path d="M1 0H0V1" fill="none" stroke="#304655" stroke-width=".038"/></pattern></defs>
<rect width="20" height="20" fill="url(#grid)" stroke="#8495a0" stroke-width=".04"/>
<g transform="translate(0 20) scale(1 -1)" stroke-width=".09" fill="none">
<path id="contour" d="__C__" fill="#204340" fill-opacity=".72" stroke="#52e4bc"/>
<path id="gyroid" d="__G__" stroke="#54c8ff" stroke-width=".105" stroke-linejoin="round"/>
<path id="outer" d="__O__" stroke="#ff9b53"/><path id="inner" d="__I__" stroke="#ffe46e"/></g>
<text x="10" y="21.25" fill="#c6d9df" font-size=".66" text-anchor="middle">20 mm</text></svg></div>
<aside><h2>Layer <span id="number">50</span> / 100</h2>
<div class="row"><button id="prev" aria-label="Previous layer">−</button>
<input id="level" type="range" min="1" max="100" step="1" value="50" aria-label="Layer">
<button id="next" aria-label="Next layer">+</button></div>
<div class="row">Section height<strong id="z">9.90 mm</strong></div>
<div class="row">Print height<strong id="print">10.00 mm</strong></div>
<div class="row">Cross section<strong id="area">102.01 mm²</strong></div>
<div class="row">Wall length (est.)<strong id="length">__L__ mm</strong></div>
<div class="row">Wall volume (est.)<strong id="volume">__V__ mm³</strong></div>
<div class="key"><i style="background:#52e4bc"></i>Contour</div>
<div class="key"><i style="background:#ff9b53"></i>Outer wall</div>
<div class="key"><i style="background:#ffe46e"></i>Inner wall</div>
<div class="key"><i style="background:#54c8ff"></i>Gyroid · 15%<input id="showGyroid" type="checkbox" checked aria-label="Show Gyroid" style="width:22px;height:22px;margin:0 0 0 auto"></div>
<div id="notice"></div></aside></section>
<footer>Local Swift and C++ test run. Grid spacing is 1 mm. Wall estimates exclude Gyroid. No solid fill or extrusion order. This report contains no printer commands.</footer></main>
<script>
const data=__DATA__, el=id=>document.getElementById(id), slider=el('level');
const fmt=x=>x.toFixed(2);
function draw(n){
 n=Math.max(1,Math.min(n,100)); slider.value=n;
 const [z,p,a,c,o,i,length,volume,gyroid]=data[n-1];
 el('number').textContent=n; el('z').textContent=fmt(z)+' mm';el('print').textContent=fmt(p)+' mm';
 el('area').textContent=fmt(a)+' mm²';
 el('length').textContent=fmt(length)+' mm';el('volume').textContent=volume.toFixed(3)+' mm³';
 el('gyroid').setAttribute('d',gyroid);
 el('contour').setAttribute('d',c);el('inner').setAttribute('d',i);el('outer').setAttribute('d',o);
 el('prev').disabled=n===1;el('next').disabled=n===100;
 el('notice').textContent=!o?'The tip is narrower than one outer wall.':!i?'Only the outer wall fits here.':n<=3?'Bottom shell reserved.':!gyroid?'Area below the sparse infill threshold.':'';
}
el('showGyroid').onchange=e=>el('gyroid').style.display=e.target.checked?'':'none';
slider.oninput=()=>draw(+slider.value);el('prev').onclick=()=>draw(+slider.value-1);el('next').onclick=()=>draw(+slider.value+1);
draw(50);
</script></html>'''
html=html.replace('__G__',data[49][8]).replace('__L__',f'{data[49][6]:.2f}').replace('__V__',f'{data[49][7]:.3f}')
for key,val in zip(('__C__','__O__','__I__'),data[49][3:]): html=html.replace(key,val)
Path(sys.argv[2]).write_text(html.replace('__DATA__',json.dumps(data)))
