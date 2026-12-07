#!/usr/bin/env python3
import json
import os
import sys


def main() -> int:
    try:
        payload = json.load(sys.stdin)
    except Exception:
        print(json.dumps({"decision": "allow"}))
        return 0

    tool = payload.get("toolCall") or {}
    name = tool.get("name") or ""
    args = tool.get("args") or {}

    if name not in ("edit_file", "write_file"):
        print(json.dumps({"decision": "allow"}))
        return 0

    path = args.get("Path") or ""
    norm = path.replace("\\", "/")

    # Guard 1: Prevent stray non-Swift files inside native/Sources/<Target>/ (avoids SwiftPM unhandled-file warnings).
    if "/native/Sources/" in norm and os.path.splitext(norm)[1].lower() != ".swift":
        print(json.dumps({
            "decision": "deny",
            "reason": "Keep non-Swift files (such as AGENTS.md) out of native/Sources/; place rules under .agents/rules/ instead."
        }))
        return 0

    # Guard 2: Keep WaalDeckCore strictly UI-agnostic.
    if "/native/Sources/WaalDeckCore/" in norm:
        text_blobs = [args.get("Content") or "", args.get("Replacement") or ""]
        for edit in args.get("Edits") or []:
            if isinstance(edit, dict):
                text_blobs.append(edit.get("Replacement") or "")
        combined = "\n".join(text_blobs)
        if "import SwiftUI" in combined or "import AppKit" in combined:
            print(json.dumps({
                "decision": "deny",
                "reason": "WaalDeckCore must stay UI-agnostic (do not import SwiftUI or AppKit)."
            }))
            return 0

    print(json.dumps({"decision": "allow"}))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
