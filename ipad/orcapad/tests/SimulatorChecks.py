# SPDX-License-Identifier: AGPL-3.0-only
"""Fast checks only. No screenshot is generated or accepted as UI evidence here."""
from pathlib import Path
import shutil
import subprocess
from simulator.evidence import select, inventory, SCREENS


def check_simulator(test, folder):
    def runtime(version, *devices):
        return dict(version=version, isAvailable=True, name=f"iOS {version}",
                    identifier=f"com.apple.CoreSimulator.SimRuntime.iOS-{version}",
                    supportedDeviceTypes=[dict(name=name, identifier=name) for name in devices])

    ipad = runtime("26.2", "iPad Air", "iPad Pro 11-inch (M4)")
    newer = runtime("26.10", "iPad mini")
    missing = dict(newer, isAvailable=False)
    test.assertEqual(select([ipad, runtime("27", "iPhone 17"), missing])[2], "iPad Pro 11-inch (M4)")
    test.assertEqual(select([newer, ipad])[2], "iPad mini")
    with test.assertRaises(ValueError):
        select([runtime("16.4", "iPad"), missing, runtime("26.0", "iPhone")])
    with test.assertRaisesRegex(ValueError, "Missing simulator"):
        inventory(folder)
    test.assertTrue(all(name in (folder / "screens.txt").read_text() for name in SCREENS))
    (folder / "home.png").write_bytes(b"Not a screenshot")
    with test.assertRaisesRegex(ValueError, "Invalid PNG"):
        inventory(folder)
    here = Path(__file__).resolve().parents[1]
    for script in ("sim-screenshots.sh", "build.sh", "../check-mac.sh"):
        subprocess.run(["bash", "-n", here / script], check=True)
    if shutil.which("swift-frontend"):
        subprocess.run(["swift-frontend", "-parse", "-swift-version", "6", "-target",
                        "arm64-apple-ios17.0-simulator", here / "simulator/WorkflowTests.swift"], check=True)
