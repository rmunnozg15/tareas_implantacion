#!/usr/bin/env bash
source /opt/lemp/common.sh
# La URL definitiva se usa desde la primera escritura en la base de datos.
if [[ ! -f "$WEB/wp-includes/version.php" ]]; then
    if [[ "$LOCALE" == es_ES ]]; then
        wp_site core download https://es.wordpress.org/latest-es_ES.zip --force
    else
        wp_site core download --force
    fi
fi
if [[ ! -f "$WEB/wp-config.php" ]]; then
    wp_site config create --dbname="$DB_NAME" --dbuser="$DB_USER" --dbhost=localhost \
        --prompt=dbpass <<<"$DB_PASSWORD" >/dev/null 2>&1 || { echo 'Error al crear wp-config.php.' >&2; exit 1; }
fi
chown wpdeploy:www-data "$WEB/wp-config.php"
chmod 640 "$WEB/wp-config.php"
wp_site config set FORCE_SSL_ADMIN true --raw
if ! wp_site core is-installed; then
    wp_site core install --url="$URL" --title="$SITE_TITLE" --admin_user="$ADMIN_USER" \
        --admin_email="$ADMIN_EMAIL" --locale="$LOCALE" --skip-email --prompt=admin_password <<<"$ADMIN_PASSWORD" \
        >/dev/null 2>&1 || { echo 'Error al inicializar WordPress.' >&2; exit 1; }
fi
wp_site option update home "$URL"
wp_site option update siteurl "$URL"
wp_site option update blogname "$SITE_TITLE"
wp_site option update blogdescription 'Prácticas de administración de sistemas en red'
wp_site language core install "$LOCALE" --activate
wp_site option update timezone_string "$TIMEZONE"
wp_site rewrite structure '/%postname%/'

# Solo se crean las cuentas que aún no existen.
crear_usuario() {
    local usuario=$1 correo=$2 rol=$3 clave=$4

    if wp_site user get "$usuario" --field=ID >/dev/null 2>&1; then
        return 0
    fi

    if ! wp_site user create "$usuario" "$correo" --role="$rol" --prompt=user_pass \
            <<<"$clave" >/dev/null 2>&1; then
        echo "Error al crear la cuenta de $rol." >&2
        exit 1
    fi
}
crear_usuario "$EDITOR_USER" "$EDITOR_EMAIL" editor "$EDITOR_PASSWORD"
crear_usuario "$AUTHOR_USER" "$AUTHOR_EMAIL" author "$AUTHOR_PASSWORD"
crear_usuario "$CONTRIB_USER" "$CONTRIB_EMAIL" contributor "$CONTRIB_PASSWORD"

if ! wp_site theme is-installed "$THEME"; then wp_site theme install "$THEME"; fi
wp_site theme activate "$THEME"
for plugin in "$PLUGIN_ONE" "$PLUGIN_TWO"; do
    if ! wp_site plugin is-installed "$plugin"; then wp_site plugin install "$plugin"; fi
    wp_site plugin activate "$plugin"
done

create_content() {
    local type=$1 slug=$2 title=$3 body=$4 ids
    ids=$(wp_site post list --post_type="$type" --name="$slug" --post_status=any --format=ids)
    if [[ -z "$ids" ]]; then
        wp_site post create --post_type="$type" --post_status=publish --post_name="$slug" \
            --post_title="$title" --post_content="$body" --user="$ADMIN_USER"
    fi
}
create_content page el-laboratorio 'El laboratorio' "<p>Soy Roberto Muñoz. En este cuaderno documento cómo administro una máquina Debian y compruebo los servicios que ofrece.</p><figure><img src=\"$URL/wp-content/uploads/laboratorio.png\" alt=\"Imagen del laboratorio\"></figure>"
create_content post una-peticion-web 'El recorrido de una petición web' 'Nginx recibe la petición HTTPS. Si la página necesita PHP, la envía a PHP-FPM. WordPress recupera las entradas de MariaDB y devuelve el HTML al navegador.'
create_content post equipo-editorial 'Cómo trabaja el equipo editorial' 'Un colaborador redacta la entrada y la envía a revisión. El editor comprueba el contenido y decide cuándo publicarlo.'

install -d -o www-data -g www-data -m 755 "$WEB/wp-content/uploads"
install -o www-data -g www-data -m 644 laboratorio.png "$WEB/wp-content/uploads/laboratorio.png"
