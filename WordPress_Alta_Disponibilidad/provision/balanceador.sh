#!/usr/bin/env bash
source /opt/wordpress-ha/comun.sh

instalar nginx curl
cat > /etc/nginx/sites-available/wordpress-ha <<EOF
log_format reparto '\$remote_addr "\$request" \$status backend=\$upstream_addr estado=\$upstream_status';

upstream servidores_wordpress {
    # Zona compartida para que los trabajadores compartan el estado de cada backend.
    zone servidores_wordpress 64k;
    server $WEB1:80 max_fails=1 fail_timeout=5s;
    server $WEB2:80 max_fails=1 fail_timeout=5s;
}

server {
    listen 80 default_server;
    server_name localhost;
    client_max_body_size 40m;
    access_log /var/log/nginx/access.log reparto;

    location / {
        proxy_set_header Host \$http_host;
        # No se confía en un X-Forwarded-For que haya enviado el navegador.
        proxy_set_header X-Forwarded-For \$remote_addr;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_set_header X-Forwarded-Host \$http_host;
        proxy_connect_timeout 2s;
        proxy_read_timeout 60s;
        proxy_next_upstream error timeout invalid_header http_502 http_503 http_504;
        proxy_next_upstream_tries 2;
        proxy_pass http://servidores_wordpress;
    }
}
EOF
rm -f /etc/nginx/sites-enabled/default
ln -sfn /etc/nginx/sites-available/wordpress-ha /etc/nginx/sites-enabled/wordpress-ha
nginx -t
systemctl enable nginx
systemctl restart nginx

# Tras una instalación nueva, la portada debe responder y venir de los dos frontales.
web1=no
web2=no
for ((intento=1; intento<=12; intento++)); do
    cabeceras=$(curl -fsS --max-time 10 -D - -o /dev/null -H "Host: ${SITE_URL#http://}" http://127.0.0.1/ || true)
    servidor=$(awk 'tolower($1)=="x-servidor:" {gsub(/\r/,"",$2); print tolower($2); exit}' <<<"$cabeceras")
    case "$servidor" in
        serverweb1roberto) web1=si ;;
        serverweb2roberto) web2=si ;;
    esac
    if [[ "$web1" == si && "$web2" == si ]]; then
        echo 'WordPress responde desde los dos frontales.'
        exit 0
    fi
    sleep 2
done
echo 'No se pudo verificar WordPress en los dos frontales.' >&2
exit 1
