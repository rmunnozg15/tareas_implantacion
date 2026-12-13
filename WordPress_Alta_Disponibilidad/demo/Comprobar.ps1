param([switch]$ConFallos)
$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath (Split-Path $PSScriptRoot -Parent)
$base = 'http://localhost:8081'
$port = Get-Content -LiteralPath .env | Where-Object { $_ -match '^HTTP_PORT=\d+$' } | Select-Object -First 1
if ($port) { $base = 'http://localhost:' + ($port -split '=', 2)[1] }
$nombreBD = ((Get-Content -LiteralPath .env | Where-Object { $_ -match '^DB_NAME=[a-z][a-z0-9_]*$' } | Select-Object -First 1) -split '=', 2)[1]
$datos = 'serverdatosRoberto','serverdatos2Roberto','serverdatos3Roberto'
$web = 'serverweb1Roberto','serverweb2Roberto'
$nfs = 'serverNFSRoberto'
$proxy = 'proxyBBDDRoberto'
$bal = 'balanceadorRoberto'
$maquinas = @($datos + $web + $nfs + $proxy + $bal)
$ips = '10.44.0.41 10.44.0.42 10.44.0.43 10.44.0.21 10.44.0.22 10.44.0.23 10.44.0.30 10.44.0.10'
$cliente = 'sudo mariadb --defaults-extra-file=/root/.wordpress-ha.cnf'
$wp = 'sudo wp --allow-root --path=/var/www/wordpress'
$marca = Get-Date -Format 'yyyyMMddHHmmss'

function EjecutarVagrant {
    & (Get-Command vagrant.exe -ErrorAction Stop).Source @args
    if ($LASTEXITCODE -ne 0) { throw "Vagrant fallo: $args" }
}
function EnVM([string]$vm, [string]$comando) {
    EjecutarVagrant ssh $vm -c $comando
}
function Exigir([bool]$condicion, [string]$detalle) {
    if (-not $condicion) { throw $detalle }
}
function SondearWeb {
    $salida = & curl.exe -fsS --noproxy '*' --max-time 10 -D - -o NUL "$base/"
    Exigir ($LASTEXITCODE -eq 0) "No responde $base"
    $cabecera = $salida | Where-Object { $_ -match '^X-Servidor:' } | Select-Object -First 1
    Exigir ([bool]$cabecera) 'Falta X-Servidor'
    ($cabecera -split ':',2)[1].Trim()
}
function ConfirmarCluster([string]$vm, [int]$total) {
    $estado = EnVM $vm "sudo mariadb -NBe 'SHOW GLOBAL STATUS' | grep -E 'wsrep_(cluster_size|cluster_status|local_state_comment|ready)[[:space:]]'"
    $texto = $estado -join ' '
    Exigir ($texto -match "wsrep_cluster_size\s+$total\b" -and $texto -match 'wsrep_cluster_status\s+Primary' -and $texto -match 'wsrep_local_state_comment\s+Synced' -and $texto -match 'wsrep_ready\s+ON') "Galera no esta sincronizado en $vm"
    Write-Host "${vm}: $texto"
}

Write-Host '1. Estado y mapeos'
EjecutarVagrant status
foreach ($vm in $maquinas) {
    Write-Host $vm
    EjecutarVagrant port $vm
}

Write-Host '2. Red interna (cada VM comprueba las otras siete)'
foreach ($vm in $maquinas) {
    EnVM $vm ('set -e; ip=$(hostname -I); for destino in '+$ips+'; do if ! grep -qw "$destino" <<< "$ip"; then ping -n -c1 -W2 "$destino" >/dev/null; echo "OK $destino"; fi; done')
}

Write-Host '3 y 4. NFS y PHP-FPM'
foreach ($vm in $web) {
    EnVM $vm 'df -h /var/www/wordpress; findmnt -n -T /var/www/wordpress -t nfs4'
}
EnVM $nfs "sudo ss -ltnp | grep -E '10.44.0.23:(9000|2049)'"
EnVM $nfs 'sudo exportfs -v'

Write-Host '5 y 6. Galera y HAProxy'
foreach ($vm in $datos) { ConfirmarCluster $vm 3 }
$reparto = EnVM $nfs ('for i in 1 2 3 4 5 6; do '+$cliente+" -Nse 'SELECT @@wsrep_node_name' || exit 1; done")
$reparto
foreach ($vm in $datos) { Exigir ((($reparto -join ' ') -match $vm)) "HAProxy no uso $vm" }
EnVM $nfs "if $cliente -h 10.44.0.41 -Nse 'SELECT 1'; then echo 'ERROR: SQL directo accesible' >&2; exit 1; else echo 'OK: SQL directo denegado'; fi"

