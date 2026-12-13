"""Verifica una subida real como administrador y elimina solo su adjunto de prueba."""
import hashlib
import http.cookiejar
import json
import os
import re
import ssl
import struct
import uuid
import zlib
from urllib import parse, request

def image_bytes():
    # PNG RGB sin compresión. Sus 1024 × 768 píxeles superan los 2 MiB.
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    width, height = 1024, 768
    pixels = bytearray()
    for y in range(height):
        pixels.append(0)
        for x in range(width):
            grid = x % 128 < 2 or y % 128 < 2
            pixels.extend((53, 182, 170) if grid else (17 + x // 32, 34 + y // 12, 72 + x // 16))
    header = struct.pack(">2I5B", width, height, 8, 2, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(pixels, 0)) + chunk(b"IEND", b"")

def check_upload():
    url = os.environ["URL"]
    ctx = ssl.create_default_context(cafile=os.environ["CERT"])
    client = request.build_opener(request.HTTPSHandler(context=ctx),
                                  request.HTTPCookieProcessor(http.cookiejar.CookieJar()))
    client.open(url + "/wp-login.php", timeout=30).close()
    form = parse.urlencode({"log": os.environ["ADMIN_USER"], "pwd": os.environ["ADMIN_PASSWORD"],
                            "wp-submit": "Acceder", "redirect_to": url + "/wp-admin/", "testcookie": "1"}).encode()
    client.open(url + "/wp-login.php", data=form, timeout=30).close()
    nonce = client.open(url + "/wp-admin/admin-ajax.php?action=rest-nonce", timeout=30).read().decode().strip()
    if not re.fullmatch(r"[a-zA-Z0-9]{10}", nonce):
        raise RuntimeError("No se obtuvo el nonce de la sesión de prueba.")
    sample = image_bytes()
    # Un bloque auxiliar privado da al PNG un tamaño exacto de 64 MiB sin cambiar los píxeles.
    padding = bytes(64 * 1024**2 - len(sample) - 12)
    kind = b"paDd"
    checksum = zlib.crc32(padding, zlib.crc32(kind))
    payload = sample[:-12] + struct.pack(">I", len(padding)) + kind + padding + struct.pack(">I", checksum) + sample[-12:]
    del padding
    name = "prueba-lemp-" + uuid.uuid4().hex + ".png"
    boundary = uuid.uuid4().hex
    prefix = (f'--{boundary}\r\nContent-Disposition: form-data; name="file"; filename="{name}"\r\n'
              'Content-Type: image/png\r\n\r\n').encode()
    form = prefix + payload + f"\r\n--{boundary}--\r\n".encode()
    headers = {"Content-Type": "multipart/form-data; boundary=" + boundary, "X-WP-Nonce": nonce}
    endpoint = url + "/wp-json/wp/v2/media"
    upload = request.Request(endpoint, data=form, headers=headers, method="POST")
    with client.open(upload, timeout=180) as response:
        assert response.status == 201
        attachment = json.load(response)
    item_url = endpoint + "/" + str(int(attachment["id"]))
    try:
        assert attachment["mime_type"] == "image/png"
        source = attachment["source_url"]
        assert source.startswith(url + "/wp-content/uploads/"), source
        received = client.open(source, timeout=30).read()
        assert len(received) > 2 * 1024 * 1024 and hashlib.sha256(received).digest() == hashlib.sha256(payload).digest()
        return {"bytes_archivo": len(received), "bytes_peticion": len(form), "estado_http": 201,
                "mime": attachment["mime_type"], "sha256": hashlib.sha256(received).hexdigest(),
                "descarga_https_identica": True, "adjunto_de_prueba_eliminado": True}
    finally:
        delete = request.Request(item_url + "?force=true", method="DELETE", headers={"X-WP-Nonce": nonce})
        with client.open(delete, timeout=30) as response:
            assert json.load(response)["deleted"] is True

if __name__ == "__main__":
    print(json.dumps(check_upload(), ensure_ascii=False, indent=2))
