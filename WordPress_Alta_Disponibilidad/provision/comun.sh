#!/usr/bin/env bash
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
WEB_ROOT=/var/www/wordpress

# Solo llama a APT si falta algún paquete.
apt_actualizado=no
instalar() {
    local paquete
    local faltan=()
    for paquete in "$@"; do
        if [[ "$(dpkg-query -W -f='${Status}' "$paquete" 2>/dev/null)" != 'install ok installed' ]]; then
            faltan+=("$paquete")
        fi
    done
    if [[ "${#faltan[@]}" == 0 ]]; then return 0; fi
    if [[ "$apt_actualizado" == no ]]; then
        apt-get -o Acquire::Retries=3 update -qq
        apt_actualizado=si
    fi
    apt-get -o Acquire::Retries=3 -o DPkg::Lock::Timeout=120 install -y --no-install-recommends "${faltan[@]}"
}

# Sustituye solo el bloque de este laboratorio en /etc/hosts.
sed -i '/^# INICIO wordpress-ha$/,/^# FIN wordpress-ha$/d' /etc/hosts
printf '\n# INICIO wordpress-ha\n%s\n# FIN wordpress-ha\n' "$HOST_LIST" >> /etc/hosts

# Reglas propias de cada papel. No se toca SSH ni ICMP.
cortafuegos() {
    instalar nftables
    {
        printf 'table inet wordpress_ha {\n chain entrada {\n'
        printf '  type filter hook input priority 0; policy accept;\n'
        printf '  iifname "lo" accept\n'
        printf '  %s\n' "$@"
        printf ' }\n}\n'
    } > /etc/nftables.conf
    nft -c -f /etc/nftables.conf
    if nft list table inet wordpress_ha >/dev/null 2>&1; then
        { printf 'delete table inet wordpress_ha\n'; cat /etc/nftables.conf; } | nft -f -
    else
        nft -f /etc/nftables.conf
    fi
    systemctl enable nftables
}
