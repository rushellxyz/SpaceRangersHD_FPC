"""Compile and run the native script integration tests from a Linux release build."""

import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory


def main():
    root = Path(__file__).resolve().parent.parent
    build = root / ".local/linux-x86_64/release"
    stamp = build / "pascal-command.json"
    if not stamp.is_file():
        raise SystemExit("First run python3 tools/build.py --target linux --release")
    signature, _ = json.loads(stamp.read_text())
    command, _, compiler_env = json.loads(signature)
    with TemporaryDirectory() as scratch:
        compiler = [command[0], f"-Fu{build / 'units'}"]
        compiler.extend(flag for flag in command[1:-1] if not flag.startswith(("-FE", "-FU")))
        compiler.extend((f"-FU{scratch}", f"-FE{scratch}", str(root / "tests/native_script_imports.dpr")))
        env = os.environ.copy()
        for key, value in compiler_env.items():
            if value is not None:
                env[key] = value
        subprocess.run(compiler, cwd=root, env=env, check=True)
        env["LD_LIBRARY_PATH"] = os.pathsep.join(
            value for value in (str(build / "bin"), env.get("LD_LIBRARY_PATH")) if value
        )
        subprocess.run([Path(scratch) / "native_script_imports"], cwd=root, env=env, check=True)


if __name__ == "__main__":
    main()
