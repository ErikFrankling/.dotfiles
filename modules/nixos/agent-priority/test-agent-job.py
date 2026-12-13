"""Regression tests using an isolated state directory and fake systemctl."""
import os
from pathlib import Path
import subprocess
import tempfile

source = Path(__file__).with_name("agent-job.sh").resolve()
with tempfile.TemporaryDirectory(prefix="agent-job-test-", dir=Path.cwd()) as tmp:
    root = Path(tmp)
    state = root / "agent-job"
    state.mkdir()
    bindir = root / "bin"
    bindir.mkdir()
    for name, body in {
        "sleep": "exit 0\n",
        "systemctl": '''n=$(cat "$TEST_ROOT/count" 2>/dev/null || echo 0)
echo $((n+1)) > "$TEST_ROOT/count"
case "$TEST_MODE:$n" in
  recover:0|lost:*) exit 1 ;;
  followlost:0) echo active ;;
  followlost:*) exit 1 ;;
  empty:*) exit 0 ;;
  recover:1) echo active ;;
  finished:*|recover:*) echo 7 > "$XDG_STATE_HOME/agent-job/job.status"; echo inactive ;;
  active:*) echo active ;;
esac
''',
    }.items():
        path = bindir / name
        path.write_text("#!/usr/bin/env bash\n" + body)
        path.chmod(0o755)
    env = dict(os.environ, PATH=f"{bindir}:{os.environ['PATH']}",
               XDG_STATE_HOME=str(root), TEST_ROOT=str(root))
    for mode, action, expected in [
        ("recover", "attach", 7),
        ("finished", "attach", 7),
        ("lost", "attach", 75),
        ("lost", "run", 75),
        ("lost", "status", 75),
        ("followlost", "attach", 75),
        ("empty", "attach", 75),
        ("active", "status", 0),
    ]:
        (root / "count").unlink(missing_ok=True)
        (state / "job.status").unlink(missing_ok=True)
        (state / "job.log").write_text("preserved log\n")
        # Would trigger heavy's recovery path if unknown meant inactive.
        (state / "job.cmd").write_bytes(os.fsencode(root) + b"\0/heavy\0")
        original = (state / "job.cmd").read_bytes()
        result = subprocess.run(
            ["bash", str(source), action, "job", "--", "false"],
            env=dict(env, TEST_MODE=mode), capture_output=True, text=True, timeout=10)
        assert result.returncode == expected, (mode, action, result)
        assert (state / "job.log").read_text() == "preserved log\n"
        assert (state / "job.cmd").read_bytes() == original
        assert not (state / "job.env").exists()
        print(f"PASS {mode} {action}: exit {expected}, records preserved")

# Consecutive runs of one job name keep every earlier run's log, command and
# status (2026-12-02: nightly build retries truncated the wrapper log).
with tempfile.TemporaryDirectory(prefix="agent-job-test-", dir=Path.cwd()) as tmp:
    root = Path(tmp)
    state = root / "agent-job"
    bindir = root / "bin"
    bindir.mkdir()
    for name, body in {
        "sleep": "exit 0\n",
        "systemctl": "echo inactive\n",
        # Runs the unit's command right away, in the caller.
        "fake-systemd-run": 'while [ "$1" != -- ]; do shift; done; shift; "$@" || true\n',
    }.items():
        path = bindir / name
        path.write_text("#!/usr/bin/env bash\n" + body)
        path.chmod(0o755)
    script = bindir / "agent-job.sh"
    script.write_text(source.read_text().replace("@systemdRun@", "fake-systemd-run")
                      .replace("@binPath@", "/nonexistent"))
    script.chmod(0o755)
    env = dict(os.environ, PATH=f"{bindir}:{os.environ['PATH']}",
               XDG_STATE_HOME=str(root), TEST_ROOT=str(root))
    for run, status in [(1, 0), (2, 1), (3, 0)]:
        result = subprocess.run(
            ["bash", str(script), "run", "job", "--", "bash", "-c", f"echo run {run}; exit {status}"],
            env=env, capture_output=True, text=True, timeout=10)
        assert result.returncode == status, (run, result)
    assert (state / "job.log").read_text() == "run 3\n"
    history = sorted((state / "history").iterdir())
    assert len(history) == 2, history
    for run, (directory, status) in enumerate(zip(history, ["0", "1"]), 1):
        assert (directory / "job.log").read_text() == f"run {run}\n", directory
        assert (directory / "job.status").read_text().strip() == status
        assert f"echo run {run}".encode() in (directory / "job.cmd").read_bytes()
    print("PASS consecutive runs: runs 1 and 2 kept in history/, run 3 current")
