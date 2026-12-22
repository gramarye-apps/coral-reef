#!/usr/bin/env python3
"""Static server for the Reef page: python3 tools/serve.py [port]

The same as http.server, except that every file is sent with
"Cache-Control: no-cache": a browser then always asks whether its copy is
still current, instead of holding a stale one after an edit.
"""
import functools
import http.server
import sys

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8771


class Handler(http.server.SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header("Cache-Control", "no-cache")
        super().end_headers()


http.server.ThreadingHTTPServer(("127.0.0.1", PORT), functools.partial(Handler, directory=".")).serve_forever()
