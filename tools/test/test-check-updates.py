"""Run the CLI on synthetic recipes with a local stand-in for nvchecker."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
FAKE = '''#!/usr/bin/env python3
import json, sys, tomllib
from pathlib import Path

cfg = tomllib.loads(Path(sys.argv[sys.argv.index("-c") + 1]).read_text())
paths = cfg.pop("__config__")
old = json.loads(Path(paths["oldver"]).read_text())
assert old["version"] == 2 and set(old["data"]) == set(cfg)
assert cfg and "disabled" not in cfg
data = {}
for name, entry in cfg.items():
    if name == "repo":
        assert entry == {"source": "git", "git": "https://example.org/a"}
    else:
        assert entry == {"source": "pypi", "pypi": "demo", "use_pre_release": False}
    assert old["data"][name]["version"] == "2"
    if name == "broken":
        print(json.dumps(dict(name=name, event="no-result", error="timeout")))
    else:
        data[name] = {"version": "1" if name == "older" else "2"}
Path(paths["newver"]).write_text(json.dumps(dict(version=2, data=data)))
sys.exit(3 if "broken" in cfg else 0)
'''
BASE = '''
let src = { tag = "Source", name = "fixture", version = "2",
            object_hash = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" } in
let watched = src & { nvchecker = {
  source = "pypi", pypi = "demo", use_pre_release = false,
} } in
'''


class Discovery(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        (self.root / "bin").mkdir()
        self.cli = self.root / "bin/bobr-check-updates"
        shutil.copy(ROOT / "bin/bobr-check-updates", self.cli)
        (self.root / "config").symlink_to(ROOT / "config")
        (self.root / "recipe-contract.ncl").symlink_to(ROOT / "recipe-contract.ncl")
        (self.root / "runtime-deps.ncl").symlink_to(ROOT / "runtime-deps.ncl")
        (self.root / "python3").symlink_to(sys.executable)
        (self.root / "nickel").symlink_to(shutil.which("nickel"))
        fake = self.root / "nvchecker"
        fake.write_text(FAKE)
        fake.chmod(0o755)

    def invoke(self, fields, code, *args):
        (self.root / "bobrpkgs.ncl").write_text(BASE + "fun _ => {" + fields + "}")
        proc = subprocess.run(
            [self.cli, *args], capture_output=True, text=True,
            env=dict(os.environ, PATH=str(self.root)),
        )
        self.assertEqual(proc.returncode, code, proc.stderr)
        return proc

    def assert_missing(self, fields, *tools):
        for args in [(), ("--json",)]:
            proc = self.invoke(fields, 2, *args)
            self.assertEqual(proc.stdout, "")
            for tool in (*tools, "PATH", "install"):
                self.assertIn(tool, proc.stderr)
            self.assertNotIn("Errno", proc.stderr)
            self.assertNotIn("Traceback", proc.stderr)

    def test_git_is_handled_by_nvchecker(self):
        self.invoke('repo = src & { nvchecker = { source = "git", git = "https://example.org/a" } }', 0)

    def test_help_and_missing_tools(self):
        (self.root / "nickel").unlink()
        self.assert_missing("", "nickel")
        (self.root / "nvchecker").unlink()
        self.assertIn("--json", self.invoke("", 0, "--help").stdout)
        self.assert_missing("", "nickel", "nvchecker")

    def test_only_require_tools_for_enabled_checks(self):
        (self.root / "nvchecker").unlink()
        self.assert_missing("ok = watched", "nvchecker")
        self.invoke("disabled = src", 0)

    def test_partial_failure_and_downgrade(self):
        proc = self.invoke(
            'older = watched, ok = watched, broken = watched, disabled = src, '
            'consumer = {tag = "Tree", inputs.source = watched}', 2, "--json",
        )
        rows = json.loads(proc.stdout)
        self.assertEqual(set(rows), {"ok", "broken", "older", "disabled"})
        self.assertEqual(rows["ok"]["status"], "current")
        self.assertEqual(rows["older"], dict(current="2", candidate="1", status="changed"))
        self.assertEqual(rows["broken"]["reason"], "timeout")
        self.assertEqual(rows["broken"]["status"], "unknown")
        self.assertEqual(rows["disabled"]["status"], "unmanaged")

    def test_exit_and_text(self):
        self.invoke("disabled = src", 0)
        self.invoke("ok = watched", 0)
        output = self.invoke("ok = watched, older = watched", 1).stdout
        self.assertIn("older: 2 -> 1", output)
        self.assertNotIn("ok:", output)

    def test_unsafe_entries_are_rejected_before_launch(self):
        for fields in ['source = "cmd"', 'source = "github", token = "secret"',
                       'source = "git", git = "https://example.org/a;echo"']:
            proc = self.invoke("bad = src & { nvchecker = {" + fields + "} }", 2)
            self.assertIn("bad:", proc.stderr)

    def test_metadata_does_not_change_request(self):
        result = subprocess.check_output(
            ["nickel", "export"], cwd=ROOT, text=True, input=BASE + '''
              let lib = import "recipe-lib.ncl" in
              let lower = lib.to_request { recipes_path = "/recipes" } {} in
              [lower src, lower watched, lower (watched & {nvchecker.prefix = "v"})]
            ''',
        )
        base, watched, changed = json.loads(result)
        self.assertEqual(base, watched)
        self.assertEqual(base, changed)


if __name__ == "__main__":
    unittest.main()
