"""Offline A1 fixture checks. Requires the pinned Git objects, no desktop binary."""
import argparse
import subprocess
import copy
import sys
from pathlib import Path
from unittest.mock import patch

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'validation'))
import desktop_compare as reference


def rejected(test):
    try:
        test()
    except ValueError:
        return
    raise AssertionError('Accepted an invalid profile')


def check_native(binary, profiles):
    fields = {
        'machine': 'nozzle_diameter min_layer_height max_layer_height',
        'process': 'layer_height initial_layer_print_height sparse_infill_density sparse_infill_pattern '
                   'curr_bed_type enable_support enable_prime_tower raft_layers',
        'filament': 'filament_type filament_diameter filament_flow_ratio filament_max_volumetric_speed '
                    'nozzle_temperature_range_low nozzle_temperature_range_high nozzle_temperature '
                    'nozzle_temperature_initial_layer textured_plate_temp textured_plate_temp_initial_layer',
    }
    args = {}
    for kind, keys in fields.items():
        for key in keys.split():
            value = profiles[kind][key]
            if isinstance(value, list):
                value, = value
            args[key] = value

    def run(values):
        return subprocess.run([binary, *(f'{k}={v}' for k,v in values.items())], capture_output=True, text=True)

    result = run(args)
    result.check_returncode()
    print(result.stdout.strip())
    for key, value in [
        ('min_layer_height', '0.22'), ('layer_height', '0,20'), ('initial_layer_print_height', '0'),
        ('sparse_infill_density', '15'), ('sparse_infill_density', '15%%'),
        ('filament_max_volumetric_speed', 'inf'), ('filament_flow_ratio', '0.98mm'),
        ('curr_bed_type', 'Cool Plate'), ('textured_plate_temp', '0'),
        ('nozzle_temperature_range_high', '210'), ('nozzle_temperature_range_low', '170'),
        ('nozzle_temperature', '220.5'), ('enable_support', '1'), ('filament_type', 'ABS'),
        ('filament_diameter', None)
    ]:
        changed = args.copy()
        if value is None:
            del changed[key]
        else:
            changed[key] = value
        if run(changed).returncode != 2:
            raise AssertionError(f'Expected a clean native rejection for {key}={value}')
    print('Verified 15 native rejection cases.')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--native', type=Path, help='Path to the engine_profile host executable')
    args = parser.parse_args()
    profiles = reference.reference_profiles()
    for kind, key, value in [
        ('machine', 'nozzle_diameter', ['0.6']),
        ('machine', 'printable_height', '300'),
        ('process', 'compatible_printers', []),
        ('process', 'curr_bed_type', 'Cool Plate'),
        ('process', 'enable_support', '1'),
        ('process', 'sparse_infill_pattern', 'grid'),
        ('process', 'sparse_infill_density', '0.15'),
        ('process', 'enable_prime_tower', '1'),
        ('filament', 'compatible_printers', ['Other']),
        ('filament', 'textured_plate_temp_initial_layer', None),
        ('filament', 'textured_plate_temp', ['0']),
        ('filament', 'nozzle_temperature', ['220', '220']),
        ('filament', 'filament_diameter', None),
        ('filament', 'filament_max_volumetric_speed', ['0']),
    ]:
        changed = copy.deepcopy(profiles)
        if value is None:
            del changed[kind][key]
        else:
            changed[kind][key] = value
        rejected(lambda: reference.check_reference(changed))
    with patch.object(reference.subprocess, 'check_output', side_effect=[
        b'{"name":"A","inherits":"B"}', b'{"name":"B","inherits":"A"}'
    ]):
        rejected(lambda: reference.preset('process', 'A'))
    if args.native:
        check_native(args.native.resolve(), profiles)
    print('Verified A1 Standard, Textured PEI, Bambu PLA Basic, 15% Gyroid and 15 rejection cases.')


if __name__ == '__main__':
    main()
