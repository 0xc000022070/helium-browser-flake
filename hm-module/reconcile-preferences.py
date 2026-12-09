import argparse
import fcntl
import hashlib
import os
import shlex
import stat
import subprocess
import sys
import tempfile
from pathlib import Path

import simplejson as json

ANY_CONTENTS = object()


def read_regular(path):
    try:
        descriptor = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    except FileNotFoundError:
        return None, None
    try:
        info = os.fstat(descriptor)
        if not stat.S_ISREG(info.st_mode):
            raise ValueError(f"expected a regular file at {path}")
        with os.fdopen(descriptor, "rb", closefd=False) as source:
            data = source.read()
        if os.fstat(descriptor).st_ctime_ns != info.st_ctime_ns:
            raise ValueError(f"{path} changed while reading. Close Helium and retry")
    finally:
        os.close(descriptor)
    return data, [info.st_dev, info.st_ino, info.st_ctime_ns, digest(data)]


def digest(data):
    return hashlib.sha256(data).hexdigest() if data is not None else None


def sync_directory(directory):
    descriptor = os.open(directory, os.O_RDONLY | os.O_DIRECTORY)
    try:
        os.fsync(descriptor)
    finally:
        os.close(descriptor)


def write_atomic(path, data, *, before=ANY_CONTENTS):
    descriptor, temporary = tempfile.mkstemp(dir=path.parent, prefix=f".{path.name}.")
    try:
        with os.fdopen(descriptor, "wb") as output:
            output.write(data)
            output.flush()
            os.fsync(output.fileno())
        if before is not ANY_CONTENTS and read_regular(path)[1] != before:
            raise ValueError(
                f"{path} changed during reconciliation. Close Helium and retry"
            )
        os.replace(temporary, path)
        sync_directory(path.parent)
    finally:
        Path(temporary).unlink(missing_ok=True)


def encode(value):
    return json.dumps(value, separators=(",", ":")).encode() + b"\n"


def recover(state, target, current, identity, previous, args, key):
    value = decode(previous) if previous is not None else None
    if not (isinstance(value, list) and value and value[0] == "pending-v1"):
        if args.keep_current:
            raise ValueError(f"no pending update for {target}")
        return previous, previous
    if len(value) != 4:
        raise ValueError(f"invalid pending update at {state}")
    _, evidence, old_record, new_record = value
    if (
        not isinstance(evidence, dict)
        or not {"target", "before", "after"} <= evidence.keys()
        or not isinstance(evidence["after"], str)
        or not isinstance(new_record, str)
        or not isinstance(decode(new_record), (dict, list))
        or not (old_record is None or isinstance(old_record, str))
    ):
        raise ValueError(f"invalid pending update at {state}")
    if evidence["target"] != str(target):
        raise ValueError(
            f"pending update at {state} is for a different profile path. "
            "Restore the original profile declaration and resolve the update before moving it"
        )
    receipt = digest(previous)
    if args.keep_current and args.keep_current[1] != receipt:
        raise ValueError(f"pending update for {target} changed. Run activation again")
    if args.keep_current and current is None:
        raise ValueError(
            f"no preferences at {target}; start and close Helium before keeping them"
        )
    if args.keep_current or digest(current) == evidence["after"]:
        record = new_record.encode()
        # The previous process might have exited immediately after renaming
        # Preferences, before syncing its directory.
        sync_directory(target.parent)
        write_atomic(state, record)
        return record, record
    if identity == evidence["before"]:
        # A newer declaration may supersede an attempt that never reached the profile.
        return old_record.encode() if old_record is not None else None, previous
    command = shlex.join(
        [sys.executable, "-I", *sys.argv, "--keep-current", key, receipt]
    )
    raise ValueError(
        f"{target} changed after an interrupted update. With Helium closed, "
        f"run {command} to keep its current values, then activate again"
    )


def decode(data):
    # Chromium preferences can contain numbers outside binary64 precision.
    return json.loads(data, use_decimal=True)


def json_equal(left, right):
    if isinstance(left, dict) and isinstance(right, dict):
        return left.keys() == right.keys() and all(
            json_equal(value, right[key]) for key, value in left.items()
        )
    if isinstance(left, list) and isinstance(right, list):
        return len(left) == len(right) and all(
            json_equal(a, b) for a, b in zip(left, right, strict=True)
        )
    if isinstance(left, bool) or isinstance(right, bool):
        return left is right
    return left == right


def seed_changes(previous, desired):
    changes = {}
    for key, value in desired.items():
        if isinstance(value, dict) and value:
            old = previous.get(key)
            nested = seed_changes(old if isinstance(old, dict) else {}, value)
            if nested:
                changes[key] = nested
        elif key not in previous or not json_equal(previous[key], value):
            changes[key] = value
    return changes


