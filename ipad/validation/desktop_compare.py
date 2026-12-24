"""Offline geometry comparison with the OrcaSlicer 2.5.4 CLI. Never sends a job."""
import argparse
from collections import Counter
import json
import math
from pathlib import Path
import struct
import subprocess
import tempfile

IPAD = Path(__file__).resolve().parents[1]
PIN = '70c9b1616166ebc3c307f94859e8b5a7bdce2d16'
PRESETS = {'machine': 'Bambu Lab A1 0.4 nozzle', 'process': '0.20mm Standard @BBL A1',
           'filament': 'Bambu PLA Basic @BBL A1'}
ROLES = {'Inner wall': 'inner', 'Outer wall': 'outer', 'Sparse infill': 'gyroid',
         'Bottom surface': 'dense', 'Top surface': 'dense', 'Internal solid infill': 'dense',
         'Internal Bridge': 'bridge'}


def preset(kind, name, parents=()):
    if kind not in PRESETS or not isinstance(name, str) or not name or '/' in name or name in parents:
        raise ValueError(f'Invalid or cyclic {kind} preset: {name}')
    path = f'resources/profiles/BBL/{kind}/{name}.json'
    item = json.loads(subprocess.check_output(['git', 'show', f'{PIN}:{path}'], cwd=IPAD))
    parent = item.pop('inherits', None)
    if item.get('name') != name:
        raise ValueError(f'Preset name mismatch: {name}')
    return (preset(kind, parent, parents + (name,)) if parent is not None else {}) | item


def fixtures(directory):
    yield IPAD / 'Cube.stl'
    yield IPAD / 'Pyramid.stl'
    # Triangulate exposed faces of 20 mm solids on a regular grid.
    for name, n in [('Step', 2), ('Hollow', 3)]:
        cells = {(x, y, z) for x in range(n) for y in range(n) for z in range(n)
                 if not (x == z == 1 if name == 'Step' else x == y == 1)}
        triangles = []
        for cell in sorted(cells):
            for axis in range(3):
                for sign in (-1, 1):
                    neighbor = list(cell)
                    neighbor[axis] += sign
                    if tuple(neighbor) in cells:
                        continue
                    face = []
                    for a, b in [(0, 0), (1, 0), (1, 1), (0, 1)]:
                        p = list(cell)
                        p[axis] += sign > 0
                        p[(axis+1) % 3] += a
                        p[(axis+2) % 3] += b
                        face.append([v*20/n for v in p])
                    if sign < 0:
                        face.reverse()
                    for i in (1, 2):
                        triangles.append(struct.pack('<12fH', 0, 0, 0, *face[0], *face[i], *face[i+1], 0))
        path = directory / (name + '.stl')
        path.write_bytes(struct.pack('<80sI', b'', len(triangles)) + b''.join(triangles))
        yield path


