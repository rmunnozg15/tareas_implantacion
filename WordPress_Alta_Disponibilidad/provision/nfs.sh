#!/usr/bin/env bash
source /opt/wordpress-ha/comun.sh

cortafuegos \
    "ip saddr { $WEB1, $WEB2 } tcp dport { 2049, 9000 } accept" \
    "tcp dport { 111, 2049, 9000 } reject with tcp reset" \
    "udp dport { 111, 2049 } drop"
instalar nfs-kernel-server php8.2-fpm php8.2-cli php8.2-mysql php8.2-curl \
    php8.2-xml php8.2-mbstring php8.2-gd php8.2-zip mariadb-client curl ca-certificates unzip

install -d -m 755 "$WEB_ROOT"
if [[ ! -x /usr/local/bin/wp ]]; then
    tmp=$(mktemp)
    curl --fail --silent --show-error --location --retry 3 \
        https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar -o "$tmp"
    php "$tmp" --info >/dev/null
    install -m 755 "$tmp" /usr/local/bin/wp
    rm -f "$tmp"
fi
wp_local() { wp --allow-root --path="$WEB_ROOT" "$@"; }
if [[ ! -f "$WEB_ROOT/wp-includes/version.php" ]]; then
    wp_local core download https://es.wordpress.org/latest-es_ES.zip --force
fi

# El cliente SQL de comprobación tiene permisos 600 y solo sirve desde esta VM.
install -m 600 /dev/null /root/.wordpress-ha.cnf
cat > /root/.wordpress-ha.cnf <<EOF
[client]
user=$DB_USER
password=$DB_PASSWORD
host=$PROXY
protocol=tcp
database=$DB_NAME
connect-timeout=3
EOF
intentos=30
until mariadb --defaults-extra-file=/root/.wordpress-ha.cnf -Nse 'SELECT 1' >/dev/null 2>&1; do
    intentos=$((intentos - 1))
    if [[ "$intentos" == 0 ]]; then
        echo 'HAProxy no ofrece acceso SQL desde el NFS.' >&2
        exit 1
    fi
    sleep 2
done

if [[ ! -f "$WEB_ROOT/wp-config.php" ]]; then
    umask 027
    wp_local config create --dbname="$DB_NAME" --dbuser="$DB_USER" \
        --dbhost="$PROXY:3306" --skip-check --prompt=dbpass <<<"$DB_PASSWORD" \
        >/dev/null 2>&1 || { echo 'No se pudo crear wp-config.php.' >&2; exit 1; }
    umask 022
elif [[ "$(wp_local config get DB_PASSWORD)" != "$DB_PASSWORD" ]]; then
    wp_local config set DB_PASSWORD "$DB_PASSWORD" --quiet \
        >/dev/null 2>&1 || { echo 'No se pudo actualizar la clave SQL de WordPress.' >&2; exit 1; }
fi
wp_local config set WP_HOME "$SITE_URL" --quiet
wp_local config set WP_SITEURL "$SITE_URL" --quiet
wp_local config set DISALLOW_FILE_EDIT true --raw --quiet
chown root:www-data "$WEB_ROOT/wp-config.php"
chmod 640 "$WEB_ROOT/wp-config.php"
huella=$(printf '%s' "$WP_ADMIN_PASSWORD" | sha256sum | cut -d' ' -f1)
archivo_huella=/opt/wordpress-ha/.admin.sha256
if ! wp_local core is-installed; then
    wp_local core install --url="$SITE_URL" --title='WordPress de Roberto Muñoz' \
        --admin_user="$WP_ADMIN" --admin_email="$WP_ADMIN_EMAIL" --skip-email \
        --prompt=admin_password <<<"$WP_ADMIN_PASSWORD" \
        >/dev/null 2>&1 || { echo 'No se pudo instalar WordPress.' >&2; exit 1; }
elif [[ ! -f "$archivo_huella" || "$(cat "$archivo_huella")" != "$huella" ]]; then
    wp_local user update "$WP_ADMIN" --user_pass="$WP_ADMIN_PASSWORD" --quiet \
        >/dev/null 2>&1 || { echo 'No se pudo actualizar la clave del administrador.' >&2; exit 1; }
fi
(umask 077; printf '%s\n' "$huella" > "$archivo_huella")
if [[ "$(wp_local option get stylesheet)" != "$WP_THEME" ]]; then
    if ! wp_local theme is-installed "$WP_THEME"; then wp_local theme install "$WP_THEME"; fi
    wp_local theme activate "$WP_THEME"
fi
wp_local option update timezone_string Europe/Madrid
wp_local rewrite structure '/%postname%/'
entrada=$(wp_local post list --post_type=post --name=del-balanceador-a-galera --format=ids)
if [[ -z "$entrada" ]]; then
    wp_local post create --post_type=post --post_status=publish --post_name=del-balanceador-a-galera \
        --post_title='Del balanceador a Galera' \
        --post_content='En este laboratorio pruebo cómo una solicitud pasa del balanceador a uno de los dos servidores Nginx. Ambos leen la misma carpeta y WordPress guarda las entradas en Galera a través de HAProxy.' \
        --user="$WP_ADMIN"
fi
install -d -o www-data -g www-data -m 755 "$WEB_ROOT/wp-content/uploads"

# PHP recibe las peticiones FastCGI por la IP interna; no por la interfaz NAT.
cat > /etc/php/8.2/fpm/pool.d/www.conf <<EOF
[www]
user = www-data
group = www-data
listen = $NODE_IP:9000
listen.allowed_clients = $WEB1,$WEB2
pm = ondemand
pm.max_children = 5
pm.process_idle_timeout = 10s
security.limit_extensions = .php
php_admin_value[cgi.fix_pathinfo] = 0
php_admin_value[upload_max_filesize] = 32M
php_admin_value[post_max_size] = 40M
EOF
php-fpm8.2 -t
systemctl enable php8.2-fpm
systemctl restart php8.2-fpm

install -d /etc/exports.d /etc/nfs.conf.d
cat > /etc/nfs.conf.d/wordpress-ha.conf <<EOF
[nfsd]
host=$NODE_IP
vers3=n
udp=n
EOF
cat > /etc/exports.d/wordpress.exports <<EOF
$WEB_ROOT $WEB1(ro,sync,root_squash,no_subtree_check,fsid=0) $WEB2(ro,sync,root_squash,no_subtree_check,fsid=0)
EOF
exportfs -ra
systemctl enable nfs-kernel-server
systemctl restart nfs-kernel-server
exportfs -v
