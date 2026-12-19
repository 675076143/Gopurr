"""One authenticated desktop session. Only the backend owns the core."""
import json
import os
from pathlib import Path
import secrets
import socket
import subprocess
import tempfile
import time


class Backend:
    def __init__(self, directory, home, preview=False):
        self.session = tempfile.TemporaryDirectory(prefix="gp-", dir=os.getenv("XDG_RUNTIME_DIR"))
        root = Path(self.session.name)
        self.address = root / "desktop.sock"
        self.token = secrets.token_hex(32)
        path = root / "token"
        path.write_text(self.token)
        path.chmod(0o600)
        args = [directory / "gopurr-desktop", "--native-backend",
                "--socket", self.address, "--token-file", path,
                "--home", home, "--parent", str(os.getpid()),
                "--frontend", directory / "gopurr", "--frontend-tray"]
        if not preview:
            args.append("--production-home")
        self.process = subprocess.Popen(args)

    def call(self, method, **params):
        with socket.socket(socket.AF_UNIX) as sock:
            sock.settimeout(35)
            deadline = time.monotonic() + 15
            while True:
                if self.process.poll() is not None:
                    raise RuntimeError(f"Gopurr backend exited ({self.process.returncode})")
                try:
                    sock.connect(str(self.address))
                    break
                except (FileNotFoundError, ConnectionRefusedError):
                    if time.monotonic() >= deadline:
                        raise
                    time.sleep(.1)
            req = dict(token=self.token, method=method, params=params)
            sock.sendall(json.dumps(req).encode() + b"\n")
            with sock.makefile("rb") as stream:
                reply = json.loads(stream.readline(32 << 20))
        if reply.get("error"):
            raise RuntimeError(reply["error"]["message"])
        return reply.get("result")

    def close(self):
        if self.process.poll() is None:
            self.call("host.shutdown")
            self.process.wait(timeout=15)
        self.session.cleanup()
