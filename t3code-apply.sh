#!/bin/bash
set -e

DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

exec python3 - "$DOTFILES_DIR/t3code/keybindings.json" <<'PY'
import json
import os
import stat
import sys
from pathlib import Path
from tempfile import NamedTemporaryFile

source = Path(sys.argv[1])
base = Path(os.environ.get("T3CODE_HOME") or "~/.t3").expanduser()
target = (base / "userdata/keybindings.json").resolve()

original = target.read_bytes() if target.exists() else None
current = json.loads(original) if original is not None else []
overrides = json.loads(source.read_bytes())
if not isinstance(current, list) or not isinstance(overrides, list):
    sys.exit("Both keybindings files must contain a JSON array.")

by_command = {}
for index, rule in enumerate(overrides, start=1):
    if not isinstance(rule, dict) or any(
        not isinstance(rule.get(field), str) or not rule[field].strip()
        for field in ("key", "command")
    ):
        sys.exit(f"{source}: override {index} needs a non-empty key and command.")
    if "when" in rule and (not isinstance(rule["when"], str) or not rule["when"].strip()):
        sys.exit(f"{source}: override {index} needs a non-empty when condition.")
    by_command.setdefault(rule["command"], []).append(rule)

pending = by_command.copy()
updated = []
for rule in current:
    command = rule["command"]
    if command in by_command:
        updated.extend(pending.pop(command, []))
    else:
        updated.append(rule)
for rules in pending.values():
    updated.extend(rules)

if updated == current:
    print("T3 Code keybindings are already up to date.")
    sys.exit(0)
if len(updated) > 256:
    sys.exit("T3 Code supports at most 256 keybindings.")

target.parent.mkdir(parents=True, exist_ok=True)
with NamedTemporaryFile(dir=target.parent, delete=False) as temp:
    staged = Path(temp.name)
    try:
        temp.write((json.dumps(updated, indent=2, ensure_ascii=False) + "\n").encode("utf-8"))
        temp.close()
        latest = target.read_bytes() if target.exists() else None
        if latest != original:
            sys.exit("T3 Code keybindings changed during the update. Run the script again.")
        if original is not None:
            staged.chmod(stat.S_IMODE(target.stat().st_mode))
            with NamedTemporaryFile(dir=target.parent, prefix="keybindings.json.bak-", delete=False) as backup:
                backup.write(original)
            print(f"Backup saved to {backup.name}")
        staged.replace(target)
    finally:
        staged.unlink(missing_ok=True)
print(f"Updated {target}")
PY