Write-Host '7 y 8. WordPress, dos frontales y logs'
$respuestas = foreach ($i in 1..6) { SondearWeb }
$respuestas
foreach ($vm in $web) { Exigir ($respuestas -contains $vm) "El frontal $vm no respondio" }
EnVM $bal 'sudo tail -8 /var/log/nginx/access.log'
foreach ($vm in $web) { EnVM $vm 'sudo tail -2 /var/log/nginx/access.log' }

if (-not $ConFallos) { return }

Write-Host '9. Imagen de prueba por WP-CLI; el video debe mostrar una subida desde el navegador'
$nombreImagen = "ha-$marca.png"
$crearPNG = 'php -r ''imagepng(imagecreatetruecolor(40,40),$argv[1]);'' /tmp/' + $nombreImagen
EnVM $nfs $crearPNG
$ruta = (EnVM $nfs "sudo -u www-data -- wp --path=/var/www/wordpress media import /tmp/$nombreImagen --porcelain" | Select-Object -Last 1).Trim()
Exigir ($ruta -match '^\d+$') 'No se obtuvo el identificador de la imagen'
foreach ($vm in $web) {
    EnVM $vm "find /var/www/wordpress/wp-content/uploads -name $nombreImagen -print -quit | grep -F $nombreImagen"
}

Write-Host '10. Caida y recuperacion de un frontal'
try {
    EjecutarVagrant halt $web[0]
    foreach ($i in 1..4) { Exigir ((SondearWeb) -eq $web[1]) 'La web no siguio por el frontal 2' }
} finally {
    EjecutarVagrant up $web[0] --no-provision
}
$recuperado = $false
foreach ($i in 1..20) {
    if ((SondearWeb) -eq $web[0]) { $recuperado = $true; break }
    Start-Sleep -Seconds 1
}
Exigir $recuperado 'El frontal 1 no volvio a responder'

Write-Host '11. Entrada de prueba replicada'
$slug = "prueba-ha-$marca"
$primera = (EnVM $nfs "$wp post create --post_name=$slug --post_title=$slug --post_status=publish --porcelain" | Select-Object -Last 1).Trim()
Exigir ($primera -match '^\d+$') 'No se pudo publicar la primera entrada'
foreach ($vm in $datos) {
    EnVM $vm "sudo mariadb-dump --single-transaction --skip-extended-insert --no-create-info --where=ID=$primera $nombreBD wp_posts | grep -F $slug"
}

Write-Host '12. Caida de Galera y escritura con dos nodos'
try {
    EjecutarVagrant halt $datos[2]
    Start-Sleep -Seconds 6
    ConfirmarCluster $datos[0] 2
    ConfirmarCluster $datos[1] 2
    $activos = EnVM $nfs ('for i in 1 2 3 4; do '+$cliente+" -Nse 'SELECT @@wsrep_node_name' || exit 1; done")
    $activos
    Exigir ($activos -contains $datos[0] -and $activos -contains $datos[1] -and $activos -notcontains $datos[2]) 'HAProxy no aparto el nodo apagado'
    SondearWeb
    $slug2 = "prueba-galera-$marca"
    $segunda = (EnVM $nfs "$wp post create --post_name=$slug2 --post_title=$slug2 --post_status=publish --porcelain" | Select-Object -Last 1).Trim()
    Exigir ($segunda -match '^\d+$') 'No se pudo publicar con un nodo apagado'
} finally {
    EjecutarVagrant up $datos[2] --no-provision
}
$sincronizado = $false
foreach ($i in 1..18) {
    try {
        ConfirmarCluster $datos[2] 3
        $sincronizado = $true
        break
    } catch { Start-Sleep -Seconds 3 }
}
Exigir $sincronizado 'El tercer nodo no se reincorporo'
EnVM $datos[2] "sudo mariadb-dump --single-transaction --skip-extended-insert --no-create-info --where=ID=$segunda $nombreBD wp_posts | grep -F $slug2"
Write-Host "OK. Contenido de esta prueba: imagen $nombreImagen; entradas $slug y $slug2."
