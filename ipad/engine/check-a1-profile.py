"""Offline A1 fixture checks. Requires the pinned Git objects, no desktop binary."""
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


def main():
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
    print('Verified A1 Standard, Textured PEI, Bambu PLA Basic, 15% Gyroid and 15 rejection cases.')


if __name__ == '__main__':
    main()
