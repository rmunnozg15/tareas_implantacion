"""Toma medidas de esta instalación y guarda una instantánea por fase."""
import json
import os
import subprocess
import sys
from datetime import datetime, timezone
from html.parser import HTMLParser
from pathlib import Path

class Metadata(HTMLParser):
    generator = ""
    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == "meta" and attrs.get("name", "").lower() == "generator":
            self.generator = attrs.get("content", "")

def run(*args):
    return subprocess.check_output(args, text=True).strip()

web = os.environ["WEB"]
wp = ["sudo", "-Hu", "wpdeploy", "--", "/usr/local/bin/wp", "--path=" + web]
site = os.environ["URL"]
curl = ["curl", "-sS", "--cacert", os.environ["CERT"]]
headers = run(*curl, "-I", site + "/")
server = ""
for header in headers.splitlines():
    if header.lower().startswith("server:"):
        server = header.split(":", 1)[1].strip()
        break
meta = Metadata()
meta.feed(run(*curl, "-f", site + "/"))
plugin = os.environ["LOGIN_PLUGIN"]
active = subprocess.run(wp + ["plugin", "is-active", plugin]).returncode == 0
limite = "Plugin inactivo"
if active:
    intentos = run(*wp, "option", "get", "limit_login_allowed_retries")
    segundos = run(*wp, "option", "get", "limit_login_lockout_duration")
    limite = f"{intentos} intentos / {segundos} s"
controls = {
    "token_configurado": bool(os.environ.get("WPSCAN_API_TOKEN")),
    "utc": datetime.now(timezone.utc).isoformat(),
    "servidor": server,
    "generador_html": meta.generator or "Ausente",
    "readme": run(*curl, "-o", "/dev/null", "-w", "%{http_code}", site + "/readme.html"),
    "license": run(*curl, "-o", "/dev/null", "-w", "%{http_code}", site + "/license.txt"),
    "edicion_bloqueada": run(*wp, "eval", "echo defined('DISALLOW_FILE_EDIT') && DISALLOW_FILE_EDIT ? 'Sí' : 'No';"),
    "limite": limite,
}
path = Path(os.environ["AUDIT"]) / (sys.argv[1] + "-controles.json")
path.write_text(json.dumps(controls, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
