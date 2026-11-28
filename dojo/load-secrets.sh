# Chargé par "." au début de chaque conteneur DefectDojo (pas exécuté directement).
# DefectDojo ne sait pas lire les secrets *_FILE : on les exporte en variables ici,
# donc ils n'apparaissent ni dans docker inspect ni dans la ligne de commande.
set -eu

db_pass="$(cat /run/secrets/dojo_db_password)"
DD_DATABASE_URL="postgresql://defectdojo:${db_pass}@sonarqube-db:5432/defectdojo"
DD_SECRET_KEY="$(cat /run/secrets/dojo_secret_key)"
DD_CREDENTIAL_AES_256_KEY="$(cat /run/secrets/dojo_aes_key)"
export DD_DATABASE_URL DD_SECRET_KEY DD_CREDENTIAL_AES_256_KEY
unset db_pass

# Seulement monté dans l'initializer
if [ -r /run/secrets/dojo_admin_password ]; then
  DD_ADMIN_PASSWORD="$(cat /run/secrets/dojo_admin_password)"
  export DD_ADMIN_PASSWORD
fi