def desktop(lines, sample=None, sample_z=10, bridges=None, ledge=None, amounts=None, entries=None, turns=None):
    # This reader deliberately supports only this linear, single-object export.
    # A feature label stays active across layer boundaries (e.g. the pyramid tip).
    layers = {}
    role = point = None
    printing = relative = False
    for line in lines:
        if line.startswith('; Z_HEIGHT:'):
            z = round(float(line.split(':')[1]), 4)
            layers[z] = {}
        elif line.startswith('; FEATURE:'):
            role = line.split(': ')[1].strip()
        elif line.startswith('; printing object '):
            printing = True
        elif line.startswith('; stop printing object'):
            printing = False
        words = line.split(';', 1)[0].split()
        if not words:
            continue
        command = words[0]
        if command in ('M82', 'M83'):
            relative = command == 'M83'
        if command in ('G91', 'G2', 'G3') and printing:
            raise ValueError('Expected absolute linear XY moves')
        if command not in ('G0', 'G1'):
            continue
        args = {w[0]: float(w[1:]) for w in words[1:] if w[0] in 'XYE'}
        if not ('X' in args or 'Y' in args):
            continue
        end = (args.get('X', point[0] if point else None), args.get('Y', point[1] if point else None))
        if printing and args.get('E', 0) > 0:
            if not relative or not point or role not in ROLES:
                raise ValueError(f'Unexpected extrusion in {role}: {line}')
            length = math.dist(point, end)
            if length:
                if amounts is not None:
                    amounts.append(args['E'])
                key = ROLES[role]
                # The two square fixtures have diagonal strokes. Axis-aligned
                # dense moves approximate boundary turns in the desktop export.
                if turns is not None and key in ('dense', 'bridge') and min(
                        abs(a-b) for a,b in zip(point, end)) < .003:
                    turns[z] += length
                if entries is not None:
                    visit = entries.setdefault(z, [key, point, end])
                    visit[2] = end
                if ledge is not None and z in (9, 9.2, 9.4, 9.8, 10):
                    feature = 'solid' if role == 'Internal solid infill' else key
                    ledge.setdefault(z, {}).setdefault(feature, []).append((point, end))
                if key == 'bridge' and bridges is not None:
                    bridges.setdefault(z, []).append((point, end))
                if sample is not None and z == sample_z and key in sample:
                    sample[key].append((point, end))
                layers[z][key] = layers[z].get(key, 0) + length
        point = end
    return layers


def compare_first_walls(code, layers, model):
    # All four fixtures have axis-aligned walls and a 20 mm footprint
    # centered on the A1 bed. Compare both sides of each hole separately.
    def positions(segments, axis, origin):
        return sorted({round(a[axis] - origin, 4) for a,b in segments
                       if abs(a[axis] - b[axis]) < .0001 and math.dist(a,b) > .5})

    peak = 0.0
    expected = 4 if model == 'Hollow' else 2
    for layer in layers[:2]:
        walls = {'outer': [], 'inner': []}
        desktop(code, walls, round(layer['printZ'], 4))
        for kind, moves in walls.items():
            preview = [(a,b) for path in layer[kind] for a,b in zip(path, path[1:] + path[:1])]
            for axis in (0,1):
                a, b = positions(moves, axis, 118), positions(preview, axis, 0)
                if len(a) != expected or len(b) != expected:
                    raise ValueError(f'{model} missing wall or hole at layer {layer["index"]}: {a} / {b}')
                peak = max(peak, *(abs(x-y) for x,y in zip(a,b)))
    print(f'First two layers, maximum wall offset error {peak:.4f} mm')
    if peak > .001:
        raise ValueError(f'{model} first layer compensation or second layer changed')


def compare_turns(model, reference, layers):
    if model not in ('Cube.stl', 'Hollow.stl'):
        return
    heights = (.2, .4, .6, 19.2, 19.4, 19.6, 19.8)
    total = 0
    for layer in layers:
        z = round(layer['printZ'], 4)
        links = [math.dist(a,b) for key in ('bottom', 'top', 'bridge') for path in layer[key]
                 for a,b in zip(path[1::2], path[2::2])]
        length = math.fsum(links)
        if z == 20 and links:
            raise ValueError('The final top must have separate strokes')
        if z in heights:
            if not .70 * reference[z] < length < 1.15 * reference[z]:
                raise ValueError(f'{model} unexpected contour turns at {z}: {length} vs {reference[z]}')
            total += length
    expected = math.fsum(reference[z] for z in heights)
    print(f'Boundary turns desktop / preview {expected:.2f} / {total:.2f} mm')


