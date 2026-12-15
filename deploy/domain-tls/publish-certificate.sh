#!/bin/sh
set -eu

source=/etc/letsencrypt/live/${FLO_DOMAIN:?}
directory=/tls/$FLO_DOMAIN
umask 077
mkdir -p "$directory"
generation=$(mktemp -d "$directory/cert.XXXXXX")
cp "$source/fullchain.pem" "$generation/fullchain.pem"
cp "$source/privkey.pem" "$generation/privkey.pem"
ln -s "${generation##*/}" "$generation.link"
mv -Tf "$generation.link" "$directory/current"
for previous in "$directory"/cert.*; do
    [ "$previous" = "$generation" ] || rm -rf -- "$previous"
done
