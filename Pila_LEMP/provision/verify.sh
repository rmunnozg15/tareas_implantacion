#!/usr/bin/env bash
source /opt/lemp/common.sh
# Cualquier comprobación fallida impide anunciar el despliegue como correcto.
for servicio in nginx "$FPM" mariadb; do
    systemctl is-active --quiet "$servicio"
done
[[ "$(mariadb -Nse 'SELECT @@bind_address')" == "127.0.0.1" ]]
[[ "$DB_USER" =~ ^[a-zA-Z0-9_]+$ && "$DB_NAME" =~ ^[a-zA-Z0-9_]+$ ]]
schema=$(mariadb -Nse "SELECT DISTINCT TABLE_SCHEMA FROM information_schema.SCHEMA_PRIVILEGES WHERE GRANTEE=CONCAT(QUOTE('$DB_USER'),'@',QUOTE('localhost'))")
[[ "$schema" == "$DB_NAME" ]]
[[ "$(mariadb -Nse "SELECT COUNT(*) FROM information_schema.USER_PRIVILEGES WHERE GRANTEE=CONCAT(QUOTE('$DB_USER'),'@',QUOTE('localhost')) AND PRIVILEGE_TYPE<>'USAGE'")" == 0 ]]
listeners=$(ss -H -ltn 'sport = :3306' | awk '{print $4}')
[[ "$listeners" == '127.0.0.1:3306' ]]
[[ "$(curl -sS -o /dev/null -w '%{http_code} %{redirect_url}' 'http://127.0.0.1/una-peticion-web/?a=1')" == "301 $URL/una-peticion-web/?a=1" ]]
[[ "$(curl -fsS --cacert "$CERT" --http2 -o /dev/null -w '%{http_code}/%{http_version}' "$URL/una-peticion-web/")" == '200/2' ]]
openssl x509 -in "$CERT" -noout -checkhost localhost
[[ "$(wp_site option get home)" == "$URL" && "$(wp_site option get siteurl)" == "$URL" ]]
[[ "$(wp_site option get timezone_string)" == "$TIMEZONE" && "$(wp_site eval 'echo get_locale();')" == "$LOCALE" ]]
[[ "$(wp_site option get permalink_structure)" == '/%postname%/' ]]
[[ "$(wp_site option get blogname)" == "$SITE_TITLE" ]]
comprobar_publicacion() {
    local tipo=$1 nombre=$2
    [[ "$(wp_site post list --post_type="$tipo" --name="$nombre" --post_status=publish --format=count)" == 1 ]]
}
comprobar_publicacion page el-laboratorio
comprobar_publicacion post una-peticion-web
comprobar_publicacion post equipo-editorial
[[ "$(wp_site option get stylesheet)" == "$THEME" ]]
for plugin in "$PLUGIN_ONE" "$PLUGIN_TWO" "$LOGIN_PLUGIN"; do wp_site plugin is-active "$plugin"; done
comprobar_rol() {
    local usuario=$1 rol=$2
    [[ "$(wp_site user get "$usuario" --field=roles)" == "$rol" ]]
}
comprobar_rol "$ADMIN_USER" administrator
comprobar_rol "$EDITOR_USER" editor
comprobar_rol "$AUTHOR_USER" author
comprobar_rol "$CONTRIB_USER" contributor
[[ "$(wp_site eval 'echo current_user_can("edit_posts") && !current_user_can("publish_posts") ? 1 : 0;' --user="$CONTRIB_USER")" == 1 ]]
[[ "$(wp_site eval 'echo current_user_can("edit_themes") ? 1 : 0;' --user="$ADMIN_USER")" == 0 ]]
[[ "$(stat -c '%a:%U:%G' "$WEB/wp-config.php")" == '640:wpdeploy:www-data' ]]
[[ -z "$(find "$WEB" -type d ! -perm 0755 -print -quit)" ]]
[[ -z "$(find "$WEB" -type f ! -path "$WEB/wp-config.php" ! -perm 0644 -print -quit)" ]]
# Se consulta PHP-FPM: los límites de la CLI tienen una configuración independiente.
php-fpm8.2 -i | grep -F 'upload_max_filesize => 64M => 64M' >/dev/null
php-fpm8.2 -i | grep -F 'post_max_size => 72M => 72M' >/dev/null
export AUDIT
python3 - "$AUDIT/despues-controles.json" <<'PY'
import json, sys
data = json.load(open(sys.argv[1]))
assert data["servidor"] == "nginx" and data["generador_html"] == "Ausente", data
assert data["readme"] == data["license"] == "404", data
assert data["edicion_bloqueada"] == "Sí" and data["limite"] == "4 intentos / 1200 s", data
PY
sudo -u www-data test -w "$WEB/wp-content/uploads"
export URL CERT ADMIN_USER ADMIN_PASSWORD
python3 media_test.py >"$AUDIT/subida.tmp"
mv "$AUDIT/subida.tmp" "$AUDIT/subida.json"
unset ADMIN_PASSWORD
python3 report.py
echo "Comprobaciones superadas. Sitio: $URL/ · Panel: $URL/wp-admin/"
