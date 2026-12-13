#!/usr/bin/env bash
source /opt/lemp/common.sh
phase=${1:?Indica antes o despues}
[[ "$phase" == antes || "$phase" == despues ]] || exit 2
if [[ "$phase" == antes && -s "$AUDIT/antes.json" && -s "$AUDIT/antes-controles.json" ]]; then
    echo 'Se conserva la línea base original.'
    exit 0
fi

# Se usa la misma imagen y la misma base de firmas en las dos pasadas.
# La dirección está fijada al WordPress local. El contenedor solo ejecuta el auditor.
image_file=/opt/lemp/wpscan-image
if [[ ! -s "$image_file" ]]; then
    docker pull wpscanteam/wpscan:latest
    docker image inspect wpscanteam/wpscan:latest --format '{{.Id}}' >"$image_file.tmp"
    mv "$image_file.tmp" "$image_file"
fi
image=$(cat "$image_file")
run=(docker run --rm --network host --cap-drop ALL --security-opt no-new-privileges)
if [[ -n "$WPSCAN_API_TOKEN" ]]; then
    export WPSCAN_API_TOKEN
    run+=(-e WPSCAN_API_TOKEN)
fi
status=0
"${run[@]}" "$image" --url "$URL/" --no-update --disable-tls-checks --detection-mode passive \
    --enumerate ap --plugins-detection passive --max-threads 2 --format json >"$AUDIT/$phase.tmp" || status=$?
# WPScan puede terminar con código 5 si identifica vulnerabilidades.
if [[ "$status" != 0 && "$status" != 5 ]]; then
    echo "WPScan ha terminado con código $status. Consulta $AUDIT/$phase.tmp" >&2
    exit "$status"
fi
python3 - "$AUDIT/$phase.tmp" <<'PY'
import json, sys
with open(sys.argv[1]) as f:
    data = json.load(f)
if data.get("scan_aborted") or not data.get("stop_time") or not data.get("target_url"):
    raise SystemExit("WPScan no ha completado la auditoría.")
PY
# Los controles internos complementan aspectos que WPScan no observa desde HTTP.
export URL CERT WEB LOGIN_PLUGIN AUDIT
python3 controls.py "$phase"
mv "$AUDIT/$phase.tmp" "$AUDIT/$phase.json"
