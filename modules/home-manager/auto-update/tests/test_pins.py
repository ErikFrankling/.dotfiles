"""One pinned download that breaks keeps its old version and never stops the others.

Runs the shipped update_pins shell function in a scratch git repository with a
stub nvfetcher (writes the version in $NEW_<program>, fails when there is none)
and a stub nix (fails for the program named in $BROKEN).
"""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

SOURCE = (Path(__file__).parents[1] / "default.nix").read_text()
FUNCTION = "update_pins() {" + SOURCE.split("      update_pins() {", 1)[1].split("\n      }\n", 1)[0] + "\n}\n"
FUNCTION = FUNCTION.replace("''${", "${")
NVFETCHER = """#!/usr/bin/env bash
p=$(basename "$2" .toml); v=NEW_$p; [ -n "${!v:-}" ] || exit 1
jq -n --arg v "${!v}" '$v | split(",") | to_entries | map({key: "e\\(.key)", value: {version: .value}}) | from_entries' > "$4/generated.json"
"""
NIX = '#!/usr/bin/env bash\n[ "${!#}" != ".#${BROKEN:-}" ]\n'


class Pins(unittest.TestCase):
    def run_pins(self, broken="", **new):
        with tempfile.TemporaryDirectory(prefix="pins-", dir=Path.cwd()) as tmp:
            root = Path(tmp)
            for name, text in (("nvfetcher", NVFETCHER), ("nix", NIX)):
                (root / "bin").mkdir(exist_ok=True)
                (root / "bin" / name).write_text(text)
                (root / "bin" / name).chmod(0o755)
            for p in ("a", "b", "c"):
                (root / f"packages/_sources/{p}").mkdir(parents=True)
                (root / f"packages/{p}.toml").touch()
                (root / f"packages/_sources/{p}/generated.json").write_text('{"e0": {"version": "1.9"}}')
            env = dict(os.environ, PATH=f"{root}/bin:{os.environ['PATH']}", BROKEN=broken,
                       **{f"NEW_{p}": v for p, v in new.items()})
            script = ("git init -q; git add -A; git -c user.name=t -c user.email=t@t "
                      "-c core.hooksPath=/dev/null commit -qm old\n" + FUNCTION + "update_pins")
            subprocess.run(["bash", "-euo", "pipefail", "-c", script], cwd=root, env=env, check=True,
                           capture_output=True)
            return {p: sorted({e["version"] for e in json.loads(
                (root / f"packages/_sources/{p}/generated.json").read_text()).values()}) for p in ("a", "b", "c")}

    def test_all_update(self):
        self.assertEqual(self.run_pins(a="1.10", b="2.0", c="1.9"), {"a": ["1.10"], "b": ["2.0"], "c": ["1.9"]})

    def test_failed_lookup_is_held_alone(self):
        self.assertEqual(self.run_pins(b="2.0", c="2.0"), {"a": ["1.9"], "b": ["2.0"], "c": ["2.0"]})

    def test_failed_build_is_held_alone(self):
        self.assertEqual(self.run_pins(broken="b", a="2.0", b="2.0", c="2.0"),
                         {"a": ["2.0"], "b": ["1.9"], "c": ["2.0"]})

    def test_older_version_is_refused(self):
        self.assertEqual(self.run_pins(a="1.8", b="2.0", c="2.0")["a"], ["1.9"])

    def test_platforms_must_agree(self):
        self.assertEqual(self.run_pins(a="2.0,2.1", b="2.0", c="2.0")["a"], ["1.9"])


if __name__ == "__main__":
    unittest.main()