def remove_owned(current, owned):
    current = current.copy()
    for key, value in owned.items():
        if isinstance(value, dict) and value:
            child = current.get(key)
            if isinstance(child, dict):
                current[key] = remove_owned(child, value)
            elif child is not None:
                raise ValueError("owned preference path traverses a non-object")
        else:
            current.pop(key, None)
    return current


def merge(current, updates):
    current = current.copy()
    for key, value in updates.items():
        if isinstance(value, dict) and isinstance(current.get(key), dict):
            current[key] = merge(current[key], value)
        else:
            current[key] = value
    return current


def desired_update(target, entry, current, previous):
    mode = entry["mode"]
    desired = entry["desired"]
    try:
        preferences = decode(current) if current is not None else {}
        if not isinstance(preferences, dict):
            raise TypeError("expected a preferences object")
        owned = decode(previous) if previous is not None else {}
        if isinstance(owned, dict):
            # Legacy records contain only the managed declaration.
            if mode == "seed":
                owned = {}
        elif isinstance(owned, list) and len(owned) == 3 and isinstance(owned[2], dict):
            owned = owned[2] if owned[:2] == [mode, target] else {}
        else:
            raise ValueError("invalid ownership record")

        if mode == "seed":
            updated = merge(preferences, seed_changes(owned, desired))
        else:
            updated = merge(remove_owned(preferences, owned), desired)
        record = desired if mode == "local-state" else [mode, target, desired]
        changed = current is None or not json_equal(preferences, updated)
        return encode(record), encode(updated) if changed else None
    except (TypeError, ValueError):
        raise ValueError(
            f"invalid preferences or ownership record for {target}"
        ) from None


def reconcile(root, key, entry, args):
    target = root / entry["target"]
    state = root / ".helium-browser-flake" / f"{key}.json"
    if target.parent.is_symlink():
        raise ValueError(f"expected a profile directory at {target.parent}")
    target.parent.mkdir(mode=0o700, exist_ok=True)
    current, identity = read_regular(target)
    previous, _ = read_regular(state)
    previous, recorded = recover(state, target, current, identity, previous, args, key)
    if args.keep_current:
        return

    ownership = None if current is None and entry["mode"] == "seed" else previous
    record, changed = desired_update(
        f"{args.config}/{entry['target']}", entry, current, ownership
    )
    if changed is None:
        if recorded != record:
            write_atomic(state, record)
        return

    if recorded != record:
        # Normal records keep their old format. Older writers reject this
        # four-field intent instead of replaying it across the two updates.
        # Persist the state and profile directory entries before the journal.
        sync_directory(root)
        write_atomic(
            state,
            encode(
                [
                    "pending-v1",
                    {
                        "target": str(target),
                        "before": identity,
                        "after": digest(changed),
                    },
                    previous.decode() if previous is not None else None,
                    record.decode(),
                ]
            ),
        )
    write_atomic(target, changed, before=identity)
    if recorded != record:
        write_atomic(state, record)


def browser_running(args):
    result = subprocess.run(
        [args.pgrep, "-u", str(os.getuid()), "-x", args.process],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        check=False,
    )
    if result.returncode not in (0, 1):
        raise ValueError("could not determine whether Helium is running")
    return result.returncode == 0


def run(args):
    if browser_running(args):
        message = "Helium is running. Close it before reconciling preferences."
        if args.keep_current:
            raise ValueError(message)
        print(f"helium-browser: {message}")
        return
    plan = decode(Path(args.plan).read_bytes())
    if args.keep_current:
        key, _ = args.keep_current
        if key not in plan:
            raise ValueError("unknown preference state key")
        plan = {key: plan[key]}

    root = Path(args.config).resolve()
    state_directory = root / ".helium-browser-flake"
    state_directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    if state_directory.is_symlink():
        raise ValueError(f"expected a state directory at {state_directory}")
    lock = state_directory / "activation.lock"
    descriptor = os.open(
        lock, os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW | os.O_NONBLOCK, 0o600
    )
    try:
        if not stat.S_ISREG(os.fstat(descriptor).st_mode):
            raise ValueError(f"expected a regular lock file at {lock}")
        try:
            fcntl.flock(descriptor, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise ValueError(
                "another activation is reconciling Helium preferences. Retry"
            ) from None
        if browser_running(args):
            raise ValueError("Helium started during activation. Close it and retry")
        for key, entry in plan.items():
            reconcile(root, key, entry, args)
    finally:
        os.close(descriptor)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("config")
    parser.add_argument("plan")
    parser.add_argument("--pgrep", required=True)
    parser.add_argument("--process", required=True)
    parser.add_argument("--keep-current", nargs=2, metavar=("STATE_KEY", "RECEIPT"))
    try:
        run(parser.parse_args())
    except (OSError, ValueError) as error:
        print(f"helium-browser: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
