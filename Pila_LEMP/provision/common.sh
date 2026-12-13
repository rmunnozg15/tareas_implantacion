#!/usr/bin/env bash
# Los scripts se ejecutan como root. El fichero de variables es texto, nunca código.
set -Eeuo pipefail
cd /opt/lemp
while IFS= read -r line || [[ -n "$line" ]]; do
    [[ -z "$line" || "$line" == \#* ]] && continue
    key=${line%%=*}
    [[ "$key" =~ ^[A-Z][A-Z_]*$ ]] || exit 2
    printf -v "$key" '%s' "${line#*=}"
done < settings

WEB=/var/www/wordpress
URL="https://localhost:$HTTPS_PORT"
AUDIT=/var/local/lemp-audit
CERT=/etc/ssl/certs/lemp-localhost.crt
KEY=/etc/ssl/private/lemp-localhost.key
FPM=php8.2-fpm
SOCKET=/run/php/php8.2-fpm.sock
wp_site() (
    cd "$WEB"
    sudo -Hu wpdeploy -- /usr/local/bin/wp --path="$WEB" "$@"
)
