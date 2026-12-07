# © 2026 MarleyS439. Todos os direitos reservados.
# SPDX-License-Identifier: LicenseRef-Konstela-Proprietary
"""Servidor local (só 127.0.0.1) com páginas para a bateria de estresse."""
import sys, time, os
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs


class H(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def page(self, title, body=""):
        html = f"<!doctype html><meta charset=utf-8><title>{title}</title><body><h1>{title}</h1>{body}"
        data = html.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        u = urlparse(self.path)
        q = parse_qs(u.query)
        try:
            if u.path == "/lento":                     # demora para responder
                time.sleep(min(10, int(q.get("ms", ["3000"])[0]) / 1000))
                return self.page("Lenta")
            if u.path == "/arquivo.bin":               # download devagar
                self.send_response(200)
                self.send_header("Content-Type", "application/octet-stream")
                self.send_header("Content-Disposition", "attachment; filename=arquivo.bin")
                self.send_header("Content-Length", str(4 * 1024 * 1024))
                self.end_headers()
                for _ in range(64):
                    self.wfile.write(b"\0" * 65536)
                    time.sleep(0.1)
                return
            if u.path == "/form":                      # campo de texto (texto não enviado)
                return self.page("Formulário", "<textarea id=t autofocus></textarea>")
            if u.path == "/pesada":
                return self.page("Pesada", "<script>window.x=[];for(let i=0;i<300000;i++)x.push({i,s:'item '+i})</script>"
                                 + "".join(f"<p>Parágrafo {i}</p>" for i in range(3000)))
            name = u.path.strip("/") or "inicio"
            links = "".join(f'<a href="/p{i}">p{i}</a> ' for i in range(1, 7))
            return self.page("Página " + name, links)
        except (BrokenPipeError, ConnectionResetError):
            pass


ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
