#!/usr/bin/env bash
source /opt/lemp/common.sh
# La clave es privada. Se conserva el certificado mientras sea válido.
if [[ ! -s "$KEY" || ! -s "$CERT" ]] || ! openssl x509 -in "$CERT" -checkend 86400 -noout; then
    (umask 077; openssl req -x509 -newkey rsa:3072 -nodes -sha256 -days 365 \
        -keyout "$KEY" -out "$CERT" -subj '/CN=localhost' \
        -addext 'subjectAltName=DNS:localhost,IP:127.0.0.1,IP:::1' \
        -addext 'basicConstraints=critical,CA:FALSE' -addext 'extendedKeyUsage=serverAuth')
    chmod 644 "$CERT"
fi

# El puerto interno de loopback permite que WPScan y el propio CMS usen la URL pública.
# El anfitrión sigue entrando exclusivamente por el puerto 443 del invitado.
sed -e "s/@HTTPS_PORT@/$HTTPS_PORT/g" -e "s|@SOCKET@|$SOCKET|g" site.conf >/etc/nginx/sites-available/wordpress
ln -sfn /etc/nginx/sites-available/wordpress /etc/nginx/sites-enabled/wordpress
rm -f /etc/nginx/sites-enabled/default
nginx -t
systemctl reload nginx
