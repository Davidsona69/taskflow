"""A tiny web server for the traffic labs. NAME is its answer, DELAY makes it slow, /count says how often it was called."""

import os
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

NAME, DELAY = os.environ["NAME"], float(os.environ.get("DELAY", "0"))
calls = 0


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        global calls
        if self.path == "/count":
            answer = str(calls)
        else:
            calls += 1
            time.sleep(DELAY)
            answer = f"{NAME} answered {self.path}"
        try:
            self.send_response(200)
            self.end_headers()
            self.wfile.write(answer.encode() + b"\n")
        except BrokenPipeError:
            pass  # the proxy stopped waiting

    def log_message(self, *args):
        pass


ThreadingHTTPServer(("", 8000), Handler).serve_forever()
