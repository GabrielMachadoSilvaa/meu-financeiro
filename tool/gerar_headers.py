"""Gera web/_headers (cabeçalhos de segurança da Cloudflare Pages) com o endereço do seu Supabase.

A política de conteúdo (CSP) só deixa o app se conectar ao próprio site e ao SEU projeto
Supabase. O arquivo gerado fica fora do Git, porque contém o endereço do seu projeto.

Uso (antes de `flutter build web`):

    python tool/gerar_headers.py env/prod.json
"""
import json
import sys
from pathlib import Path
from urllib.parse import urlparse

TEMPLATE = """/*
  Content-Security-Policy: {csp}
  X-Content-Type-Options: nosniff
  X-Frame-Options: DENY
  Referrer-Policy: strict-origin-when-cross-origin
  Permissions-Policy: camera=(), microphone=(), geolocation=(), payment=(), usb=()
  Strict-Transport-Security: max-age=31536000
  X-Robots-Tag: noindex, nofollow
"""


def main() -> None:
    if len(sys.argv) != 2:
        sys.exit('Uso: python tool/gerar_headers.py env/prod.json')
    env = json.loads(Path(sys.argv[1]).read_text(encoding='utf-8'))
    url = urlparse(env.get('SUPABASE_URL', ''))
    if url.scheme != 'https' or not url.hostname or 'SEU-PROJETO' in url.hostname.upper():
        sys.exit('SUPABASE_URL ausente ou inválida no arquivo (precisa ser https://<projeto>.supabase.co).')
    host = url.hostname
    csp = '; '.join([
        "default-src 'self'",
        "script-src 'self' 'wasm-unsafe-eval'",  # CanvasKit (WebAssembly)
        "style-src 'self' 'unsafe-inline'",  # estilos que o Flutter injeta
        "img-src 'self' data: blob:",
        "font-src 'self' data:",
        f"connect-src 'self' https://{host} wss://{host}",
        "worker-src 'self' blob:",
        "manifest-src 'self'",
        "object-src 'none'",
        "frame-ancestors 'none'",
        "base-uri 'self'",
        "form-action 'self'",
    ])
    out = Path(__file__).resolve().parent.parent / 'web' / '_headers'
    out.write_text(TEMPLATE.format(csp=csp), encoding='utf-8', newline='\n')
    print(f'Gerado {out.name} (Supabase: {host})')


if __name__ == '__main__':
    main()
