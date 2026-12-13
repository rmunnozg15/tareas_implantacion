# WordPress en alta disponibilidad con Vagrant

## Índice

1. [Infraestructura](#infraestructura)
2. [Despliegue](#despliegue)
3. [Cómo quedó montada cada capa](#cómo-quedó-montada-cada-capa)
4. [Pruebas y resultados](#pruebas-y-resultados)
5. [Volver a arrancar Galera](#volver-a-arrancar-galera)
6. [Problemas y límites](#problemas-y-límites)
7. [Bibliografía y uso de IA](#bibliografía-y-uso-de-ia)

## Infraestructura

Partí de la pila LEMP de la práctica anterior, con la diferencia de que esta vez repartí los servicios en ocho máquinas Debian 12. Al abrir una entrada, el balanceador puede enviar la petición a cualquiera de los dos frontales. Ambos usan los mismos archivos en NFS y, si WordPress necesita consultar la base de datos, pasa por HAProxy.

~~~text
Windows (8081) → balanceador Nginx → frontal 1 o frontal 2
Los dos frontales → servidor NFS (archivos) y PHP-FPM (peticiones PHP)
WordPress → HAProxy (3306) → tres nodos Galera
~~~

Para replicar los datos entre sí, los nodos usan el 4567 por TCP y UDP y el 4444 y el 4568 por TCP.

| Capa | Máquina | IP interna | Servicio |
| --- | --- | --- | --- |
| 1 | balanceadorRoberto | 10.44.0.10 | Nginx, HTTP 80 |
| 2 | serverweb1Roberto | 10.44.0.21 | Nginx, HTTP 80 |
| 2 | serverweb2Roberto | 10.44.0.22 | Nginx, HTTP 80 |
| 2 | serverNFSRoberto | 10.44.0.23 | NFSv4, 2049; PHP-FPM, 9000 |
| 3 | proxyBBDDRoberto | 10.44.0.30 | HAProxy, SQL 3306 |
| 4 | serverdatosRoberto | 10.44.0.41 | MariaDB Galera |
| 4 | serverdatos2Roberto | 10.44.0.42 | MariaDB Galera |
| 4 | serverdatos3Roberto | 10.44.0.43 | MariaDB Galera |

Desde Windows, la web se abre por el 8081 del balanceador. Es el único puerto de la aplicación que se ha mapeado y queda limitado a `127.0.0.1`. Los puertos del 2281 al 2288 son los que usa Vagrant para entrar por SSH, también desde el propio Windows.

Los servicios hablan entre ellos por `10.44.0.0/24`, una red interna de VirtualBox a la que Windows no tiene acceso directo. Cada máquina tiene, además, una interfaz NAT para descargar paquetes. No utilicé adaptadores en puente ni *host-only*.

## Despliegue

Para entender el arranque seguí las dependencias desde WordPress. El instalador solo puede crear las tablas si HAProxy ya tiene acceso a Galera. Los frontales, por su parte, no tienen una copia de WordPress: esperan a que el servidor NFS les pueda compartir la carpeta. Por eso el primer `vagrant up`, con la caja `debian/bookworm64`, prepara la base y el almacenamiento antes de arrancar los frontales y abrir el acceso por el balanceador web.

En el [Vagrantfile](Vagrantfile) repartí 5632 MB: 1024 MB por nodo Galera y 512 MB por cada una de las otras cinco máquinas, sin contar lo que usa VirtualBox. Si el equipo va justo, el ajuste `DB_RAM=768` reduce la memoria de los nodos.

La carpeta de Windows no se monta dentro de las máquinas. En el primer arranque, las dos contraseñas salen de la plantilla `.env.ejemplo`: Vagrant las genera y las guarda en `.env`. Dejo fuera del repositorio ese fichero y `.vagrant/`. Desde Windows entro en [http://localhost:8081/](http://localhost:8081/) y la cuenta inicial de administración es `roberto`.

## Cómo quedó montada cada capa

### Los datos y su punto de acceso

Al desplegar las máquinas, [galera.sh](provision/galera.sh) instala MariaDB, Galera y rsync. Solo el primer nodo arranca el clúster por su cuenta. Los otros dos se unen al que ya está en marcha; la base de WordPress se crea desde el tercero, cuando el estado de Galera ya confirma que están los tres sincronizados.

Para conectar WordPress hay dos controles. MariaDB autoriza su cuenta desde `10.44.0.30`, que es HAProxy. El cortafuegos de los nodos solo acepta conexiones a SQL desde esa misma dirección y limita los puertos de réplica a los tres nodos.

Un nodo puede tener abierto el puerto SQL y todavía no estar preparado para responder a WordPress, por ejemplo, mientras se sincroniza al volver a arrancar. Por eso en [haproxy.sh](provision/haproxy.sh) dejé dos cosas separadas. Las conexiones de WordPress se reparten por turnos entre los nodos disponibles. Llegan al `10.44.0.30:3306`, un puerto al que solo puede entrar el NFS. Para decidir cuáles entran en ese reparto, HAProxy consulta el 9200 de cada uno: recibe 200 si el nodo está en el grupo `Primary`, está `Synced` y tiene `wsrep_ready=ON`. Si le falta alguna de esas condiciones, recibe 503 y deja ese nodo fuera.

~~~haproxy
balance roundrobin
option httpchk GET /estado
http-check expect status 200
server db1 10.44.0.41:3306 check port 9200
~~~

### Una instalación compartida por dos frontales

La instalación de WordPress está en `/var/www/wordpress` y se hizo con WP-CLI desde [nfs.sh](provision/nfs.sh). Lo que aparece en el navegador es *WordPress de Roberto Muñoz*, con el tema GeneratePress y la entrada *Del balanceador a Galera*. En `WP_HOME` y `WP_SITEURL` queda la dirección del balanceador web; para consultar la base, WordPress usa en cambio la dirección de HAProxy.

La prueba de la imagen me sirve para explicar el montaje. [web.sh](provision/web.sh) deja la misma ruta en `/etc/fstab` de los dos frontales; por eso los dos encuentran el PNG en el mismo sitio. El NFS solo exporta la carpeta a esas dos IP y lo hace en modo lectura. También dejé `root_squash` para que una cuenta `root` de un frontal no mantenga esos privilegios al acceder a la carpeta compartida.

La subida la escribe PHP-FPM en el propio NFS con el usuario `www-data`. Los dos Nginx se limitan a enviarle las peticiones de PHP por el 9000. PHP-FPM solo acepta conexiones de esos dos frontales y tiene `cgi.fix_pathinfo` desactivado; la regla `try_files` en Nginx permite abrir las entradas con su enlace permanente.

### Qué frontal atiende cada petición

Desde el navegador se ve siempre la misma dirección, aunque responda una máquina distinta. Para saber cuál atendió una petición miro `X-Servidor`, que añade el frontal, o el campo `backend` del log del balanceador. En [balanceador.sh](provision/balanceador.sh) queda el reparto entre los dos y la espera antes de volver a enviarle peticiones a un frontal que ha fallado.

También quería distinguir en el log una petición del visitante de una que viniera del propio balanceador. Por eso el balanceador sustituye `X-Forwarded-For` por la IP desde la que le llegó la conexión y los frontales usan ese valor al registrar la petición. Al entrar desde Windows por el puerto reenviado, esa IP puede ser la de la puerta de enlace NAT de VirtualBox.

Dejé en [comun.sh](provision/comun.sh) la instalación de paquetes y las reglas de cortafuegos para no repetirlas en cada papel. Si vuelvo a aprovisionar las máquinas, se reutilizan la base, la configuración, el montaje y la entrada original.

## Pruebas y resultados

La primera comprobación de la web fue subir un PNG desde WordPress y abrirlo desde cada frontal. En ambos casos descargué el mismo archivo. Después apagué el frontal 1. La portada siguió abriendo y en `X-Servidor` solo aparecía el nombre del segundo hasta que el primero volvió a estar disponible.

La prueba que más me interesaba en Galera era ver si podía guardar algo mientras faltaba un nodo. Con el tercero apagado publiqué una entrada y, cuando volvió a marcar `Synced`, la encontré también en su base de datos. Durante la caída, HAProxy solo repartió entre los dos nodos activos.

Para la conexión SQL desde el NFS hice dos intentos:

- Por HAProxy, WordPress sí tenía acceso.
- Al apuntar directamente a un nodo MariaDB, la conexión fue rechazada.

En el [registro de resultados](demo/resultados.md) están los 56 pings, los montajes NFS y el log con la IP del visitante. El [comprobador](demo/Comprobar.ps1) solo apaga máquinas con `-ConFallos`. El [guion de las doce demostraciones](demo/guion.md) deja el orden y los comandos para la grabación. [Vídeo de la práctica: WordPress en alta disponibilidad (8:57)](https://youtu.be/uf7BggmSVgQ).

## Volver a arrancar Galera

Para comprobar la recuperación paré los tres servicios MariaDB en orden, dejando las máquinas encendidas. Miré `grastate.dat` en el último nodo: marcaba `safe_to_bootstrap: 1`, que es lo que esperaba tras ese apagado ordenado. Arranqué el grupo desde ese nodo; una vez que los otros dos volvieron a sincronizarse, la portada respondió otra vez desde ambos frontales.

Si voy a apagar todas las máquinas, paro primero el balanceador web, luego los frontales, el NFS y HAProxy. Así evito que lleguen más escrituras. Después apago los nodos de datos uno a uno: 3, 2 y 1. Al encenderlos de nuevo, me interesa el que quedó para el final, `serverdatosRoberto`. Arranco solo ese nodo, sin volver a aprovisionarlo, y compruebo si es seguro iniciar Galera desde él:

~~~powershell
vagrant up serverdatosRoberto --no-provision
vagrant ssh serverdatosRoberto -c "sudo cat /var/lib/mysql/grastate.dat"
~~~

Antes de iniciar Galera desde `serverdatosRoberto`, miro que el fichero marque `safe_to_bootstrap: 1` y compruebo que no haya otro componente primario. Solo entonces inicio Galera en ese nodo y arranco los otros dos:

~~~powershell
vagrant ssh serverdatosRoberto -c "sudo systemctl stop mariadb && sudo galera_new_cluster"
vagrant up serverdatos2Roberto --no-provision
vagrant up serverdatos3Roberto --no-provision
~~~

El resto de las máquinas puede arrancar con `vagrant up --no-provision` cuando vuelvan a verse tres nodos en `Primary` y `Synced`. Si el corte fue brusco y todos los nodos marcan 0, no se elige uno al azar: con MariaDB detenido y sin otro primario, `galera_recovery` permite comparar el `seqno` del mismo UUID. La recuperación parte del nodo más avanzado de la historia correcta, según el procedimiento de MariaDB enlazado en la bibliografía.

## Problemas y límites

La subida de una imagen me obligó a revisar quién era dueño de la carpeta de medios. Al importar un archivo desde la consola, la carpeta del mes había quedado a nombre de `root`. Cambié el propietario a `www-data`, volví a probar la subida desde el navegador y ajusté el comprobador para que también importe con ese usuario.

Durante el primer aprovisionamiento, WP-CLI mostraba contraseñas aunque se las pasara por la entrada estándar. Silencié esa salida y renové las dos claves de la prueba.

De los apuntes de NFS no necesité la parte de escritura desde los frontales: quien guarda las subidas es PHP-FPM en el propio NFS. Tampoco añadí Keepalived. El ejemplo de HAProxy parte de dos proxies y afinidad por IP, mientras que aquí hay uno y me interesa ver cómo `roundrobin` va enviando las conexiones a los tres nodos.

Si apago el NFS, los frontales se quedan sin la carpeta compartida y sin PHP-FPM. HAProxy y el balanceador web tampoco tienen otra máquina que los sustituya. El montaje se probó en local.

## Bibliografía y uso de IA

- **LEMP Stack.pdf**, pp. 6 a 10. PHP-FPM por TCP desde otra máquina, almacenamiento compartido y `cgi.fix_pathinfo`.
- **WordpressTresnivele.pdf**, pp. 3, 5 a 8 y 10 a 12. Separación de capas, NFS, montaje persistente y URL pública detrás de un proxy. Se adaptan los ejemplos de Apache/AWS a Nginx y VirtualBox. El puerto local de esta práctica usa HTTP, por lo que no se fuerza HTTPS en WordPress.
- **balanceador-galera-haproxy.pdf**, pp. 1 a 3. Balanceo TCP, verificación de nodos y prueba con `wsrep_node_name`. Se adapta la comprobación a Galera y no se añade Keepalived.
- **Personalizacion Wordpress.pdf**, pp. 1 a 2. Elección e instalación de un tema distinto al predeterminado.
- [Red interna de VirtualBox con Vagrant](https://developer.hashicorp.com/vagrant/docs/providers/virtualbox/networking).
- [Recuperación de un componente primario de Galera](https://mariadb.com/docs/galera-cluster/high-availability/recovering-a-primary-component/).
- [Comprobaciones de estado de HAProxy](https://www.haproxy.com/documentation/haproxy-configuration-tutorials/reliability/health-checks/).
- ChatGPT (13 de diciembre de 2026): borrador del Vagrantfile, ayuda con los scripts y revisión del README.
