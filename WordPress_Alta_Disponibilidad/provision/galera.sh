#!/usr/bin/env bash
source /opt/wordpress-ha/comun.sh

cortafuegos \
    "ip saddr $PROXY tcp dport { 3306, 9200 } accept" \
    "ip saddr { $DB1, $DB2, $DB3 } tcp dport { 4444, 4567, 4568 } accept" \
    "ip saddr { $DB1, $DB2, $DB3 } udp dport 4567 accept" \
    "tcp dport { 3306, 4444, 4567, 4568, 9200 } reject with tcp reset" \
    "udp dport 4567 drop"
instalar mariadb-server galera-4 rsync

conf=/etc/mysql/mariadb.conf.d/90-wordpress-galera.cnf
tmp=$(mktemp)
cat > "$tmp" <<EOF
[mariadb]
bind-address=$NODE_IP
skip-name-resolve=ON
innodb_buffer_pool_size=128M
max_connections=60
default_storage_engine=InnoDB
binlog_format=ROW
innodb_autoinc_lock_mode=2
wsrep_on=ON
wsrep_provider=/usr/lib/galera/libgalera_smm.so
wsrep_cluster_name=wordpress_roberto
wsrep_cluster_address=gcomm://$DB1,$DB2,$DB3
wsrep_node_name=$NODE_NAME
wsrep_node_address=$NODE_IP
wsrep_sst_method=rsync
wsrep_sst_receive_address=$NODE_IP:4444
wsrep_provider_options="gmcast.listen_addr=tcp://$NODE_IP:4567;ist.recv_addr=$NODE_IP:4568;gcache.size=64M"
EOF

if ! cmp -s "$tmp" "$conf"; then
    systemctl stop mariadb
    install -m 644 "$tmp" "$conf"
fi
rm -f "$tmp"

if ! systemctl is-active --quiet mariadb; then
    if [[ "$NODE_IP" == "$DB1" && ! -e /var/lib/mysql/grastate.dat ]]; then
        galera_new_cluster
    else
        systemctl start mariadb
    fi
fi
systemctl enable mariadb

# Tanto el arranque como HAProxy comprueban las mismas condiciones.
install -d /usr/local/lib/wordpress-ha
cat > /usr/local/lib/wordpress-ha/galera-listo <<'CHECK'
#!/usr/bin/env bash
estado=$(timeout 2 mariadb --protocol=socket -NBe "SHOW GLOBAL STATUS WHERE Variable_name IN ('wsrep_ready','wsrep_local_state_comment','wsrep_cluster_status','wsrep_cluster_size')" 2>/dev/null) || exit 1
awk -v minimo="$1" '
    $1 == "wsrep_ready" { listo = $2 }
    $1 == "wsrep_local_state_comment" { estado = $2 }
    $1 == "wsrep_cluster_status" { grupo = $2 }
    $1 == "wsrep_cluster_size" { nodos = $2 }
    END { exit !(listo == "ON" && estado == "Synced" && grupo == "Primary" && nodos >= minimo) }
' <<<"$estado" || exit 1
printf '%s\n' "$estado"
CHECK
chmod 700 /usr/local/lib/wordpress-ha/galera-listo

case "$NODE_IP" in
    "$DB1") esperado=1 ;;
    "$DB2") esperado=2 ;;
    *) esperado=3 ;;
esac
intentos=60
until /usr/local/lib/wordpress-ha/galera-listo "$esperado"; do
    intentos=$((intentos - 1))
    if [[ "$intentos" == 0 ]]; then
        echo "Galera no está listo en $NODE_NAME." >&2
        exit 1
    fi
    sleep 2
done

# Se ejecuta en el tercer nodo cuando los tres ya están en el componente primario.
if [[ "$NODE_IP" == "$DB3" ]]; then
    mariadb >/dev/null 2>&1 <<SQL || { echo 'No se pudo preparar la cuenta SQL de WordPress.' >&2; exit 1; }
CREATE DATABASE IF NOT EXISTS \`$DB_NAME\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS '$DB_USER'@'$PROXY' IDENTIFIED BY '$DB_PASSWORD';
ALTER USER '$DB_USER'@'$PROXY' IDENTIFIED BY '$DB_PASSWORD';
GRANT ALL PRIVILEGES ON \`$DB_NAME\`.* TO '$DB_USER'@'$PROXY';
SQL
fi

# Responde 200 solo cuando este nodo acepta consultas y está sincronizado.
cat > /usr/local/lib/wordpress-ha/estado-galera <<'CHECK'
#!/usr/bin/env bash
while IFS= read -r linea; do
    [[ -z "$linea" || "$linea" == $'\r' ]] && break
done
if /usr/local/lib/wordpress-ha/galera-listo 1 >/dev/null; then
    printf 'HTTP/1.0 200 OK\r\nContent-Length: 0\r\nConnection: close\r\n\r\n'
else
    printf 'HTTP/1.0 503 Unavailable\r\nContent-Length: 0\r\nConnection: close\r\n\r\n'
fi
CHECK
chmod 700 /usr/local/lib/wordpress-ha/estado-galera
cat > /etc/systemd/system/estado-galera.socket <<EOF
[Socket]
ListenStream=$NODE_IP:9200
FreeBind=yes
Accept=yes
MaxConnections=10
[Install]
WantedBy=sockets.target
EOF
cat > /etc/systemd/system/estado-galera@.service <<'EOF'
[Service]
Type=oneshot
ExecStart=/usr/local/lib/wordpress-ha/estado-galera
StandardInput=socket
StandardOutput=socket
TimeoutStartSec=4
NoNewPrivileges=yes
EOF
systemctl daemon-reload
systemctl enable --now estado-galera.socket