def compare_entries(model, entries, layers):
    # First and last positive model XY moves. The direct 3D link
    # excludes Z hops, wipes and the rest of the printer trajectory.
    occupied = [layer for layer in layers if layer['motion']['materialByRoleMM']]
    if [round(layer['printZ'], 4) for layer in occupied] != list(entries):
        raise ValueError('Desktop material layer sequence differs')
    rows = list(entries.items())
    direct = math.fsum(math.dist((*a[2], z), (*b[1], w))
                       for (z, a), (w, b) in zip(rows, rows[1:]))
    changes = math.fsum(layer['motion'].get('incoming', {}).get('lengthMM', 0) for layer in layers)
    total = changes + math.fsum(layer['travelMM'] for layer in layers)
    print(f'Straight layer links desktop / preview {direct:.3f} / {changes:.3f} mm, total preview travel {total:.3f} mm')
    # Previous total travel at e0209939. A shorter change alone can
    # conceal a detour through the current layer.
    baseline = {'Cube.stl': 3239.910, 'Pyramid.stl': 1874.098, 'Step.stl': 3272.394, 'Hollow.stl': 9385.748}
    if total > baseline[model] + .001:
        raise ValueError('Combined travel exceeds the layer-local baseline')
    if model not in ('Cube.stl', 'Pyramid.stl'):
        return
    # Both 20 mm models are centered on the 256 mm bed. Exclude
    # first-layer shrinkage and the narrow tip. Symmetric corner choices
    # may differ, so test alignment and corner radius independently.
    corners, drift = set(), 0
    for index in range(1, 80):
        key, start, _ = rows[index][1]
        layer = occupied[index]
        incoming = layer['motion']['incoming']
        if key != 'inner' or incoming['end'] != layer['inner'][0][0]:
            raise ValueError('Expected the first inner wall at the layer start')
        corners.add(tuple(x > 128 for x in start))
        drift = max(drift, *(abs(abs(x-128) - abs(y-10)) for x,y in zip(start, incoming['end'])))
    print(f'Seam desktop corners {sorted(corners)}, maximum absolute offset difference {drift:.4f} mm')
    if len(corners) != 1 or drift > .002:
        raise ValueError('Aligned wall entry changed')


def mobile(report):
    layers = {}
    for layer in report:
        lengths = {}
        for role in ('inner', 'outer', 'gyroid', 'bottom', 'top', 'solid', 'bridge'):
            key = role if role in ('inner', 'outer', 'gyroid', 'bridge') else 'dense'
            for path in layer[role]:
                if role in ('inner', 'outer'):
                    path = path + path[:1]
                lengths[key] = lengths.get(key, 0) + sum(map(math.dist, path, path[1:]))
        planned = math.fsum(layer['motion']['materialByRoleMM'].values())
        if not math.isclose(planned, math.fsum(lengths.values()), abs_tol=1e-8):
            raise ValueError('Motion planner changed material length')
        layers[round(layer['printZ'], 4)] = lengths
    return layers


def bridge_angles(bridges, layers):
    # Compare the dominant direction of long strokes, ignoring short joins.
    def direction(segments):
        votes = Counter(round(math.degrees(math.atan2(q[1]-p[1], q[0]-p[0])), 1) % 180
                        for p, q in segments if math.dist(p, q) > 1)
        if not votes:
            raise ValueError('Missing long internal bridge strokes')
        return votes.most_common(1)[0][0]

    for layer in layers:
        z = round(layer['printZ'], 4)
        if z in bridges:
            a = direction(bridges[z])
            b = direction((p, q) for path in layer['bridge'] for p, q in zip(path, path[1:]))
            delta = min(abs(a-b), 180-abs(a-b))
            print(f'Bridge at Z {z:g} mm, degrees {a:.1f} / {b:.1f}, difference {delta:.1f}')
            if delta > 2.0:
                raise ValueError(f'Bridge direction differs by more than 2 degrees at Z {z:g}')


