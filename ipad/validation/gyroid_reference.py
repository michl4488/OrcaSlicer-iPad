"""Generate analytical Gyroid wave samples from the pinned OrcaSlicer source.

Usage: python3 gyroid_reference.py REPOSITORY EIGEN_INCLUDE_DIR > gyroid.json
Add --check instead of redirecting to compare with the committed reference.
Only the reference generator requires Eigen and the original Git objects.
"""
import json
import math
import os
from pathlib import Path
import subprocess
import sys
import tempfile

PIN = "70c9b1616166ebc3c307f94859e8b5a7bdce2d16"
GYROID = "Fill/FillGyroid.cpp"


def excerpt(path, first, last):
    original = subprocess.check_output(
        ["git", "-C", sys.argv[1], "show", f"{PIN}:src/libslic3r/{path}"], text=True
    )
    lines = original.splitlines()[first - 1:last]
    return f'\n#line {first} "{path}"\n' + "\n".join(lines) + "\n"


def program():
    return "".join([
        """#include <Eigen/Core>
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <utility>
#include <vector>
""",
        excerpt("libslic3r.h", 48, 48),
        excerpt("libslic3r.h", 57, 57),
        excerpt("libslic3r.h", 65, 65),
        "constexpr double SCALING_FACTOR = SCALING_FACTOR_INTERNAL;\n",
        excerpt("libslic3r.h", 106, 106),
        excerpt("libslic3r.h", 137, 138),
        excerpt("libslic3r.h", 300, 304),
        excerpt("Point.hpp", 67, 67),
        excerpt("Point.hpp", 115, 126),
        "struct FillGyroid {\n", excerpt("Fill/FillGyroid.hpp", 30, 33), "};\n",
        excerpt(GYROID, 124, 142),  # f
        excerpt(GYROID, 174, 212),  # make_one_period
        """
int main() {
    double density, line_spacing, print_z;
    while (std::scanf("%lf %lf %lf", &density, &line_spacing, &print_z) == 3) {
        const double density_adjusted = density * FillGyroid::DensityAdjust;
        const double gridZ = scale_(print_z);
""",
        excerpt(GYROID, 260, 272),  # scale, tolerance, orientation
        "        bool flip = !vertical;\n",
        excerpt(GYROID, 285, 287),  # odd and even waves
        r"""
        for (const auto *wave : {&one_period_odd, &one_period_even}) {
            std::printf("%d", int(vertical));
            for (const auto &p : *wave)
                std::printf(" %.12g %.12g", p.x(), p.y());
            std::puts("");
        }
    }
}
""",
    ])


def main():
    check = len(sys.argv) == 4 and sys.argv[3] == "--check"
    if len(sys.argv) != 3 and not check:
        sys.exit(__doc__)
    mobile = sys.argv[1] == "--mobile"
    # Positive densities only. The caller must bypass sparse fill at zero.
    cases = [(0.15, 0.41, z) for z in (0.2, 1.8, 3.6, 5.4)] + [(0.30, 0.45, 0.8)]
    inputs = "".join(f"{d} {s} {z}\n" for d, s, z in cases)
    if mobile:
        if not check:
            sys.exit("Use --mobile EXECUTABLE --check to verify the mobile implementation")
        rows = subprocess.check_output([sys.argv[2]], text=True, input=inputs, timeout=15).splitlines()
    else:
        eigen = Path(sys.argv[2]).resolve()
        if not (eigen / "Eigen/Core").is_file():
            sys.exit("Expected the Eigen 5.0.1 include directory")
        with tempfile.TemporaryDirectory() as tmp:
            binary = Path(tmp) / "reference"
            subprocess.run([os.environ.get("CXX", "c++"), "-std=c++17", "-O2",
                            "-ffp-contract=off", "-I", str(eigen), "-x", "c++",
                            "-", "-o", str(binary)], input=program(), text=True, check=True)
            rows = subprocess.check_output([binary], text=True, input=inputs, timeout=15).splitlines()
    assert len(rows) == 2 * len(cases)
    reference = []
    for i, (density, spacing, z) in enumerate(cases):
        sample = dict(density=density, spacing_mm=spacing, print_z_mm=z)
        for j, kind in enumerate(("odd", "even")):
            orientation, *values = rows[2*i+j].split()
            vertical = bool(int(orientation))
            assert sample.setdefault("vertical", vertical) == vertical
            assert len(values) >= 10 and len(values) % 2 == 0
            points = list(zip(map(float, values[::2]), map(float, values[1::2])))
            assert all(math.isfinite(x) and math.isfinite(y) for x, y in points)
            assert all(a[0] < b[0] for a, b in zip(points, points[1:]))
            assert points[0][0] == 0 and math.isclose(points[-1][0], 2 * math.pi)
            assert math.isclose(points[0][1], points[-1][1], abs_tol=1e-9)
            sample[kind] = points
        reference.append(sample)
    assert {s["vertical"] for s in reference} == {True, False}
    if not check:
        print(json.dumps({"source": PIN, "periods": reference}, allow_nan=False))
        return
    fixture = json.loads(Path(__file__).with_name("gyroid.json").read_text())
    if fixture["source"] != PIN or len(fixture["periods"]) != len(reference):
        sys.exit("Unexpected source or case count")
    count = 0
    for i, (actual, expected) in enumerate(zip(reference, fixture["periods"])):
        for kind in ("odd", "even"):
            wave, baseline = actual.pop(kind), expected.pop(kind)
            if len(wave) != len(baseline):
                sys.exit(f"Changed point count in period {i} ({kind})")
            for j, (point, target) in enumerate(zip(wave, baseline)):
                if len(target) != 2 or not math.dist(point, target) <= 1e-8:
                    sys.exit(f"Mismatch in period {i} ({kind}) at point {j}")
                count += 1
        if actual != expected:
            sys.exit(f"Changed parameters in period {i}")
    print(f"Verified {count} Gyroid points across {len(reference)} cases.")


if __name__ == "__main__":
    main()
