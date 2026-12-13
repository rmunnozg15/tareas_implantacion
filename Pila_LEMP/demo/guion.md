# Pila LEMP: guion para grabar en Zen

**Un solo vídeo, máximo 10 minutos.** Con la máquina ya encendida, empieza directamente en el paso 1. El guion dura unos **9 min 15 s**.

## Antes de grabar

- Abre PowerShell en `C:\Users\rmgro\Desktop\Pila_LEMP`.
- En la **ventana normal de Zen**, entra en `https://localhost:8443/wp-admin/` como **`roberto`** (administrador). Abre una **ventana privada** con **Ctrl + Mayús + P** y entra en el mismo panel como **`cantera`** (colaborador).
- Usa las **contraseñas actuales** y deja las dos sesiones iniciadas. No muestres el `.env`, el chat ni las contraseñas durante la grabación. Si Zen te avisa por el certificado autofirmado, compruébalo con `auditoria/localhost.crt` antes de aceptar la excepción local.
- Deja a mano `auditoria/antes.json`, `auditoria/despues.json`, `auditoria/informe.md` y `demo/prueba-subida.png`.

### 1. Estado y nombre de la máquina · 0:00
En PowerShell:

```powershell
vagrant status
vagrant ssh
hostname
```

**Muestra:** `running` y `lempRoberto`. Quédate en la sesión SSH.

### 2. Servicios y puertos · 0:45
Dentro de Debian:

```bash
systemctl --no-pager --lines=1 status nginx php8.2-fpm mariadb
sudo ss -tlnp
```

**Muestra:** Nginx, PHP-FPM y MariaDB en `active (running)`, y MariaDB escuchando solo en `127.0.0.1:3306`.

### 3. Redirección a HTTPS · 1:35
En Zen, escribe `http://localhost:8080/una-peticion-web/?origen=video`. **Muestra** que la dirección pasa a `https://localhost:8443/una-peticion-web/?origen=video`: conserva la ruta y el parámetro.

### 4. Certificado y HTTP/2 en Zen · 2:10
1. Pulsa **Ctrl + [** y ve a **Seguridad → Ver certificado**. Si no funciona, pulsa el icono a la izquierda de la URL y sigue **Conexión → Más información del sitio → Ver certificado**.
2. **Muestra** el emisor, las fechas y **Nombre alternativo del sujeto (SAN) → DNS: `localhost`**.
3. Vuelve a la web, abre **F12 → Red**, haz clic derecho en los encabezados, activa **Protocolo** y recarga. **Muestra** `h2` o `HTTP/2` en la fila de la página principal.

### 5. WordPress personalizado y foto nueva · 3:05
Abre `https://localhost:8443/` y pulsa **El laboratorio** en el menú superior. La dirección correcta es **[`https://localhost:8443/el-laboratorio/`](https://localhost:8443/el-laboratorio/)**. No escribas `/laboratorio`: esa ruta da 404.

**Muestra:** el título con tu nombre y **la foto nueva** en la página. Si todavía aparece la cuadrícula antigua, pulsa **Ctrl + F5** en la dirección correcta.

### 6. Usuarios y plugins · 3:45
Vuelve a la terminal SSH:

```bash
sudo -Hu wpdeploy -- wp --path=/var/www/wordpress user list --fields=user_login,roles
sudo -Hu wpdeploy -- wp --path=/var/www/wordpress plugin list --fields=name,status,version
exit
```

**Muestra:** los cuatro roles y los plugins activos. Con `exit` vuelves a PowerShell.

### 7. El colaborador envía una entrada a revisión · 4:35
En la **ventana privada**, donde ya está `cantera`, abre **Entradas → Añadir nueva**. Escribe **Prueba del colaborador** y una frase. Pulsa **Enviar a revisión**. Si primero aparece **Publicar**, pulsa una vez para abrir el panel de confirmación y elige **Enviar a revisión**.

**Muestra:** que la entrada queda **Pendiente**. No la publiques luego como administrador.

### 8. El administrador comprueba el refuerzo · 5:55
En la **ventana normal**, donde ya está `roberto`, abre **Apariencia** y **Plugins**. **Muestra** que no aparecen el **Editor de archivos de temas** ni el **Editor de archivos de plugins**. No tienes que cambiar ningún ajuste.

Abre otra pestaña, activa **F12 → Red** y visita `https://localhost:8443/readme.html`. **Muestra** el **404** de esa petición.

### 9. WPScan antes y después · 7:05
En PowerShell, compara los dos resultados guardados:

```powershell
foreach ($fase in 'antes','despues') {
    $scan = Get-Content -Raw -Encoding UTF8 ".\auditoria\$fase.json" | ConvertFrom-Json
    [pscustomobject]@{
        Fase = $fase
        VersionWP = $scan.version.number
        Hallazgos = @($scan.interesting_findings).Count
    }
}
```

**Muestra:** que WPScan identificó la versión de WordPress antes del refuerzo y no en la segunda pasada. Enseña la tabla de `auditoria/informe.md`: no detectar la versión no significa que no haya vulnerabilidades. No vuelvas a lanzar el escaneo.

### 10. Subida de más de 2 MB · 8:10
1. En el Explorador de Windows, abre **Propiedades** de `demo\prueba-subida.png` y **muestra los 2.445.448 bytes** del archivo original.
2. En la sesión de `roberto`, abre **Medios → Añadir nuevo** y sube ese PNG, aunque ya se vea la misma foto en *El laboratorio*. **Este paso demuestra la subida en directo**.
3. Abre la imagen recién subida desde Medios y muestra que carga por **HTTPS**. WordPress puede mostrar una copia reducida; el peso que cuenta en esta prueba es el del archivo original que enseñaste antes.

Si grabas sin voz, deja dos o tres segundos quietos los resultados. Si añades voz después, cuenta qué demuestra cada prueba sin leer los comandos.