def cube_sample(sample, layer):
    # Align the two squares by their outer walls. Sample the wave phase
    # away from the boundary where desktop also joins adjacent waves.
    def measure(segments):
        def span(key, axis=0):
            xs = [p[axis] for pair in segments[key] for p in pair]
            return min(xs), max(xs)
        center = sum(span('outer')) / 2
        center_y = sum(span('outer', 1)) / 2
        clearance = span('gyroid')[0] - span('inner')[0]
        crossings = []
        for (x,y),(u,v) in segments['gyroid']:
            if min(x,u) <= center < max(x,u):
                offset = y + (v-y)*(center-x)/(u-x) - center_y
                if abs(offset) < 8:
                    crossings.append(round(offset, 3))
        return round(clearance, 3), sorted(crossings)
    mobile_segments = {k: [(a, b) for line in layer[k] for a, b in zip(line, line[1:])]
                       for k in sample}
    print('Layer 50, left inner wall to sparse X extent (mm), centerline crossings (mm from center)')
    a, b = measure(sample), measure(mobile_segments)
    print('Desktop', a, 'preview', b)
    if (len(a[1]) != 5 or len(b[1]) != 5 or abs(a[0]-b[0]) > 0.002 or
            any(abs(x-y) > 0.002 for x,y in zip(a[1], b[1]))):
        raise ValueError('Cube Gyroid registration differs by more than 0.002 mm')


def pyramid_sample(sample, layer):
    # At Z = 0.8 the first sparse layer also carries a solid band. Derive
    # the center from the inner wall so plate translation is irrelevant.
    def measure(points):
        center = [(min(axis) + max(axis))/2 for axis in zip(*points['inner'])]
        def inset(role):
            radius = max(max(abs(x-center[0]), abs(y-center[1])) for x,y in points[role])
            return (20 - layer['sliceZ'])/2 - radius
        return inset('dense'), inset('gyroid')
    a = measure({role: [p for pair in lines for p in pair] for role, lines in sample.items()})
    b = measure({role: [p for path in layer[key] for p in path] for role, key in
                 [('inner', 'inner'), ('dense', 'solid'), ('gyroid', 'gyroid')]})
    print(f'Layer 4, minimum inset (mm), solid {a[0]:.3f} / {b[0]:.3f}, Gyroid {a[1]:.3f} / {b[1]:.3f}')
    if any(abs(x-y) > 0.003 for x,y in zip(a,b)):
        raise ValueError('Pyramid band or Gyroid inset differs by more than 0.003 mm')


def step_sample(samples, layers):
    # Use the full-width outer wall to remove the desktop bed translation.
    # The continued half of the model is on the left of X=10 mm.
    def bounds(paths):
        xs = [p[0] for path in paths for p in path]
        return min(xs), max(xs)

    def measure(n, role):
        ref = samples[round(n * 0.2, 4)]
        left, right = bounds(ref['outer'])
        center = (left + right) / 2
        a = [x - center + 10 for x in bounds(ref[role])]
        b = bounds(layers[n-1][role])
        return a, b

    rim = measure(45, 'solid')
    bridge = measure(46, 'bridge')
    sparse = measure(46, 'gyroid')
    after = measure(47, 'gyroid')
    for label, values in [('rim', rim), ('bridge', bridge), ('sparse', sparse),
                          ('sparse above', after)]:
        print('Step', label, 'X bounds (mm)', ' / '.join(
            f'{a:.3f}..{b:.3f}' for a, b in values))
    if any(layers[i-1]['bridge'] for i in (45, 47)):
        raise ValueError('Unexpected bridge immediately below or above the ledge bridge')
    for i in (0, 1):
        # Diagonal anchored strokes can overlap the sparse X projection on
        # desktop. Test actual mobile separation and compare projections.
        if not (bridge[i][0] < 10 and abs(rim[i][1]-bridge[i][1]) < 0.05):
            raise ValueError('Outer bridge end misses the ledge support rim')
        if after[i][1] >= 10:
            raise ValueError('Sparse fill enters the exposed roof')
    if abs(bridge[0][0]-bridge[1][0]) > 0.8:
        raise ValueError('Lower bridge reach differs by more than 0.8 mm')
    if abs(sparse[0][1]-sparse[1][1]) > 0.65 or abs(after[0][1]-after[1][1]) > 0.01:
        raise ValueError('Unexpected Gyroid boundary at the ledge')
    # A closed wall clipped into arbitrary open segments would be closed
    # again by the mobile path ABI. Record the reference before changing it.
    for n in (49, 50):
        a, b = measure(n, 'inner')
        print(f'Step layer {n} right inner wall X (mm) {a[1]:.3f} / {b[1]:.3f}')
        if abs(a[1] - (19.355 if n == 49 else 9.376)) > 0.01:
            raise ValueError('Desktop partial top wall reference changed')
        if not 9 < b[1] < 20 or abs(a[0] - b[0]) > 0.01:
            raise ValueError('Missing continuing inner wall')


