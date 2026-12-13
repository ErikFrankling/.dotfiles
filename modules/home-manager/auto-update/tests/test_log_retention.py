"""Consecutive nix-nightly builds and prebuilds keep every run's log.

Runs the shipped retire_log/fresh_log shell helpers in a scratch state
directory, the way `nix-nightly build` and `prebuild` call them, with stub
"builds" instead of nix. 2026-12-02: three build retries rewrote the first
build's 830 KB pc log and only the last run's logs survived.
"""
import os
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

SOURCE = (Path(__file__).parents[1] / "default.nix").read_text()
HELPERS = "      retire_log() {" + SOURCE.split("      retire_log() {", 1)[1].split("      say() {", 1)[0]


def sh(state, script):
    return subprocess.run(["bash", "-euo", "pipefail", "-c", HELPERS + script],
                          cwd=state, env=dict(os.environ, S=str(state)),
                          capture_output=True, text=True, check=True).stdout


class LogRetention(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="log-retention-", dir=Path.cwd())
        self.state = Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def build(self, run, hosts=("pc", "framework")):
        # As in `build`: one fresh log per host, the build writes into it.
        for host in hosts:
            sh(self.state, f'log=$(fresh_log "$S/build-{host}.log"); echo "{host} run {run}" > "$log"')

    def test_three_consecutive_builds_keep_every_host_log(self):
        # A log from before the fix, a regular file at the old name.
        (self.state / "build-pc.log").write_text("pc run 0 (old layout)\n")
        for run in (1, 2, 3):
            self.build(run)
        logs = self.state / "logs"
        contents = sorted(p.read_text() for p in logs.iterdir())
        self.assertEqual(contents, sorted(
            ["pc run 0 (old layout)\n"] + [f"{h} run {r}\n" for r in (1, 2, 3) for h in ("pc", "framework")]))
        # The old names point at the newest run, for readers and humans.
        for host in ("pc", "framework"):
            link = self.state / f"build-{host}.log"
            self.assertTrue(link.is_symlink())
            self.assertEqual(link.read_text(), f"{host} run 3\n")
            self.assertFalse(os.readlink(link).startswith("/"))

    def test_same_second_runs_do_not_collide(self):
        sh(self.state, 'for i in 1 2 3 4 5; do echo $i > "$(fresh_log "$S/build-pc.log")"; done')
        self.assertEqual(sorted(p.read_text() for p in (self.state / "logs").iterdir()),
                         [f"{i}\n" for i in range(1, 6)])

    def test_failed_host_keeps_earlier_runs_other_host_log(self):
        self.build(1)
        self.build(2, hosts=("pc",))  # pc failed, framework never started
        self.assertEqual((self.state / "build-framework.log").read_text(), "framework run 1\n")
        self.assertEqual(len(list((self.state / "logs").iterdir())), 3)

    def test_prebuild_result_retired_not_deleted(self):
        sh(self.state, 'echo "prebuild OK 1" > "$(fresh_log "$S/result")"')
        # Next prebuild: retire at start, so no stale result is read meanwhile.
        sh(self.state, 'retire_log "$S/result"')
        self.assertFalse((self.state / "result").exists())
        sh(self.state, 'echo "prebuild OK 2" > "$(fresh_log "$S/result")"')
        self.assertEqual((self.state / "result").read_text(), "prebuild OK 2\n")
        self.assertEqual(sorted(p.read_text() for p in (self.state / "logs").iterdir()),
                         ["prebuild OK 1\n", "prebuild OK 2\n"])

    def test_no_fixed_log_target_left_in_build_and_prebuild(self):
        body = SOURCE.split("        prebuild)", 1)[1].split("        notify)", 1)[0]
        # Every log/result write goes through a fresh_log path variable.
        self.assertEqual(re.findall(r'[0-9]?> \$\{prebuildDir\}/\S+|2> \$\{stateDir\}/\S+', body), [])
        self.assertNotIn("rm -f ${prebuildDir}/result", body)
        self.assertIn('log=$(fresh_log "${stateDir}/$prefix-$host.log")', body)


if __name__ == "__main__":
    unittest.main(verbosity=2)
