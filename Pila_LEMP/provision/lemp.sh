#!/usr/bin/env bash
source /opt/lemp/common.sh
export DEBIAN_FRONTEND=noninteractive
apt-get -o Acquire::Retries=3 -o Acquire::Languages=none -o Acquire::IndexTargets::deb-src::Sources::DefaultEnabled=false update
apt-get -o Acquire::Retries=3 install -y --no-install-recommends nginx mariadb-server mariadb-client \
    php8.2-fpm php8.2-cli php8.2-mysql php8.2-curl php8.2-gd php8.2-imagick php8.2-intl \
    php8.2-mbstring php8.2-xml php8.2-zip php8.2-bcmath php8.2-exif \
    ca-certificates curl openssl unzip sudo python3 docker.io

# La cuenta de despliegue modifica el código. PHP solo necesita escribir en uploads.
id wpdeploy >/dev/null 2>&1 || useradd --system --create-home --shell /usr/sbin/nologin wpdeploy
install -d -m 755 -o wpdeploy -g www-data "$WEB"
install -d -m 755 "$AUDIT"
cat >/etc/php/8.2/fpm/conf.d/99-lemp.ini <<'INI'
upload_max_filesize = 64M
post_max_size = 72M
memory_limit = 256M
expose_php = Off
INI
cat >/etc/mysql/mariadb.conf.d/99-local.cnf <<'CNF'
[mysqld]
bind-address = 127.0.0.1
CNF
systemctl enable --now mariadb "$FPM" nginx docker
systemctl restart mariadb "$FPM"

# Se restringen los identificadores antes de incorporarlos al SQL.
[[ "$DB_NAME" =~ ^[a-zA-Z0-9_]+$ && "$DB_USER" =~ ^[a-zA-Z0-9_]+$ ]] || exit 2
# Con NO_BACKSLASH_ESCAPES, duplicar la comilla basta para un literal de contraseña.
sql_password=${DB_PASSWORD//\'/\'\'}
if ! mariadb --protocol=socket >/dev/null 2>&1 <<SQL
SET SESSION sql_mode='NO_BACKSLASH_ESCAPES';
CREATE DATABASE IF NOT EXISTS \`$DB_NAME\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS '$DB_USER'@'localhost' IDENTIFIED BY '$sql_password';
ALTER USER '$DB_USER'@'localhost' IDENTIFIED BY '$sql_password';
GRANT ALL PRIVILEGES ON \`$DB_NAME\`.* TO '$DB_USER'@'localhost';
SQL
then
    echo 'MariaDB no pudo preparar el esquema o los permisos de la cuenta local.' >&2
    exit 1
fi

# Se instala WP-CLI desde su distribución oficial, fuera del directorio web.
if [[ ! -x /usr/local/bin/wp ]]; then
    tmp=$(mktemp)
    trap 'rm -f "$tmp"' EXIT
    curl -fsSL --retry 3 https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar -o "$tmp"
    php "$tmp" --allow-root --info >/dev/null
    install -m 755 "$tmp" /usr/local/bin/wp
fi
