"""Servidor local para testar o build web do Meu Financeiro.

Serve build/web em http://127.0.0.1:5310 e devolve o index.html para rotas do
app (ex.: /contas), como faz a hospedagem de produção.

Uso:  python tool/serve_web.py [porta]
"""

import functools
import http.server
import os
import sys

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "build", "web"))


class SpaHandler(http.server.SimpleHTTPRequestHandler):
    def send_head(self):
        path = self.translate_path(self.path)
        is_dir_without_index = os.path.isdir(path) and not os.path.exists(os.path.join(path, "index.html"))
        if not os.path.exists(path) or is_dir_without_index:
            self.path = "/index.html"
        return super().send_head()

    def end_headers(self):
        # Sem cache durante o desenvolvimento: cada build novo aparece ao recarregar.
        self.send_header("Cache-Control", "no-store")
        super().end_headers()


def main() -> None:
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 5310
    handler = functools.partial(SpaHandler, directory=ROOT)
    with http.server.ThreadingHTTPServer(("127.0.0.1", port), handler) as server:
        print(f"Servindo {ROOT} em http://127.0.0.1:{port}")
        server.serve_forever()


if __name__ == "__main__":
    main()
