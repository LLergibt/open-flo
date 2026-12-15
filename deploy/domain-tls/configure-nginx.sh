#!/bin/sh
set -eu

conf=/etc/nginx/conf.d/default.conf
stage=$(mktemp /etc/nginx/conf.d/.default.XXXXXX)
trap 'rm -f "$stage"' EXIT
cert_dir="/tls/${FLO_DOMAIN:?}/current"
if [ -s "$cert_dir/fullchain.pem" ] && [ -s "$cert_dir/privkey.pem" ]; then
    sed "s|@HTTP_ACTION@|return 308 https://${FLO_DOMAIN}\$request_uri;|" /deploy/http.conf.template > "$stage"
    sed "s|@DOMAIN@|$FLO_DOMAIN|g" /deploy/https.conf.template >> "$stage"
else
    sed 's|@HTTP_ACTION@|return 404;|' /deploy/http.conf.template > "$stage"
fi
mv -f "$stage" "$conf"
nginx -t
if [ "${1:-}" = start ]; then
    exec nginx -g 'daemon off;'
fi
nginx -s reload
