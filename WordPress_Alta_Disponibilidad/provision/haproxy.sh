#!/usr/bin/env bash
source /opt/wordpress-ha/comun.sh

cortafuegos "ip saddr $NFS tcp dport 3306 accept" "tcp dport 3306 reject with tcp reset"
instalar haproxy socat

# Puerto SQL para clientes y un puerto distinto para comprobar el estado de Galera.
cat > /etc/haproxy/haproxy.cfg <<EOF
global
    user haproxy
    group haproxy
    stats socket /run/haproxy/admin.sock mode 660 level operator

defaults
    mode tcp
    timeout connect 3s
    timeout client 60s
    timeout server 60s
    timeout check 3s

listen galera
    bind $PROXY:3306
    balance roundrobin
    option httpchk GET /estado
    http-check expect status 200
    default-server inter 2s fall 2 rise 2 on-marked-down shutdown-sessions
    server db1 $DB1:3306 check port 9200
    server db2 $DB2:3306 check port 9200
    server db3 $DB3:3306 check port 9200
EOF
haproxy -c -f /etc/haproxy/haproxy.cfg
systemctl enable haproxy
systemctl restart haproxy
