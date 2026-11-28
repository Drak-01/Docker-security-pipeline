# Integration de ZAP

- Création de secret de zap : 

```bash
openssl rand -hex 32 > secrets/zap_api_key && chmod 600 secrets/zap_api_key

# or

mkdir -p secrets
chmod 700 secrets
openssl rand -hex 32 > secrets/zap_api_key
chmod 600 secrets/zap_api_key
```

- ajouter dans le zap 

'''
secrets:
  zap_api_key:
    file: ./secrets/zap_api_key


'''

- Test connexion jenkins - zap

```bash
docker compose exec jenkins curl -sS --noproxy zap http://zap:8090/JSON/core/view/version/
```

# Ajoute de secret dans le jenkins
'''
zap-api-key
'''



