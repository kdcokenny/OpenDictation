#!/bin/bash
set -euo pipefail

# Generates a self-signed code-signing certificate for OpenDictation and the
# commands to load it into GitHub Actions. No Apple Developer account is needed.
#
# Whoever runs this holds the only copy of the signing key. macOS ties the app's
# permissions to this identity, so with it anyone can sign an app that inherits
# them. If it is lost it cannot be recreated, and every user grants permissions
# once more at the next update. Keep the .p12 and its password somewhere only you
# control.

name="OpenDictation"
days=10950
out="${1:-signing-certificate}"

for file in "$out.p12" "$out.crt"; do
    [[ -e "$file" ]] && { echo "Refusing to overwrite existing $file" >&2; exit 1; }
done

password="$(openssl rand -base64 24)"
config="$(mktemp)"
key="$(mktemp)"
trap 'rm -f "$config" "$key"' EXIT

cat > "$config" <<CONFIG
[req]
distinguished_name = name
x509_extensions = signing
prompt = no
[name]
CN = $name
[signing]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CONFIG

openssl req -x509 -newkey rsa:2048 -nodes -days "$days" -config "$config" -keyout "$key" -out "$out.crt" 2>/dev/null
openssl pkcs12 -export -inkey "$key" -in "$out.crt" -name "$name" -out "$out.p12" -passout "pass:$password"

cat <<MESSAGE
Wrote $out.p12 and $out.crt (common name "$name", valid $((days / 365)) years).

Load it into GitHub Actions as two secrets, from a shell only you can see:

  gh secret set SELF_SIGNED_CERTIFICATE_P12 --repo kdcokenny/OpenDictation \\
    --body "\$(base64 < $out.p12 | tr -d '\\n')"
  printf %s '$password' | gh secret set SELF_SIGNED_CERTIFICATE_PASSWORD \\
    --repo kdcokenny/OpenDictation

Then keep $out.p12 and the password above somewhere only you control, and remove
them from this machine. Losing them means every user grants permissions once more.
MESSAGE