def compare(model, reference, preview):
    print(model, 'desktop / preview')
    for role in ('any', 'inner', 'outer', 'gyroid', 'dense', 'bridge'):
        def measure(layers):
            if role == 'any':
                return {z: sum(row.values()) for z, row in layers.items() if row}
            if role == 'dense':
                # Internal bridges are a subset of dense paths.
                return {z: row.get('dense', 0) + row.get('bridge', 0) for z, row in layers.items()
                        if 'dense' in row or 'bridge' in row}
            return {z: row[role] for z, row in layers.items() if role in row}
        a, b = measure(reference), measure(preview)
        print(f'{role:7} layers {len(a):3} / {len(b):3}   differing Z {len(a.keys() ^ b.keys()):3}'
              f'   XY mm {sum(a.values()):8.2f} / {sum(b.values()):8.2f}')
        if role == 'any' and (not a or a.keys() != b.keys()):
            raise ValueError('Nonempty layers disagree')
        if role in ('bridge', 'inner') and a.keys() != b.keys():
            raise ValueError(f'{model} {role} Z levels differ, expected {sorted(a.keys() ^ b.keys())} to match')
        if role == 'dense':
            if a.keys() != b.keys() or not a:
                raise ValueError('Dense layer sets disagree')
            error = sum(abs(a[z]-b[z]) for z in a) / sum(a.values())
            print(f'        absolute dense layer error {error:.2%}')
            limit = {'Cube.stl': .01, 'Pyramid.stl': .035, 'Step.stl': .035, 'Hollow.stl': .015}[model]
            if error > limit:
                raise ValueError(f'{model} dense layer error exceeds {limit:.0%}')
        if model == 'Pyramid.stl' and role == 'gyroid' and a.keys() != b.keys():
            raise ValueError('Pyramid layer membership changed for ' + role)
        if role == 'gyroid':
            if not a or not b:
                raise ValueError('Missing Gyroid paths')
            # Include missing layers and avoid cancellation between shorter
            # and longer layers in the error summary.
            errors = {z: abs(a.get(z, 0) - b.get(z, 0)) for z in a.keys() | b.keys()}
            peak = max(errors, key=errors.get)
            print(f'        summed absolute layer error {sum(errors.values())/sum(a.values()):.2%},'
                  f' peak {errors[peak]:.2f} mm at Z {peak:g}')
            if model == 'Pyramid.stl' and sum(errors.values()) > 0.01 * sum(a.values()):
                raise ValueError('Pyramid Gyroid absolute layer error exceeds 1%')
            if model == 'Cube.stl' and (a.keys() != b.keys() or
                                       abs(sum(a.values())-sum(b.values())) > 0.01 * sum(a.values())):
                raise ValueError('Cube Gyroid layer set changed or total length differs by more than 1%')


def material_inputs(profiles):
    # The mobile A1 geometry has fixed widths. Stop if the pinned inputs
    # change, instead of silently comparing different print processes.
    expected = {
        'machine': {'nozzle_diameter': ['0.4']},
        'filament': {'filament_diameter': ['1.75'], 'filament_flow_ratio': ['0.98']},
        'process': {
            'enable_support': '0',
            'elefant_foot_compensation': '0.075', 'raft_layers': '0',
            'layer_height': '0.2', 'initial_layer_print_height': '0.2',
            'initial_layer_line_width': '0.5', 'initial_layer_infill_line_width': '0.5',
            'outer_wall_line_width': '0.42', 'inner_wall_line_width': '0.45',
            'sparse_infill_line_width': '0.45', 'internal_solid_infill_line_width': '0.42',
            'top_surface_line_width': '0.42', 'bridge_flow': '1',
        },
    }
    for kind, fields in expected.items():
        for key, value in fields.items():
            if profiles[kind].get(key) != value:
                raise ValueError(f'Unexpected or missing {kind} input {key}')
    return (float(profiles['filament']['filament_diameter'][0]),
            float(profiles['filament']['filament_flow_ratio'][0]))


