# Chargé avec "." au démarrage de chaque conteneur DefectDojo.
# Lit les secrets montés sous /run/secrets et exporte les variables attendues.
set -eu

db_pass="$(cat /run/secrets/dojo_db_password)"
db_pass_url="$(printf '%s' "$db_pass" | python3 -c '
import sys
from urllib.parse import quote

print(quote(sys.stdin.read(), safe=""))
')"

DD_DATABASE_URL="postgresql://defectdojo:${db_pass_url}@sonarqube-db:5432/defectdojo"
DD_SECRET_KEY="$(cat /run/secrets/dojo_secret_key)"
DD_CREDENTIAL_AES_256_KEY="$(cat /run/secrets/dojo_aes_key)"

export DD_DATABASE_URL DD_SECRET_KEY DD_CREDENTIAL_AES_256_KEY
unset db_pass db_pass_url

# Ce secret est monté uniquement dans dojo-initializer.
if [ -r /run/secrets/dojo_admin_password ]; then
  DD_ADMIN_PASSWORD="$(cat /run/secrets/dojo_admin_password)"
  export DD_ADMIN_PASSWORD
fi