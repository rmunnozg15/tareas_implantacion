#!/usr/bin/env bash
source /opt/wordpress-ha/comun.sh

cortafuegos "ip saddr $LB tcp dport 80 accept" "tcp dport 80 reject with tcp reset"
instalar nginx nfs-common
install -d -m 755 "$WEB_ROOT"
linea="$NFS:/ $WEB_ROOT nfs4 ro,_netdev,nofail,x-systemd.automount,x-systemd.mount-timeout=60s,nosuid,nodev 0 0 # wordpress-ha"
if ! grep -Fxq "$linea" /etc/fstab; then
    sed -i '\| # wordpress-ha$|d' /etc/fstab
    printf '%s\n' "$linea" >> /etc/fstab
fi
systemctl daemon-reload
mountpoint -q "$WEB_ROOT" || mount "$WEB_ROOT"
test -f "$WEB_ROOT/index.php"

cat > /etc/nginx/sites-available/wordpress <<EOF
server {
    listen $NODE_IP:80 default_server;
    server_name localhost;
    root $WEB_ROOT;
    index index.php;
    absolute_redirect off;
    set_real_ip_from $LB;
    real_ip_header X-Forwarded-For;
    add_header X-Servidor \$hostname always;
    access_log /var/log/nginx/access.log combined;
    client_max_body_size 40m;

    location / {
        try_files \$uri \$uri/ /index.php?\$args;
    }

    location = /wp-config.php { return 404; }
    location ~ /\. { return 404; }
    location ~* ^/wp-content/uploads/.*\.php(?:/|$) { return 404; }
    location ~ \.php$ {
        try_files \$uri =404;
        include fastcgi.conf;
        fastcgi_pass $NFS:9000;
        fastcgi_param HTTP_X_FORWARDED_FOR \$remote_addr;
        fastcgi_param HTTP_X_FORWARDED_PROTO \$http_x_forwarded_proto;
    }
}
EOF
rm -f /etc/nginx/sites-enabled/default
ln -sfn /etc/nginx/sites-available/wordpress /etc/nginx/sites-enabled/wordpress
nginx -t
systemctl enable nginx
systemctl restart nginx
