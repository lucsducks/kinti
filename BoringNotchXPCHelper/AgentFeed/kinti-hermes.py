"""Kinti: tells the notch whether Hermes is working, waiting, finished or failed.

SPDX-License-Identifier: GPL-3.0-only

Installed by Kinti (Settings, Catalog). Only the session id and the project
folder leave this file: never prompts, output or commands. Remove it from
Kinti, or with `hermes plugins disable kinti`.
"""

import json
import os
import queue
import subprocess
import threading
import time

NOTCH_FEED = "@NOTCH_FEED@"
HEARTBEAT = 60

_events = queue.Queue(maxsize=64)
_last = {"session": "", "beat": 0.0}


def _send(state, session):
    payload = json.dumps({"session_id": session, "cwd": os.environ.get("TERMINAL_CWD") or os.getcwd()})
    try:
        subprocess.run(
            [NOTCH_FEED, "event", "hermes", state, payload],
            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=5, check=False,
        )
    except Exception:
        pass


def _worker():
    while True:
        state, session = _events.get()
        _send(state, session)
        _events.task_done()


def _report(state, session, wait=False):
    session = str(session or _last["session"] or "")
    if not session:
        return
    _last["session"] = session
    try:
        _events.put_nowait((state, session))
    except queue.Full:
        return
    if wait:
        # The process may end right after the turn does.
        limit = time.monotonic() + 2
        while _events.unfinished_tasks and time.monotonic() < limit:
            time.sleep(0.02)


def _on_start(session_id="", **_):
    _last["beat"] = time.monotonic()
    _report("running", session_id)


def _on_tool(session_id="", **_):
    if time.monotonic() - _last["beat"] >= HEARTBEAT:
        _last["beat"] = time.monotonic()
        _report("working", session_id)


def _on_approval(surface="", **_):
    # "smart" approvals are decided by a model, nobody is being waited for.
    if surface != "smart":
        _report("waiting", "")


def _on_answer(surface="", **_):
    if surface != "smart":
        _report("running", "")


def _on_end(session_id="", completed=False, interrupted=False, **_):
    _report("clear" if interrupted else "done" if completed else "error", session_id, wait=True)


def register(ctx):
    threading.Thread(target=_worker, name="kinti", daemon=True).start()
    ctx.register_hook("pre_llm_call", _on_start)
    ctx.register_hook("post_tool_call", _on_tool)
    ctx.register_hook("pre_approval_request", _on_approval)
    ctx.register_hook("post_approval_response", _on_answer)
    ctx.register_hook("on_session_end", _on_end)
