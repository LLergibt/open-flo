#!/usr/bin/env bash
set -euo pipefail
umask 077

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
cd "$root"
config="$root/.env.domain-tls"
# The checked-out deployment config is the single source of the public origin.
unset FLO_DOMAIN

usage() {
    cat >&2 <<'HELP'
Usage:
  ./scripts/domain-tls.sh init DOMAIN EMAIL
  ./scripts/domain-tls.sh renew
  ./scripts/domain-tls.sh dry-run
HELP
    exit 2
}

if docker compose version >/dev/null 2>&1; then
    compose=(docker compose)
elif command -v docker-compose >/dev/null; then
    compose=(docker-compose)
else
    echo "Docker Compose v2 or standalone Docker Compose 1.29.2 is required." >&2
    exit 1
fi
dc() {
    "${compose[@]}" -p open-source-flo --env-file "$config" -f "$root/compose.prod.yaml" "$@"
}
validate_domain() {
    python3 - "$1" <<'PYTHON'
import re
import sys

domain = sys.argv[1]
labels = domain.split(".")
if (len(domain) > 253 or len(labels) < 2 or not labels[-1].isalpha()
        or not all(re.fullmatch(r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?", label)
                   for label in labels)):
    sys.exit("Use a lowercase DNS name without a scheme, port or path.")
PYTHON
}

read_config() {
    if [ ! -s "$config" ]; then
        echo "Run scripts/domain-tls.sh init first." >&2
        exit 1
    fi
    FLO_DOMAIN=$(cat "$config")
    FLO_DOMAIN=${FLO_DOMAIN#FLO_DOMAIN=}
    validate_domain "$FLO_DOMAIN"
    grep -Fxq "FLO_DOMAIN=$FLO_DOMAIN" "$config" || exit 1
}

# A Linux server serializes issuance, renewal and the Nginx reload.
if command -v flock >/dev/null; then
    mkdir -p .data
    exec 9>.data/domain-tls.lock
    flock 9
fi

request_certificate() {
    dc run --rm --no-deps certbot certonly --manual --preferred-challenges dns \
        --cert-name "$FLO_DOMAIN" -d "$FLO_DOMAIN" --keep-until-expiring "$@"
}

publish_certificate() {
    # Only the serving certificate and key are copied to the Nginx volume.
    dc run -T --rm --no-deps --entrypoint sh certbot /deploy/publish-certificate.sh
}

case "${1:-}" in
    init)
        [ "$#" -eq 3 ] || usage
        domain="$2"
        email="$3"
        validate_domain "$domain"
        if [[ ! "$email" =~ ^[^[:space:]@]+@[^[:space:]@]+$ ]]; then
            echo "Enter an ACME contact email." >&2
            exit 1
        fi
        if [ -e "$config" ]; then
            read_config
            if [ "$FLO_DOMAIN" != "$domain" ]; then
                echo "This installation already uses another domain." >&2
                exit 1
            fi
        else
            printf 'FLO_DOMAIN=%s\n' "$domain" > "$config"
        fi
        read_config
        dc build api web
        request_certificate --agree-tos --email "$email"
        publish_certificate
        dc up -d --no-build api web
        dc exec -T web /bin/sh /deploy/configure-nginx.sh reload
        printf 'HTTPS configured at https://%s\n' "$domain"
        ;;
    renew)
        [ "$#" -eq 1 ] || usage
        read_config
        # Start missing or stopped services without replacing containers during renewal.
        dc up -d --no-build --no-recreate api web
        request_certificate
        publish_certificate
        dc exec -T web /bin/sh /deploy/configure-nginx.sh reload
        ;;
    dry-run)
        [ "$#" -eq 1 ] || usage
        read_config
        request_certificate --dry-run
        ;;
    *) usage ;;
esac
