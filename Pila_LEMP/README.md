# WordPress sobre LEMP en Debian 12

Roberto Muñoz · Administración de Sistemas Informáticos en Red

## Índice

1. [Objetivo de la práctica](#objetivo-de-la-práctica)
2. [Infraestructura](#infraestructura)
3. [Qué hace Vagrant al arrancar](#qué-hace-vagrant-al-arrancar)
4. [El sitio y las cuentas](#el-sitio-y-las-cuentas)
5. [Verificación y auditoría](#verificación-y-auditoría)
6. [Problemas encontrados y soluciones](#problemas-encontrados-y-soluciones)
7. [Demostración](#demostración)
8. [Bibliografía y uso de IA](#bibliografía-y-uso-de-ia)

## Objetivo de la práctica

En la pila LEMP que vimos en clase, Nginx, PHP y la base de datos trabajan en la misma máquina. Partí de ese montaje y automaticé lo que hacía falta para dejar WordPress instalado en Debian 12. La condición era que, después de `vagrant up`, pudiera abrir la web ya preparada desde Windows sin pasar por el instalador de WordPress.

Dejé una página con una imagen y dos entradas con sus propios enlaces. Con eso tenía contenido para probar el sitio, y con las distintas cuentas podía comprobar qué podía hacer cada usuario desde el panel.

## Infraestructura

| Componente | Configuración | Función |
|---|---|---|
| Anfitrión | Windows, Vagrant y VirtualBox | Inicia la VM y accede al sitio desde el navegador. |
| Invitado | `debian/bookworm64`, nombre `lempRoberto`, 2 CPU virtuales, 3 GiB de RAM | Aloja toda la pila y ejecuta la auditoría. |
| Red | NAT. El 8080 de Windows va al 80 de Debian y el 8443 al 443. | Los dos puertos de Windows están ligados a `127.0.0.1`. |
| Nginx | HTTP redirigido, TLS con HTTP/2 | Sirve archivos estáticos y envía los scripts PHP a PHP-FPM a través del socket Unix. |
| PHP-FPM | PHP 8.2, usuario de servicio `www-data` | Ejecuta WordPress y escribe los adjuntos en `wp-content/uploads`. |
| MariaDB | `127.0.0.1:3306`, esquema `wordpress`, usuario `wp_local@localhost` | WordPress accede por socket local. Los permisos del usuario quedan limitados a su esquema. |

Al abrir `https://localhost:8443/` en Windows, VirtualBox reenvía la petición al 443 de Debian. Si hago esa comprobación desde Debian, `localhost` ya apunta a la propia máquina virtual, así que Nginx escucha también en `127.0.0.1:8443` dentro de la VM. De esta forma puedo usar la dirección de WordPress tanto en el navegador de Windows como en las pruebas internas.

La página *El laboratorio* me sirve para distinguir qué hace cada servicio. Nginx puede entregar una imagen directamente desde el disco. Para cargar una entrada pasa el PHP al socket de PHP-FPM, y WordPress recupera el texto desde MariaDB. La imagen se guarda en `wp-content/uploads`, no en la base de datos. Todo esto está dentro de la misma máquina: si apago Debian, ni la portada ni la base quedan disponibles.

## Qué hace Vagrant al arrancar

Hice el primer arranque desde la carpeta del Vagrantfile, con Internet para las descargas y los puertos 8080 y 8443 libres. Al terminar pude abrir la portada en [https://localhost:8443/](https://localhost:8443/) y entrar al [panel](https://localhost:8443/wp-admin/). Ambos usan el mismo certificado autofirmado; guardé una copia pública con las evidencias.

Las cinco claves se generan la primera vez a partir de las marcas `GENERAR` que hay en `.env.ejemplo`. Si repito el arranque, las cuentas conservan sus contraseñas porque Vagrant lee el `.env` que ya existe. Ese fichero contiene también `DB_PASSWORD` y el campo opcional `WPSCAN_API_TOKEN`, por eso no lo subo junto al resto de la práctica. También se quedan fuera `.vagrant/` y las claves privadas.

### Los archivos y los servicios dentro de Debian

Vagrant envía los scripts por SSH a `/opt/lemp`. Como no monta la carpeta de Windows, la ejecución no depende de una carpeta compartida. common.sh lee los valores y prepara WP-CLI para `wpdeploy`. Después, lemp.sh instala Nginx, PHP-FPM con sus extensiones, MariaDB y Docker para la auditoría. MariaDB queda escuchando en `127.0.0.1:3306` y el usuario de WordPress solo tiene permisos sobre la base `wordpress`.

El certificado se prepara con https.sh. Incluye nombres alternativos (SAN) para `localhost`, `127.0.0.1` y `::1`; si sigue siendo válido, el script lo reutiliza. Nginx comprueba su configuración antes de recargarla.

La redirección quedó en site.conf: Nginx manda las peticiones HTTP al 8443. Usa `$request_uri` para conservar la ruta y los parámetros, de modo que un enlace a una entrada llega a esa misma entrada después del cambio de puerto. Por HTTPS, Nginx negocia HTTP/2.

## El sitio y las cuentas

Para la demostración me interesaba ver qué cambia al entrar con otra cuenta. Con `cantera` puedo redactar y enviar a revisión, pero para publicar una entrada del equipo uso `redaccion`. Dejé Classic Editor para que esa parte se vea con el editor clásico. GeneratePress es el tema del sitio; con Regenerate Thumbnails se pueden rehacer las miniaturas y Limit Login Attempts Reloaded queda para el control de acceso.

La instalación se hace por WP-CLI en wordpress.sh. Ahí están el idioma español, la zona `Europe/Madrid` y los enlaces con el nombre de la entrada. Si Vagrant vuelve a aprovisionar, se mantienen las cuentas y las entradas que ya existen.

| Cuenta inicial | Rol | Campo de la clave | Uso en la práctica |
|---|---|---|---|
| `roberto` | Administrador | `ADMIN_PASSWORD` | Configura el sitio, supervisa plugins y sube medios. |
| `redaccion` | Editor | `EDITOR_PASSWORD` | Revisa y publica entradas del equipo. |
| `cronista` | Autor | `AUTHOR_PASSWORD` | Redacta y publica sus propias entradas. |
| `cantera` | Colaborador | `CONTRIB_PASSWORD` | Redacta y envía a revisión. |

Para la prueba de subida había que dejar sitio para el archivo y para los demás campos del formulario. Ese fue el motivo de separar los límites: PHP admite un archivo de 64 MiB y la petición completa puede llegar a 72 MiB tanto en PHP como en Nginx. Los ajustes están en lemp.sh y site.conf. En PHP quedaron así:

~~~ini
upload_max_filesize = 64M
post_max_size = 72M
memory_limit = 256M
~~~

### Auditoría, refuerzo y verificación

Uno de los cambios se ve sin interpretar ningún resultado del escáner: `/readme.html` era accesible y, después de quitarlo, la misma petición devolvió 404. Para tener con qué comparar, audit.sh guardó una pasada de WPScan antes del refuerzo y otra al terminar, con la misma imagen del escáner. Los datos que se podían comprobar por separado, como las cabeceras, el HTML y los ajustes del panel, los recogió controls.py.

En harden.sh quedaron la retirada de los archivos informativos, la ocultación de la versión de Nginx, los filtros de version.php y el bloqueo del editor del panel. Fijé cuatro intentos de acceso antes de un bloqueo de 1200 segundos. El código pertenece a `wpdeploy` y `www-data` escribe en las subidas. Los permisos que se comprueban son 755 en carpetas, 644 en archivos y 640 en `wp-config.php`.

Al final del aprovisionamiento hay dos comprobaciones distintas:

- Con verify.sh revisé servicios, redirección, HTTP/2, roles y permisos.
- Para la imagen, media_test.py volvió a descargar por HTTPS lo que acababa de subir. Comparó las dos huellas SHA-256 y luego retiró ese adjunto de prueba.

El informe que se puede leer desde Windows lo prepara report.py con las mediciones que Vagrant copia a la carpeta de auditoría.

## Verificación y auditoría

En el registro de Chrome, una petición por el 8080 mantuvo `?origen=verificacion` al saltar al 8443. La página *El laboratorio* y su imagen se pidieron por HTTPS y figuran como `h2`. El panel sin sesión redirigió al formulario de acceso.

![Portada de WordPress capturada en Chrome desde Windows](auditoria/navegador/portada.png)

| Qué encontré | Por qué lo cambié | Qué apliqué | Qué salió después |
| --- | --- | --- | --- |
| La cabecera decía `nginx/1.22.1` | Mostraba la versión del servidor | `server_tokens off` | La respuesta solo indica `nginx` |
| El HTML exponía la versión y WPScan detectaba WordPress 7.1 | Daba pistas sobre qué versión estaba instalada | Filtros para quitar esos indicadores | El generador ya no apareció en el HTML y WPScan dejó de identificar la versión |
| `/readme.html` y `/license.txt` respondían con 200 | Dejaban a la vista información sobre la instalación | Retiré los dos archivos públicos | Los dos devolvieron 404 |
| Se podían editar archivos desde el panel | Una cuenta comprometida podía modificar el código | `DISALLOW_FILE_EDIT` | El editor quedó desactivado |
| No había límite de intentos activo | Se podían repetir intentos de acceso | Limit Login Attempts Reloaded | El ajuste activo quedó en 4 intentos y 1200 s de bloqueo |

Las dos pasadas se hicieron sin token. La tabla recoge qué cambió en las respuestas y qué detectó WPScan, pero la consulta de vulnerabilidades conocidas a su API quedó fuera de esta prueba.

En la subida automática probé el archivo de 64 MiB y luego lo descargué para compararlo con el original. WordPress respondió con 201 y los dos archivos coincidieron. Dejé un límite algo mayor para la petición completa porque, junto al PNG, también viajan los datos del formulario. Los tamaños exactos se pueden consultar en `auditoria/subida.json`.

En la prueba de reaprovisionamiento no cambiaron los identificadores, las credenciales ni la primera auditoría. La salida de servicios y puertos también quedó guardada.

## Problemas encontrados y soluciones

El primer intento se paró en Windows: `VBoxManage list hostonlyifs` devolvió `E_ACCESSDENIED (0x80070005)` antes de que se creara la VM. Las capturas son de una ejecución posterior que sí arrancó. Los scripts se transfieren por SSH y el Vagrantfile convierte CRLF a LF antes de ejecutarlos. Con eso, el aprovisionamiento no depende de Guest Additions ni de carpetas compartidas y Bash recibe finales de línea de Linux.

## Demostración

En el [guion de grabación](demo/guion.md) están los comandos de las diez comprobaciones. La [imagen para la subida en directo](demo/prueba-subida.png) ocupa 2445448 bytes y es la que usé para mostrar en el navegador que se pueden subir archivos de más de 2 MB. La prueba automática de 64 MiB queda documentada aparte. [Vídeo de la práctica: instalación de CMS en pila LEMP (7:49)](https://youtu.be/8WgPmeH_e1k).

## Bibliografía y uso de IA

- Puertos reenviados y dirección de enlace del anfitrión. [HashiCorp, Forwarded Ports](https://developer.hashicorp.com/vagrant/docs/networking/forwarded_ports)
- Instalación del núcleo y creación de usuarios con WP-CLI. [WordPress, wp core install](https://developer.wordpress.org/cli/commands/core/install/) · [WordPress, wp user create](https://developer.wordpress.org/cli/commands/user/create/)
- HTTP/2 sobre TLS y negociación ALPN. [Nginx, ngx_http_v2_module](https://nginx.org/en/docs/http/ngx_http_v2_module.html)
- Tamaño de peticiones y archivos recibidos. [PHP, directivas de php.ini](https://www.php.net/manual/en/ini.core.php)
- Alcance del escáner y distribución de la herramienta. [WPScan CLI](https://wpscan.com/wordpress-cli-scanner/) · [Dockerfile oficial](https://github.com/wpscanteam/wpscan/blob/master/Dockerfile)
- Recursos del centro: [Pila LEMP](https://informatica.iesalbarregas.com/mod/resource/view.php?id=14437) y [Vagrant](https://informatica.iesalbarregas.com/mod/resource/view.php?id=13493). Apuntes citados en el borrador: *LEMP Stack*, *WordpressTresnivele*, *Personalizacion Wordpress* y *balanceador-galera-haproxy*. Los PDF no se incluyen en esta carpeta.

### Declaración de uso de IA

ChatGPT (11–13 de diciembre de 2026): borrador del Vagrantfile, ayuda con los scripts y revisión del README.
