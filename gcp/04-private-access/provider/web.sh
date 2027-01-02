#!/bin/bash
# Startup script: a small web server that shows the source IP it sees.
mkdir -p /srv/web
cat > /srv/web/web.py << 'PY'
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

class Web(BaseHTTPRequestHandler):
    def do_GET(self):
        texto = f"Hola desde el proveedor. Te veo con la IP {self.client_address[0]}\n".encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(texto)))
        self.end_headers()
        self.wfile.write(texto)

ThreadingHTTPServer(("", 80), Web).serve_forever()
PY
systemd-run --unit=web python3 /srv/web/web.py
