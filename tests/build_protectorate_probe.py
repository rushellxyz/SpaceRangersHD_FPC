"""Build the opt-in Voyager campaign fixture using a Linux release compiler."""

import json
import os
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory


def main():
    tests = Path(__file__).resolve().parent
    root = tests.parent
    release = root / ".local/linux-x86_64/release"
    signature, _ = json.loads((release / "pascal-command.json").read_text())
    command, _, compiler_env = json.loads(signature)
    output = root / ".local/protectorate-probe"
    output.mkdir(exist_ok=True)
    env = dict(os.environ)
    env.update({key: value for key, value in compiler_env.items() if value is not None})

    # Only the isolated copy of TPlayer can invoke campaign functions automatically.
    with TemporaryDirectory(dir=output) as temp:
        work = Path(temp)
        source = (root / "source/game/aPlayer.pas").read_text()
        for marker, replacement in (
            ("  ShuMercsNative,", "  ShuMercsNative, EC_Expression,"),
            ("procedure TPlayer.NextDay;", (tests / "protectorate_campaign.inc").read_text() + "\nprocedure TPlayer.NextDay;"),
            ("      RenovationPlayerDay;", "      RenovationPlayerDay;\n      ProbeCampaign;"),
        ):
            if source.count(marker) != 1:
                raise RuntimeError(f"Missing or ambiguous fixture insertion point {marker!r}")
            source = source.replace(marker, replacement)
        (work / "aPlayer.pas").write_text(source)
        flags = [flag for flag in command[1:-1] if not flag.startswith(("-FE", "-FU"))]
        subprocess.run(
            [command[0], f"-Fu{work}", *flags, f"-FU{work}", f"-FE{work}", command[-1]], cwd=work, env=env, check=True
        )
        if b"PROBE turn" not in (work / "Rangers").read_bytes():
            raise RuntimeError("FPC did not compile the test player")
        shutil.copy2(release / "bin/libokgf.so", output)
        (work / "Rangers").replace(output / "RangersProbe")
    print(output / "RangersProbe")


if __name__ == "__main__":
    main()
