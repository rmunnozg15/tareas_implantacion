"""Compone el informe con ambos JSON del escáner y las medidas del servidor."""
import json
import os
from pathlib import Path

root = Path(os.environ["AUDIT"])
def load(name):
    return json.loads((root / (name + ".json")).read_text())

def cell(value):
    return str(value).replace("|", "&#124;").replace("\n", " ")

def version(scan):
    data = scan.get("version") or {}
    return data.get("number") or "Sin identificar"

before, after = load("antes"), load("despues")
a, b = load("antes-controles"), load("despues-controles")
rows = [
    ("Cabecera Server", "Identificación de la versión de Nginx", "server_tokens off", "servidor"),
    ("Generador del HTML", "Divulgación de la versión del CMS", "Filtro en el plugin obligatorio", "generador_html"),
    ("GET /readme.html", "Información pública de la distribución", "Retirada del fichero", "readme"),
    ("GET /license.txt", "Identificación de la distribución", "Retirada de la copia pública", "license"),
    ("Bloqueo del editor", "Cambios de código desde una cuenta comprometida", "DISALLOW_FILE_EDIT", "edicion_bloqueada"),
    ("Política de acceso", "Intentos reiterados de inicio de sesión", "Limit Login Attempts Reloaded", "limite"),
]
lines = ["# Auditoría de WordPress", "", f"Primera toma (UTC): {a['utc']}. Segunda toma (UTC): {b['utc']}.",
         "", "## Mediciones directas de HTTP y del servidor", "", "| Hallazgo | Antes | Riesgo | Medida aplicada | Resultado después |",
         "|---|---|---|---|---|"]
for name, risk, measure, key in rows:
    lines.append("| " + " | ".join(map(cell, [name, a[key], risk, measure, b[key]])) + " |")
lines += ["", "## Comparación de WPScan", "",
          "| Hallazgo | Antes | Riesgo | Medida aplicada | Resultado después |", "|---|---|---|---|---|",
          f"| Versión de WordPress | {version(before)} | Identificación del núcleo | Retirada de señales públicas | {version(after)} |"]
def findings(scan):
    return {entry.get("type") or entry.get("to_s"): entry for entry in scan.get("interesting_findings") or []}
prior, later = findings(before), findings(after)
measures = {
    "headers": ("Divulgación de software", "Ocultación de la versión de Nginx"),
    "readme": ("Identificación del paquete instalado", "Retirada de archivos informativos"),
    "wp_readme": ("Identificación del paquete instalado", "Retirada de archivos informativos"),
    "xmlrpc": ("Interfaz pública adicional", "Sin cambio específico en XML-RPC"),
    "wp_cron": ("Consumo de recursos por peticiones repetidas", "Sin cambio específico en WP-Cron"),
}
for kind in sorted(set(prior) | set(later)):
    risk, action = measures.get(kind, ("Revisar el indicador en su contexto", "Ver las medidas documentadas en la práctica"))
    lines.append("| " + " | ".join(map(cell, [kind, "Detectado" if kind in prior else "Sin detectar",
                                               risk, action, "Detectado" if kind in later else "Sin detectar"])) + " |")
for label, scan, control in [("Antes", before, a), ("Después", after, b)]:
    lines += ["", "## " + label + " del refuerzo", "",
              f"Objetivo: {scan['target_url']}. Versión del núcleo detectada: {version(scan)}.", ""]
    if not control["token_configurado"]:
        lines.append("Esta pasada se ejecutó sin token de WPScan. La consulta de vulnerabilidades conocidas a la API quedó sin cobertura.")
    api = scan.get("vuln_api") or {}
    lines.append("Estado comunicado por la API: " + cell(api.get("error") or ("disponible" if api and api.get("success") else "sin cobertura confirmada")) + ".")
    for item in scan.get("interesting_findings") or []:
        lines.append("- " + cell(item.get("to_s") or item.get("type") or "Hallazgo") + " (" + cell(item.get("url", "")) + ").")
    components = [("Núcleo", scan.get("version")), ("Tema activo", scan.get("main_theme"))]
    components += list((scan.get("plugins") or {}).items())
    for name, data in components:
        for vuln in (data or {}).get("vulnerabilities") or []:
            lines.append("- " + cell(name) + " — " + cell(vuln.get("title", "Aviso de seguridad")) + ".")
lines += ["", "La ausencia de un aviso en una pasada pasiva no acredita que el componente esté libre de vulnerabilidades. "
          "El límite de acceso de la tabla procede de la configuración activa del plugin. "
          "Los JSON conservan la salida original del escáner.", ""]
(root / "informe.md").write_text("\n".join(lines), encoding="utf-8")
