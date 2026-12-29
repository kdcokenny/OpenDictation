#!/usr/bin/env bash

set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "Usage: $0 <new-directory>" >&2
  exit 64
fi

directory=$1
umask 077
mkdir "$directory"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

cat > "$work/certificate.cnf" <<'CONFIG'
[req]
distinguished_name = name
x509_extensions = signing
prompt = no
[name]
CN = OpenDictation
[signing]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CONFIG

/usr/bin/openssl rand -base64 24 | tr -d '\n' > "$directory/password"
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 10950 \
  -config "$work/certificate.cnf" \
  -keyout "$work/key.pem" \
  -out "$work/certificate.pem"
/usr/bin/openssl pkcs12 -export -name OpenDictation \
  -inkey "$work/key.pem" \
  -in "$work/certificate.pem" \
  -out "$directory/certificate.p12" \
  -passout "file:$directory/password"
