#!/usr/bin/env bash
source /opt/lemp/common.sh
# La regla en contexto http también cubre las respuestas de redirección y error.
echo 'server_tokens off;' >/etc/nginx/conf.d/50-lemp-hardening.conf
wp_site config set DISALLOW_FILE_EDIT true --raw
install -d -o wpdeploy -g www-data -m 755 "$WEB/wp-content/mu-plugins"
install -o wpdeploy -g www-data -m 644 version.php "$WEB/wp-content/mu-plugins/lemp-privacidad.php"
rm -f "$WEB/readme.html" "$WEB/license.txt" "$WEB/licencia.txt" "$WEB/wp-config-sample.php"
if ! wp_site plugin is-installed "$LOGIN_PLUGIN"; then
    for intento in 1 2 3; do
        if wp_site plugin install "$LOGIN_PLUGIN"; then break; fi
        sleep 3
    done
fi
wp_site plugin activate "$LOGIN_PLUGIN"
wp_site option update limit_login_allowed_retries 4
wp_site option update limit_login_lockout_duration 1200

# PHP-FPM lee el código. Los archivos multimedia son la excepción de escritura.
chown -R wpdeploy:www-data "$WEB"
chown -R www-data:www-data "$WEB/wp-content/uploads"
find "$WEB" -type d -exec chmod 755 {} +
find "$WEB" -type f ! -path "$WEB/wp-config.php" -exec chmod 644 {} +
chmod 640 "$WEB/wp-config.php"
nginx -t
systemctl reload nginx