def compare_material(code, amounts, layers, summary, diameter, ratio):
    # The slicer's file total includes more than the positive XY model
    # extrusions. Keep that residual separate. Never count pure E moves.
    desktop_mm = math.fsum(amounts)
    file_mm = float(next(line.split('=')[1] for line in code if line.startswith('; filament used [mm] =')))
    volume = math.fsum(l['estimatedMaterial']['modelVolumeMM3'] for l in layers)
    travel = math.fsum(l['travelMM'] for l in layers)
    area = math.pi * (diameter / 2) ** 2
    if summary['missingInputs'] or summary.get('filamentDiameterMM') != diameter:
        raise ValueError('Missing filament profile in estimate')
    if not (math.isclose(volume, summary['modelVolumeMM3']) and
            math.isclose(volume, math.fsum(summary['volumeByRoleMM3'].values())) and
            math.isclose(volume / area, summary['filamentLengthMM'])):
        raise ValueError('Inconsistent layer, role or filament totals')
    if not (desktop_mm > 0 and volume > 0 and travel > 0):
        raise ValueError('Expected model extrusion and travel')
    # Only the comparison applies the Bambu PLA Basic calibration factor.
    calibrated_mm = volume / area * ratio
    print(f'Material model mm³ {volume:.2f}, nominal filament mm {volume / area:.2f}, '
          f'in-layer travel mm {travel:.2f}, desktop model / adjusted preview filament mm '
          f'{desktop_mm:.2f} / {calibrated_mm:.2f} ({calibrated_mm / desktop_mm - 1:+.2%}), '
          f'desktop residual mm {file_mm - desktop_mm:.2f}')
    if abs(calibrated_mm / desktop_mm - 1) > 0.05:
        raise ValueError('Adjusted model material differs by more than 5% on this fixture')


BED = 'Textured PEI Plate'
OVERRIDES = dict(sparse_infill_pattern='gyroid', sparse_infill_density='15%', precise_outer_wall='1',
                 enable_arc_fitting='0', wall_generator='classic', wall_sequence='inner wall/outer wall',
                 curr_bed_type=BED, enable_support='0', enable_prime_tower='0')


def check_reference(profiles):
    for kind, name in PRESETS.items():
        profile = profiles[kind]
        if profile.get('name') != name or 'inherits' in profile:
            raise ValueError(f'Unexpected or unresolved {kind}')
        if kind != 'machine' and PRESETS['machine'] not in profile.get('compatible_printers', []):
            raise ValueError(f'Incompatible {kind}')
    expected = {
        'machine': dict(printer_model='Bambu Lab A1', printable_height='256',
                        printable_area=['0x0', '256x0', '256x256', '0x256']),
        'filament': dict(filament_type=['PLA'], nozzle_temperature=['220'], nozzle_temperature_initial_layer=['220'],
                         textured_plate_temp=['65'], textured_plate_temp_initial_layer=['65'],
                         filament_max_volumetric_speed=['21']),
        'process': OVERRIDES,
    }
    for kind, fields in expected.items():
        for key, value in fields.items():
            if profiles[kind].get(key) != value:
                raise ValueError(f'Unexpected or missing {kind} input {key}')
    return material_inputs(profiles)


def reference_profiles():
    profiles = {kind: preset(kind, name) for kind, name in PRESETS.items()}
    profiles['process'].update(OVERRIDES)
    check_reference(profiles)
    return profiles


