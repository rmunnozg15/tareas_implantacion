# Auditoría de WordPress

Primera toma (UTC): 2026-12-11T18:47:40.952086+00:00. Segunda toma (UTC): 2026-12-11T18:50:00.087114+00:00.

## Mediciones directas de HTTP y del servidor

| Hallazgo | Antes | Riesgo | Medida aplicada | Resultado después |
|---|---|---|---|---|
| Cabecera Server | nginx/1.22.1 | Identificación de la versión de Nginx | server_tokens off | nginx |
| Generador del HTML | WordPress 7.1 | Divulgación de la versión del CMS | Filtro en el plugin obligatorio | Ausente |
| GET /readme.html | 200 | Información pública de la distribución | Retirada del fichero | 404 |
| GET /license.txt | 200 | Identificación de la distribución | Retirada de la copia pública | 404 |
| Bloqueo del editor | No | Cambios de código desde una cuenta comprometida | DISALLOW_FILE_EDIT | Sí |
| Política de acceso | Plugin inactivo | Intentos reiterados de inicio de sesión | Limit Login Attempts Reloaded | 4 intentos / 1200 s |

## Comparación de WPScan

| Hallazgo | Antes | Riesgo | Medida aplicada | Resultado después |
|---|---|---|---|---|
| Versión de WordPress | 7.1 | Identificación del núcleo | Retirada de señales públicas | Sin identificar |
| headers | Detectado | Divulgación de software | Ocultación de la versión de Nginx | Detectado |

## Antes del refuerzo

Objetivo: https://localhost:8443/. Versión del núcleo detectada: 7.1.

Esta pasada se ejecutó sin token de WPScan. La consulta de vulnerabilidades conocidas a la API quedó sin cobertura.
Estado comunicado por la API: No WPScan API Token given, as a result vulnerability data has not been output. You can get a free API token with 25 daily requests by registering at https://wpscan.com/register.
- Headers (https://localhost:8443/).

## Después del refuerzo

Objetivo: https://localhost:8443/. Versión del núcleo detectada: Sin identificar.

Esta pasada se ejecutó sin token de WPScan. La consulta de vulnerabilidades conocidas a la API quedó sin cobertura.
Estado comunicado por la API: No WPScan API Token given, as a result vulnerability data has not been output. You can get a free API token with 25 daily requests by registering at https://wpscan.com/register.
- Headers (https://localhost:8443/).

La ausencia de un aviso en una pasada pasiva no acredita que el componente esté libre de vulnerabilidades. El límite de acceso de la tabla procede de la configuración activa del plugin. Los JSON conservan la salida original del escáner.
