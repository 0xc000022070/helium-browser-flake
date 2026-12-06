"""Wait for Helium to install an extension and record its approval state."""

import json
import subprocess
import sys
import threading
import time
from pathlib import Path

from watchdog.events import FileSystemEventHandler
from watchdog.observers import Observer


PREFERENCES_FILES = ("Preferences", "Secure Preferences")


class ExtensionChanges(FileSystemEventHandler):
    def __init__(self, profile, extension_dir, require_approval, wake):
        self.extension_dir = extension_dir
        self.parents = {extension_dir, extension_dir.parent}
        self.preferences = (
            {profile / name for name in PREFERENCES_FILES} if require_approval else set()
        )
        self.wake = wake

    def on_any_event(self, event):
        if event.event_type in {"opened", "closed_no_write"}:
            return
        for name in (event.src_path, event.dest_path):
            if not name:
                continue
            path = Path(name)
            if (
                path in self.preferences
                or path in self.parents
                or (path.name == "manifest.json" and path.is_relative_to(self.extension_dir))
            ):
                self.wake.set()
                return


def awaits_approval(profile, extension):
    for name in PREFERENCES_FILES:
        try:
            data = json.loads((profile / name).read_text())
        except (FileNotFoundError, json.JSONDecodeError):
            continue
        settings = data.get("extensions", {}).get("settings", {}).get(extension, {})
        # Chromium DISABLE_EXTERNAL_EXTENSION, pending user approval.
        if 8192 in settings.get("disable_reasons", []):
            return True
    return False


def wait_for_extension(profile, extension, command):
    wake = threading.Event()
    require_approval = sys.platform == "darwin"
    extension_dir = profile / "Extensions" / extension
    observer = Observer()
    observer.schedule(
        ExtensionChanges(profile, extension_dir, require_approval, wake),
        str(profile),
        recursive=True,
    )
    observer.start()
    deadline = time.monotonic() + 90
    try:
        if extension_dir.exists():
            raise RuntimeError(f"Extension {extension} already exists in the test profile")
        with subprocess.Popen(command) as browser:
            exited = threading.Event()

            def notify_exit():
                browser.wait()
                exited.set()
                wake.set()

            waiter = threading.Thread(target=notify_exit)
            waiter.start()
            try:
                while True:
                    # Clear before reading so changes during the snapshot wake us again.
                    wake.clear()
                    installed = any(path.is_file() for path in extension_dir.glob("*/manifest.json"))
                    if installed and (not require_approval or awaits_approval(profile, extension)):
                        print(f"Verified extension {extension}")
                        return
                    if exited.is_set():
                        raise RuntimeError(f"Helium exited before extension verification ({browser.returncode})")
                    remaining = deadline - time.monotonic()
                    if remaining <= 0:
                        missing = "approval state" if installed else "download"
                        raise RuntimeError(f"Timed out waiting for extension {extension} {missing}")
                    wake.wait(remaining)
            finally:
                if not exited.is_set():
                    browser.terminate()
                    if not exited.wait(5):
                        browser.kill()
                waiter.join()
    finally:
        observer.stop()
        observer.join()


if __name__ == "__main__":
    _, profile, extension, *command = sys.argv
    try:
        wait_for_extension(Path(profile).resolve(), extension, command)
    except RuntimeError as error:
        sys.exit(str(error))
