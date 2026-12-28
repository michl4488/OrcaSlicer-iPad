# SPDX-License-Identifier: AGPL-3.0-only
"""Run the plate reader against a locally exported fixture and generated ZIP cases."""
from hashlib import md5
from pathlib import Path
import os
import subprocess
import sys
import tempfile
import warnings
import zipfile


def check(package):
    here = Path(__file__).resolve().parents[1]
    upstream = here / "upstream"
    obj, = (upstream / "Bridge/build-host/obj").glob("*miniz_miniz.c.o")
    with tempfile.TemporaryDirectory() as work:
        root = Path(work)
        runner = root / "reader"
        test = root / "reader.cpp"
        test.write_text('''#include "PlateArchive.hpp"
#include <cstdlib>
int main(int argc, char **argv) {
    if (argc != 4) return 10;
    if (std::atoi(argv[2]) == -1) {
        static uint8_t info[2097152];
        const int n = ipad_orca_slice_info(argv[1], info, sizeof(info));
        if (n < 0) return 1;
        if (n) std::fwrite(info, 1, n, stdout);
        return 0;
    }
    int64_t sizes[256];
    const int result = ipad_orca_plate_file(argv[1], std::atoi(argv[2]), argv[3], sizes, 256);
    if (result) return -result;
    for (int i = 0; i < 256; ++i)
        if (sizes[i]) std::printf("%d %lld\\n", i+1, static_cast<long long>(sizes[i]));
}
''')
        subprocess.run([os.environ.get("CXX", "clang++"), "-std=c++17", "-I", here,
                        "-I", upstream / "Bridge/shim-host", "-I", upstream / "upstream/orcaslicer/deps_src/miniz",
                        test, obj, "-o", runner], check=True)

        def run(path, plate, code=0):
            target = root / "preview.gcode"
            result = subprocess.run([runner, path, str(plate), target], capture_output=True, check=False)
            assert result.returncode == code, (result.returncode, result.stderr)
            if code or plate <= 0:
                assert not target.exists()
                return result.stdout
            data = target.read_bytes()
            target.unlink()
            return data

        with zipfile.ZipFile(package) as archive:
            assert run(package, 1) == archive.read("Metadata/plate_1.gcode")
            info = "Metadata/slice_info.config"
            assert run(package, -1) == archive.read(info)
        path = root / "mixed.gcode.3mf"
        for entries, error in [([], 0), ([b"a", b"b"], 1), ([b"z" * 2097153], 1)]:
            with warnings.catch_warnings(), zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
                warnings.simplefilter("ignore", UserWarning)
                for data in entries:
                    z.writestr(info, data)
                z.writestr(info + ".bak", b"ignored")
            assert run(path, -1, error) == b""
        with zipfile.ZipFile(path, "w") as z:
            z.writestr(info, b"original")
        path.write_bytes(path.read_bytes().replace(b"original", b"modified"))
        run(path, -1, 1)
        a = b"G1 X2\n" * 25000
        b = b"G1 Y1\n"
        name = "Metadata/plate_3.gcode"
        with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
            z.writestr("../unexpected", b"never extracted")
            z.writestr(name + ".md5", md5(a).hexdigest())
            z.writestr(name, a)
            z.writestr("Metadata/plate_1.gcode", b)
        assert run(path, 0) == b"1 6\n3 150000\n"
        assert run(path, 3) == a and run(path, 1) == b
        run(path, 2, 4)
        assert not (root / "unexpected").exists()
        with zipfile.ZipFile(path, "w") as z:
            z.writestr(name, b)
            z.writestr(name + ".md5", "0" * 32)
        run(path, 3, 3)
        with warnings.catch_warnings(), zipfile.ZipFile(path, "w") as z:
            warnings.simplefilter("ignore", UserWarning)
            z.writestr(name, b)
            z.writestr(name, b)
        run(path, 0, 1)
        for member, error in [("Metadata/plate_257.gcode", 2), ("3D/3dmodel.model", 4),
                              ("../Metadata/plate_1.gcode", 4)]:
            with zipfile.ZipFile(path, "w") as z:
                z.writestr(member, b)
            run(path, 0, error)
        with zipfile.ZipFile(path, "w") as z:
            z.writestr(name, b)
        path.write_bytes(path.read_bytes().replace(b, b"G1 X2\n"))
        run(path, 3, 3)
        print("Archive listing, selection, original plate, CRC, sidecar, duplicate and path checks passed.")


if __name__ == "__main__":
    check(Path(sys.argv[1]))
