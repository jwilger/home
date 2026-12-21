"""Prune stale local sessions through Codex, preserving referenced history."""

import json
import os
import re
import stat
import subprocess
import sys
import time
from pathlib import Path

ROLLOUT = re.compile(
    r"rollout-\d{4}-\d{2}-\d{2}T\d{2}-\d{2}-\d{2}-"
    r"([0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12})\.jsonl"
)
REFERENCED = re.compile(
    r"cannot delete thread [0-9a-f-]{36}: forked history still references it"
)


def is_stale(path, cutoff):
    try:
        info = path.lstat()
    except FileNotFoundError:
        return False
    return stat.S_ISREG(info.st_mode) and info.st_mtime <= cutoff


def prune(codex, retention_days):
    codex_home = Path(os.environ.get("CODEX_HOME") or Path.home() / ".codex")
    cutoff = time.time() - retention_days * 86400
    candidates = {
        match[1]: path
        for path in (codex_home / "sessions").rglob("rollout-*.jsonl")
        if (match := ROLLOUT.fullmatch(path.name)) and is_stale(path, cutoff)
    }
    if not candidates:
        return 0

    failed = False
    with subprocess.Popen(
        [codex, "app-server", "--listen", "stdio://"],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        text=True,
        env={**os.environ, "CODEX_HOME": str(codex_home)},
    ) as server:
        stdin, stdout = server.stdin, server.stdout
        assert stdin is not None and stdout is not None

        def send(message):
            print(json.dumps(message), file=stdin, flush=True)

        def request(request_id, method, params):
            send({"id": request_id, "method": method, "params": params})
            for line in stdout:
                try:
                    response = json.loads(line)
                except json.JSONDecodeError as error:
                    raise RuntimeError(f"Invalid Codex app-server reply to {method}") from error
                if response.get("id") == request_id and "method" not in response:
                    return response
            raise RuntimeError(f"Codex app-server closed before replying to {method}")

        try:
            hello = request(0, "initialize", {
                "clientInfo": {"name": "codex-session-prune", "version": "1"},
            })
            if "result" not in hello:
                raise RuntimeError(f"Codex app-server initialization failed: {hello}")
            send({"method": "initialized"})

            for request_id, (session_id, path) in enumerate(candidates.items(), 1):
                # A previous deletion can remove descendants. Recheck age too.
                if not is_stale(path, cutoff):
                    continue
                result = request(request_id, "thread/delete", {"threadId": session_id})
                if "result" in result:
                    print(f"Deleted stale Codex session {session_id}", flush=True)
                    continue
                error = result.get("error", {})
                message = error.get("message", "")
                if error.get("code") == -32600 and REFERENCED.fullmatch(message):
                    print(f"Keeping Codex session {session_id}: {message}", flush=True)
                else:
                    print(f"Failed to delete Codex session {session_id}: {result}", file=sys.stderr)
                    failed = True
        finally:
            stdin.close()
        # A delete response can be followed by notifications. Keep stdout open
        # until the server has seen EOF and finished sending them.
        for _ in stdout:
            pass
    if server.returncode:
        print(f"Codex app-server exited with status {server.returncode}", file=sys.stderr)
        failed = True
    return int(failed)


if __name__ == "__main__":
    sys.exit(prune(sys.argv[1], int(sys.argv[2])))
