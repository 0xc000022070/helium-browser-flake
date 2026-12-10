import contextlib
import importlib.util
import io
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

WRITER = sys.argv[1]
spec = importlib.util.spec_from_file_location("reconcile_preferences", WRITER)
writer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(writer)


class PreferenceRecovery(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.state_dir = self.root / ".helium-browser-flake"
        self.state_dir.mkdir()
        self.state = self.state_dir / "default.json"
        self.target = self.root / "Default" / "Preferences"
        self.plan = self.root / "plan.json"
        self.entry = {
            "target": "Default/Preferences",
            "mode": "seed",
            "desired": {"seed": 1},
        }
        self.args = SimpleNamespace(
            config=str(self.root),
            plan=str(self.plan),
            keep_current=None,
        )
        self.activate()

    def activate(self):
        self.plan.write_text(json.dumps({"default": self.entry}))
        with patch.object(writer, "browser_running", return_value=False):
            writer.run(self.args)

    def interrupt_at(self, destination, value=2):
        self.entry["desired"] = {"seed": value}
        replace = os.replace

        def interrupt(source, target):
            if (
                target == destination
                and b'"pending-v1"' not in Path(source).read_bytes()
            ):
                raise OSError("injected replacement failure")
            replace(source, target)

        with (
            patch.object(writer.os, "replace", side_effect=interrupt),
            self.assertRaisesRegex(OSError, "injected replacement failure"),
        ):
            self.activate()
        self.assertEqual(json.loads(self.state.read_bytes())[0], "pending-v1")

    def test_retry_from_before_image(self):
        self.interrupt_at(self.target)
        self.assertEqual(json.loads(self.target.read_bytes()), {"seed": 1})
        self.activate()
        self.assertEqual(json.loads(self.target.read_bytes()), {"seed": 2})
        self.assertEqual(json.loads(self.state.read_bytes())[0], "seed")

    def test_after_image_finishes_only_bookkeeping(self):
        self.interrupt_at(self.state)
        identity = writer.read_regular(self.target)[1]
        with patch.object(
            writer, "sync_directory", wraps=writer.sync_directory
        ) as sync:
            self.activate()
        self.assertEqual(
            [call.args for call in sync.call_args_list],
            [(self.target.parent,), (self.state.parent,)],
        )
        self.assertEqual(writer.read_regular(self.target)[1], identity)
        self.assertEqual(json.loads(self.state.read_bytes())[2], {"seed": 2})
        self.assertEqual(json.loads(self.state.read_bytes())[0], "seed")

    def test_preserve_edit_after_interruption(self):
        self.interrupt_at(self.state)
        self.target.write_bytes(b'{"seed":0,"unrelated":true}\n')
        edited = writer.read_regular(self.target)
        with self.assertRaisesRegex(ValueError, "changed after an interrupted update"):
            self.activate()
        self.assertEqual(writer.read_regular(self.target), edited)
        self.assertEqual(json.loads(self.state.read_bytes())[0], "pending-v1")
        self.args.keep_current = ("default", writer.digest(self.state.read_bytes()))
        self.activate()
        self.args.keep_current = None
        self.activate()
        self.assertEqual(writer.read_regular(self.target), edited)
        self.assertEqual(json.loads(self.state.read_bytes())[0], "seed")

    def test_old_recovery_command_cannot_accept_a_newer_update(self):
        self.interrupt_at(self.target)
        receipt = writer.digest(self.state.read_bytes())
        self.interrupt_at(self.state, value=3)
        pending = self.state.read_bytes()
        self.target.write_bytes(b'{"seed":0}\n')
        self.args.keep_current = ("default", receipt)
        with self.assertRaisesRegex(ValueError, "pending update .* changed"):
            self.activate()
        self.assertEqual(self.state.read_bytes(), pending)
        self.assertEqual(self.target.read_bytes(), b'{"seed":0}\n')

    def test_browser_running_leaves_files_alone(self):
        self.entry["desired"] = {"seed": 2}
        self.plan.write_text(json.dumps({"default": self.entry}))
        current = writer.read_regular(self.target)
        with (
            patch.object(writer, "browser_running", return_value=True),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            writer.run(self.args)
        self.assertEqual(writer.read_regular(self.target), current)

    def test_seed_keeps_exact_numbers_and_distinguishes_boolean_from_integer(self):
        self.entry["desired"] = {"seed": True, "nested": {"value": 1}}
        self.activate()
        self.target.write_bytes(
            b'{"seed":true,"nested":{"value":7},"untouched":[9007199254740993,'
            b"0.12345678901234567890123456789]}\n"
        )
        self.entry["desired"] = {"seed": 1, "nested": {"value": 1.0}}
        self.activate()
        result = self.target.read_bytes()
        self.assertIn(b'"seed":1', result)
        self.assertIn(b'"nested":{"value":7}', result)
        self.assertIn(b"[9007199254740993,0.12345678901234567890123456789]", result)

    def test_busy_activation_leaves_files_alone(self):
        lock = self.state_dir / "activation.lock"
        original = writer.read_regular(self.target)
        with lock.open("rb") as descriptor:
            writer.fcntl.flock(descriptor, writer.fcntl.LOCK_EX)
            with self.assertRaisesRegex(ValueError, "another activation"):
                self.activate()
        self.assertEqual(writer.read_regular(self.target), original)


if __name__ == "__main__":
    unittest.main(argv=sys.argv[:1])
