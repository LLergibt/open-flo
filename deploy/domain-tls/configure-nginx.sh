#!/bin/sh
set -eu

conf=/etc/nginx/conf.d/default.conf
stage=$(mktemp /etc/nginx/conf.d/.default.XXXXXX)
trap 'rm -f "$stage"' EXIT
cert_dir="/tls/${FLO_DOMAIN:?}/current"
if [ ! -s "$cert_dir/fullchain.pem" ] || [ ! -s "$cert_dir/privkey.pem" ]; then
    echo "Missing HTTPS certificate. Run scripts/domain-tls.sh init first." >&2
    exit 1
fi
sed "s|@DOMAIN@|$FLO_DOMAIN|g" /deploy/https.conf.template > "$stage"
mv -f "$stage" "$conf"
nginx -t
if [ "${1:-}" = start ]; then
    exec nginx -g 'daemon off;'
fi
nginx -s reload
