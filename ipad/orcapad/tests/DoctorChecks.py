# SPDX-License-Identifier: AGPL-3.0-only
"""Check the Mac preflight without Xcode, network access or a checkout of either dependency."""
from pathlib import Path
import shutil
import subprocess


def exercise_doctor(test, root):
    here = root / "ipad/orcapad"
    pad = here / "upstream"
    pad.mkdir(parents=True)
    engine = here / "desktop"
    engine.mkdir(parents=True)
    script = here / "build.sh"
    shutil.copyfile(Path(__file__).resolve().parents[1] / "build.sh", script)
    for path in [pad / ".git", engine / ".git", root / "LICENSE.txt", pad / "LICENSE", engine / "LICENSE.txt"]:
        path.touch()
    (engine / "version.inc").write_text('set(SoftFever_VERSION "2.5.5")\n')
    tools = root / "bin"
    tools.mkdir()
    for name in ["bash", "dirname", "grep", "cmp", "python3"]:
        (tools / name).symlink_to(shutil.which(name))

    def stub(tool, body):
        path = tools / tool
        path.write_text("#!/bin/sh\n" + body + "\n")
        path.chmod(0o755)

    stub("uname", "echo Darwin")
    stub("git", '''case "$3:$2:$4" in
        diff:*) exit 0 ;;
        rev-parse:*:HEAD:ipad/orcapad/upstream|rev-parse:*/orcapad/upstream:HEAD)
            echo 7e5e564a063a2d63226db25960a82c1b5247d181 ;;
        rev-parse:*:HEAD:ipad/orcapad/desktop|rev-parse:*/orcapad/desktop:HEAD)
            echo 3c88cf761ea11187b6b7fb48b2e0dd85ddf8a49a ;;
        rev-parse:*:HEAD) echo fixture ;;
        *) exit 1 ;;
    esac''')
    # Leave the caller's shell independent of the Homebrew Bash version check.
    (root / "brew/bin").mkdir(parents=True)
    stub(root / "brew/bin/bash", '[ "$1" = -c ]')
    stub("brew", '[ "$1" = --prefix ] && echo "$ROOT/${2:-brew}"')
    for name in ["gmp", "mpfr"]:
        include = root / name / "include"
        include.mkdir(parents=True)
        (include / f"{name}.h").touch()
    stub("xcodebuild", '[ "$*" = -version ]')
    stub("xcodegen", '[ "$*" = --version ]')
    stub("xcrun", '''case "$*" in
        "--sdk iphoneos --show-sdk-path") echo "$ROOT" ;;
        "--sdk iphoneos --find clang++"|"--sdk iphoneos --find swiftc") exit 0 ;;
        *) exit 1 ;;
    esac''')
    for name in ["ninja", "cmake"]:
        stub(name, "exit 1")

    def run(error=None, **env):
        result = subprocess.run(["bash", script, "doctor"], text=True, capture_output=True,
                                env={"PATH": str(tools), "ROOT": str(root), **env}, timeout=10)
        test.assertFalse((root / "ipad/.build").exists())
        if error:
            test.assertNotEqual(result.returncode, 0)
            test.assertIn(error, result.stderr)
        else:
            test.assertEqual(result.returncode, 0, result.stderr)
            test.assertIn(env["BUNDLE_ID"] + " · michl4488/OrcaSlicer-iPad+fixture", result.stdout)

    run(BUNDLE_ID="org.example.iPadOrca")
    (engine / "version.inc").write_text('set(SoftFever_VERSION "2.5.4")\n')
    run("wrong engine version")
    (engine / "version.inc").write_text('set(SoftFever_VERSION "2.5.5")\n')
    run("invalid bundle", BUNDLE_ID="not valid")
    run("missing gmp.h", ORCAPAD_GMP_H=str(root / "missing"))
    run("missing mpfr.h", ORCAPAD_MPFR_H=str(root / "missing"))
    stub("xcrun", "exit 1")
    run("install the iOS SDK")
    stub(root / "brew/bin/bash", "exit 1")
    run("install Homebrew Bash")
    (tools / "ninja").unlink()
    run("missing ninja")