def run(directory, orca, check):
    profiles = reference_profiles()
    diameter, ratio = material_inputs(profiles)
    for kind, p in profiles.items():
        (directory / (kind + '.json')).write_text(json.dumps(p | {'from': 'User'}))
    for model in fixtures(directory):
        out = directory / model.stem
        out.mkdir()
        subprocess.run([orca, '--load-settings', 'machine.json;process.json', '--load-filaments',
                        'filament.json', '--arrange', '1', '--slice', '0', '--outputdir', out, model],
                       cwd=directory, check=True, stdout=subprocess.DEVNULL)
        code = (out / 'plate_1.gcode').read_text().splitlines()
        if not any(line.startswith('; generated by OrcaSlicer 2.5.4 ') for line in code):
            raise ValueError('Expected an OrcaSlicer 2.5.4 export')
        for setting in ['curr_bed_type = ' + BED, 'enable_support = 0', 'enable_prime_tower = 0',
                        'textured_plate_temp = 65', 'textured_plate_temp_initial_layer = 65',
                        'nozzle_temperature = 220', 'nozzle_temperature_initial_layer = 220',
                        'filament_max_volumetric_speed = 21', 'printer_settings_id = ' + PRESETS['machine'], 'print_settings_id = ' + PRESETS['process'],
                        'filament_settings_id = "' + PRESETS['filament'] + '"', 'sparse_infill_density = 15%',
                        'sparse_infill_pattern = gyroid', 'wall_generator = classic', 'precise_outer_wall = 1',
                        'infill_anchor = 400%', 'infill_anchor_max = 20', 'infill_wall_overlap = 15%',
                        'ensure_vertical_shell_thickness = ensure_all', 'detect_narrow_internal_solid_infill = 1',
                        'minimum_sparse_infill_area = 15', 'top_bottom_infill_wall_overlap = 25%',
                        'only_one_wall_top = 1', 'internal_bridge_density = 100%', 'internal_bridge_angle = 0',
                        'filament_diameter = 1.75', 'filament_flow_ratio = 0.98',
                        'internal_bridge_flow = 1', 'bridge_line_width = 100%', 'bridge_flow = 1',
                        'elefant_foot_compensation = 0.075', 'elefant_foot_compensation_layers = 1', 'raft_layers = 0',
                        'thick_internal_bridges = 1', 'infill_direction = 45', 'enable_arc_fitting = disabled', 'wall_sequence = inner wall/outer wall', 'seam_position = aligned']:
            if '; ' + setting not in code:
                raise ValueError('Missing expected setting: ' + setting)
        report = out / 'preview.json'
        output = subprocess.check_output([check, '--filament-diameter-mm', str(diameter), model, report], text=True)
        print(next(line for line in output.splitlines() if line.startswith('Straight layer changes ')))
        prefix = 'Estimated model material '
        summary = json.loads(next(line[len(prefix):] for line in output.splitlines() if line.startswith(prefix)))
        sample = {'inner': [], 'outer': [], 'gyroid': []}
        layers = json.loads(report.read_text())
        if model.stem == 'Pyramid':
            sample = {'inner': [], 'dense': [], 'gyroid': []}
        bridges = {}
        ledge = {} if model.stem == "Step" else None
        amounts, entries, turns = [], {}, Counter()
        reference = desktop(code, sample, 0.8 if model.stem == 'Pyramid' else 10, bridges, ledge, amounts, entries, turns)
        compare_first_walls(code, layers, model.stem)
        compare_turns(model.name, turns, layers)
        compare_entries(model.name, entries, layers)
        compare(model.name, reference, mobile(layers))
        bridge_angles(bridges, layers)
        compare_material(code, amounts, layers, summary, diameter, ratio)
        if ledge is not None:
            step_sample(ledge, layers)
        if model.stem == 'Cube':
            cube_sample(sample, layers[49])
        elif model.stem == 'Pyramid':
            pyramid_sample(sample, layers[3])


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('orca', type=Path)
    parser.add_argument('check', type=Path)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as work:
        run(Path(work), args.orca.resolve(), args.check.resolve())
