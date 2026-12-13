# Guion del screencast (máximo 10 minutos)

Preparo las ocho máquinas, una imagen PNG o JPEG y una sesión de administrador abierta en [WordPress](http://localhost:8081/wp-admin/) antes de grabar. Dejo preparadas dos entradas distintas como borrador para publicarlas en directo. No muestro las contraseñas ni el fichero .env. Practico primero cuánto tardan el apagado y el arranque en mi equipo.

Los comandos de esta página son para **PowerShell**. En el vídeo los sigo en el orden del enunciado. Si el puerto se ha cambiado en .env, sustituyo 8081 por el valor configurado.

## 1–8. Infraestructura y reparto (objetivo: 4 min)

1. **Estado y puertos.** Muestro las ocho máquinas y distingo el puerto 8081 de los SSH de gestión en loopback.
   ~~~powershell
   vagrant status
   $vms = 'balanceadorRoberto','serverweb1Roberto','serverweb2Roberto','serverNFSRoberto','proxyBBDDRoberto','serverdatosRoberto','serverdatos2Roberto','serverdatos3Roberto'
   foreach ($vm in $vms) { Write-Host $vm; vagrant port $vm }
   ~~~
2. **Ping de cada máquina a todas las demás.** Uso esta comprobación agrupada. Cada bloque muestra siete destinos; no cuenta el ping a sí misma.
   ~~~powershell
   $script = @'
   ip=$(hostname -I)
   fallos=0
   for d in 10.44.0.{10,21,22,23,30,41,42,43}; do
       if ! grep -qw "$d" <<< "$ip"; then
           if ping -n -c1 -W2 "$d" >/dev/null; then
               echo "OK $d"
           else
               echo "FALLO $d"
               fallos=1
           fi
       fi
   done
   exit "$fallos"
   '@
   $b64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($script.Replace([string][char]13, '')))
   foreach ($vm in $vms) {
       Write-Host $vm
       vagrant ssh $vm -c "printf %s $b64 | base64 -d | bash"
       if ($LASTEXITCODE -ne 0) { Write-Warning "Revisa las comprobaciones de $vm" }
   }
   ~~~
3. **NFS en los dos frontales.**
   ~~~powershell
   vagrant ssh serverweb1Roberto -c "df -h /var/www/wordpress"
   vagrant ssh serverweb2Roberto -c "df -h /var/www/wordpress"
   ~~~
4. **PHP-FPM.** `ss` debe mostrar `10.44.0.23:9000`.
   ~~~powershell
   vagrant ssh serverNFSRoberto -c "sudo ss -tlnp | grep ':9000'"
   ~~~
5. **Galera.** Espero tamaño 3, `Primary`, `Synced` y `ON` en los tres.
   ~~~powershell
   $datos = 'serverdatosRoberto','serverdatos2Roberto','serverdatos3Roberto'
   $estado = "sudo mariadb -NBe 'SHOW GLOBAL STATUS' | grep -E 'wsrep_(cluster_size|cluster_status|local_state_comment|ready)[[:space:]]'"
   foreach ($vm in $datos) { Write-Host $vm; vagrant ssh $vm -c $estado }
   ~~~
6. **HAProxy y denegación directa.** Las conexiones se abren por separado; aparecen los tres nombres. El segundo comando debe fallar sin mostrar la clave.
   ~~~powershell
   vagrant ssh serverNFSRoberto -c "for i in 1 2 3 4 5 6; do sudo mariadb --defaults-extra-file=/root/.wordpress-ha.cnf -Nse 'SELECT @@wsrep_node_name' || exit 1; done"
   vagrant ssh serverNFSRoberto -c "sudo mariadb --defaults-extra-file=/root/.wordpress-ha.cnf --connect-timeout=3 -h 10.44.0.41 -Nse 'SELECT 1'"
   ~~~
7. **WordPress desde Windows.** Abro [localhost:8081](http://localhost:8081/) y enseño el título, el tema y la entrada propia.
8. **Reparto de Nginx.** Muestro `X-Servidor` y el campo `backend` del log.
   ~~~powershell
   1..6 | ForEach-Object { curl.exe -fsSI http://localhost:8081/ | Select-String 'X-Servidor' }
   vagrant ssh balanceadorRoberto -c "sudo tail -8 /var/log/nginx/access.log"
   ~~~

## 9–12. Contenido y tolerancia a fallos (objetivo: 5 min 30 s)

9. **Imagen compartida.** La subo en Medios → Añadir archivo. Copio el nombre final que muestra WordPress y lo busco en ambos frontales. Sustituyo `logo.png` por el nombre real.
   ~~~powershell
   $imagen = 'logo.png'
   foreach ($vm in 'serverweb1Roberto','serverweb2Roberto') {
     vagrant ssh $vm -c "find /var/www/wordpress/wp-content/uploads -name '$imagen' -print"
   }
   ~~~
10. **Caída de un frontal.** Apago el primero, recargo el navegador y enseño que responde solo el segundo. Arranco el primero sin instalar nada de nuevo y repito las peticiones del paso 8 hasta ver los dos nombres.
    ~~~powershell
    vagrant halt serverweb1Roberto
    curl.exe -fsSI http://localhost:8081/ | Select-String 'X-Servidor'
    vagrant up serverweb1Roberto --no-provision
    ~~~
11. **Entrada en los tres nodos.** Publico el primer borrador preparado y miro su ID en la URL de edición (`post=...`). Sustituyo 5 por ese número.
    ~~~powershell
    $id = 5
    $consulta = "SELECT ID,post_title,post_status FROM wp_posts WHERE ID=$id"
    foreach ($vm in $datos) { vagrant ssh $vm -c "echo '$consulta' | sudo mariadb wordpress" }
    ~~~
12. **Caída de un nodo.** Apago solo el tercero, recargo WordPress y publico el segundo borrador. Arranco el tercero y espero a que esté `Synced`. Sustituyo 6 por el ID real de la segunda entrada.
    ~~~powershell
    vagrant halt serverdatos3Roberto
    vagrant up serverdatos3Roberto --no-provision
    vagrant ssh serverdatos3Roberto -c $estado
    $id = 6
    vagrant ssh serverdatos3Roberto -c "echo 'SELECT ID,post_title,post_status FROM wp_posts WHERE ID=$id' | sudo mariadb wordpress"
    ~~~
    Entre el primer y el segundo comando, enseño la recarga y la publicación en el navegador; si ejecuto todos los comandos juntos no queda probada la escritura durante la caída.

Al terminar, subo un solo vídeo de menos de diez minutos, añado su enlace al README y lo abro en una sesión de navegador que no sea la del propietario. No añado el vídeo al repositorio ni ficheros con contraseñas.
