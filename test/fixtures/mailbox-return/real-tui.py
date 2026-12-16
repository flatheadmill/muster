"""Attended Codex characterization. Run with idle, active, or reconnect.

Use --parent outside the OS temp directory, with a short writable pathname.
Each run creates and removes a new home, app-server socket and model endpoint.
The scripted model returns text; it never calls a tool. This is independent of
the normal test suite, whose returning consumer executes the actual mailbox read.
"""
import argparse
import contextlib
import fcntl
import http.server
import json
import os
from pathlib import Path
import pty
import select
import shutil
import struct
import subprocess
import tempfile
import termios
import threading
import time


class Model(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_POST(self):
        body = self.rfile.read(int(self.headers["Content-Length"]))
        items = json.loads(body).get("input", [])
        users = [part.get("text") for item in items if item.get("role") == "user"
                 for part in item.get("content", []) if isinstance(part, dict)]
        self.server.requests.append(users)
        if "hold-first-turn" in users:
            self.server.release.wait(25)
        records = [
            {"type": "response.created", "response": {"id": "r1"}},
            {"type": "response.output_item.done", "item": {"type": "message", "id": "m1",
             "role": "assistant", "content": [{"type": "output_text", "text": "Fixture received."}]}},
            {"type": "response.completed", "response": {"id": "r1", "usage": {
                "input_tokens": 1, "output_tokens": 1, "total_tokens": 2}}},
        ]
        data = "".join(f"event: {r['type']}\ndata: {json.dumps(r)}\n\n" for r in records).encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        with contextlib.suppress(OSError):
            self.wfile.write(data)


def stop(process):
    if process.poll() is None:
        process.terminate()
        try:
            process.wait(4)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()


def until(check, seconds=15):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        if check():
            return
        time.sleep(0.05)
    raise RuntimeError("fixture timed out waiting for " + check.__name__)


def characterize(mode, root, cleanup):
    repo = Path(__file__).resolve().parents[3]
    codex = shutil.which("codex")
    node = subprocess.check_output(["node", "-p", "process.execPath"], text=True).strip()
    nudge = [node, str(repo / "bin/codex-nudge"), "--socket", str(root / "app.sock")]
    mailbox = root / "m"
    home = root / "codex"
    pane = root / "pane/workshop"
    for directory in (home, root / "tmp", pane, mailbox / "codex/workshop"):
        directory.mkdir(parents=True)
    model = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Model)
    model.requests = []
    model.release = threading.Event()
    threading.Thread(target=model.serve_forever, daemon=True).start()
    cleanup.callback(model.server_close)
    cleanup.callback(model.shutdown)
    cleanup.callback(model.release.set)
    (home / "config.toml").write_text(f'''model_provider = "fixture"
model = "fixture"
approval_policy = "never"
sandbox_mode = "read-only"
check_for_update_on_startup = false
cli_auth_credentials_store = "file"
[model_providers.fixture]
name = "Local fixture"
base_url = "http://127.0.0.1:{model.server_port}/v1"
wire_api = "responses"
requires_openai_auth = false
[projects."{root}"]
trust_level = "trusted"
[analytics]
enabled = false
[feedback]
enabled = false
''')
    env = {
        "PATH": str(Path(node).parent) + os.pathsep + os.environ["PATH"],
        "HOME": str(root), "CODEX_HOME": str(home), "TMPDIR": str(root / "tmp"),
        "MUSTER_STATE_HOME": str(mailbox), "TERM": "xterm-256color", "LANG": "en_US.UTF-8",
        "HTTP_PROXY": "http://127.0.0.1:9", "HTTPS_PROXY": "http://127.0.0.1:9",
        "ALL_PROXY": "http://127.0.0.1:9", "NO_PROXY": "127.0.0.1,localhost",
    }
    log = cleanup.enter_context(open(root / "server.log", "wb"))
    remote = "unix://" + str(root / "app.sock")

    def command(argv, data=None, check=True):
        return subprocess.run(argv, input=data, capture_output=True, text=True,
                              env=env, cwd=root, timeout=20, check=check)

    def daemon(argv):
        process = subprocess.Popen(argv, stdin=subprocess.DEVNULL, stdout=log, stderr=log,
                                   env=env, cwd=root)
        cleanup.callback(stop, process)
        return process

    def launch_server():
        process = daemon([codex, "app-server", "--listen", remote])

        def ready():
            if process.poll() is not None:
                raise RuntimeError((root / "server.log").read_text()[-1200:])
            return (root / "app.sock").exists() and command(
                nudge + ["--initialize-only"], check=False).returncode == 0
        until(ready)
        return process

    server = launch_server()
    cfg = json.dumps({"model": "fixture", "cwd": str(root), "approvalPolicy": "never",
                      "sandbox": "read-only"})
    thread = json.loads(command(nudge + ["--start-thread", "--resume-config", cfg]).stdout)["threadId"]
    (mailbox / "codex/workshop/sid.json").write_text(json.dumps(thread))
    prompt = "You have messages: `muster messages read --slug workshop`."
    initial = "baseline-before-upgrade" if mode == "reconnect" else prompt
    if mode == "active":
        command(nudge + ["--thread", thread, "--resume-config", cfg], "hold-first-turn")
        until(lambda: bool(model.requests))

    master, slave = pty.openpty()
    fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", 42, 130, 0, 0))

    def controlling_tty():
        os.setsid()
        fcntl.ioctl(0, termios.TIOCSCTTY, 0)

    try:
        terminal = subprocess.Popen([codex, "resume", "--remote", remote, thread, initial],
                                    env=env, cwd=root, stdin=slave, stdout=slave, stderr=slave,
                                    preexec_fn=controlling_tty)
    except BaseException:
        os.close(master)
        raise
    finally:
        os.close(slave)
    cleanup.callback(stop, terminal)
    # Release the PTY before waiting for the TUI to finish flushing its display.
    cleanup.callback(os.close, master)

    def pump(seconds, predicate):
        deadline = time.monotonic() + seconds
        while not predicate() and time.monotonic() < deadline:
            if terminal.poll() is not None:
                raise RuntimeError(f"TUI exited with status {terminal.returncode}")
            if select.select([master], [], [], 0.1)[0]:
                screen = os.read(master, 65536)
                if b"\x1b[6n" in screen:
                    os.write(master, b"\x1b[1;1R")
        return predicate()

    if mode == "active":
        pump(2, lambda: False)
        model.release.set()
    if not pump(14, lambda: any(initial in items for items in model.requests)):
        raise RuntimeError("initial prompt did not reach the local model")
    print(f"{mode}: real resume prompt reached the fixture model ({len(model.requests)} requests)", flush=True)
    if mode != "reconnect":
        return

    def thread_state():
        result = command(nudge + ["--read-thread", "--thread", thread])
        return json.loads(result.stdout)["status"]["type"]

    until(lambda: thread_state() == "idle")
    before = len(model.requests)
    stop(server)
    pump(1, lambda: False)
    # The surviving relay completes a failed connection attempt while the
    # mailbox receives a real file. It cannot replay that completed failure.
    control = root / "relay.sock"
    daemon([node, str(repo / "bin/codex-nudge-relay"), "--control", str(control),
            "--socket", str(root / "app.sock"), "--queue", str(mailbox / "codex/nudges")])
    until(control.exists)
    messages = [str(repo / "bin/muster"), "messages"]
    sent = command(messages + ["send", "--slug", "workshop"], "fixture read instruction")
    assert json.loads(sent.stdout)["status"] == "ok", sent.stdout
    assert "could not be nudged" in sent.stderr, sent.stderr
    queued = mailbox / "codex/nudges/requests"
    assert queued.is_dir() and not list(queued.glob("*.json")), sent.stderr
    assert "remains queued" not in sent.stderr, sent.stderr
    command(messages + ["peek", "--slug", "workshop"])
    launch_server()
    states = []

    def reconnected():
        state = thread_state()
        if not states or state != states[-1]:
            states.append(state)
        return state in ("idle", "active")

    if not pump(18, reconnected):
        raise RuntimeError(f"surviving terminal did not reload its thread: {states}")
    pump(2, lambda: False)
    command(messages + ["peek", "--slug", "workshop"])
    new_requests = model.requests[before:]
    assert all(prompt not in items for items in new_requests)
    print(f"surviving TUI reloaded without Muster: {states}; mailbox still unread; "
          f"new model requests: {len(new_requests)}; mailbox prompts: 0")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=["idle", "active", "reconnect"])
    parser.add_argument("--parent", required=True, type=Path)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="p18-", dir=args.parent.resolve()) as name:
        with contextlib.ExitStack() as resources:
            characterize(args.mode, Path(name), resources)
