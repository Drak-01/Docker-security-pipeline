# Contrôles de sécurité

Les commandes proposées servent à vérifier chaque outil sur une entrée locale ou un artefact autorisé. Les seuils proposés deviennent des conditions de build uniquement après intégration dans Jenkins. Les preuves d’exécution figurent dans [l’état des lieux](etat-des-lieux.md).

## Hadolint · règles Dockerfile

- **Prérequis et entrée.** Image Jenkins construite, ou binaire Hadolint 2.15.1 local. Fournir le Dockerfile du dépôt analysé.
- **Configuration et commande.** Le binaire est copié depuis une image épinglée. Créer `reports/` avec `mkdir -p reports`. Depuis la racine du clone démarré, exécuter `docker compose exec -T jenkins hadolint --failure-threshold warning --format json - < jenkins/Dockerfile > reports/hadolint.json`.
- **Rapport et réussite.** Le JSON contient les règles, sévérités et lignes. Le code de sortie est nul si aucun diagnostic n’atteint le seuil et si le lint s’exécute correctement.
- **Vérification locale.** Refaire le test sur un fichier temporaire contenant `FROM alpine:latest` et vérifier la présence d’un diagnostic et le code de retour. Jenkins pourrait archiver le JSON même en cas d’échec. [Image Jenkins](../jenkins/Dockerfile)

## Trivy · vulnérabilités des images et dépendances

- **Prérequis et entrée.** Trivy 0.76.2, accès à ses bases de vulnérabilités et au registre, référence d’image par digest et dépôt contenant les fichiers de verrouillage. L’image Jenkins contient le client et vérifie lors du build la somme de contrôle de son archive. Pour valider le mode autonome, utiliser Trivy sur l’hôte. Le service `trivy-server` est absent du Compose actif.
- **Configuration et commandes.** Créer `reports/` avec `mkdir -p reports`. Exemple de politique sur les sévérités élevées et critiques, avec un rapport par entrée.

```sh
trivy image --scanners vuln --severity HIGH,CRITICAL --exit-code 1 --format json --output reports/trivy-image.json "$IMAGE_DIGEST"
trivy fs --scanners vuln --severity HIGH,CRITICAL --exit-code 1 --format json --output reports/trivy-fs.json .
```

- **Rapport et réussite.** Le JSON identifie les cibles, paquets et vulnérabilités retenues. Vérifier que l’analyse a terminé et que l’entrée attendue apparaît, puis examiner le code de retour. Un résultat vide sur un projet sans fichier de verrouillage reconnu ne valide pas la couverture des dépendances.
- **Vérification locale.** Scanner une image de test autorisée par digest et un projet dont Trivy reconnaît le fichier de verrouillage. Vérifier ensuite qu’un rapport avec une vulnérabilité filtrée produit un code non nul. Archiver les rapports et éventuellement importer les résultats compatibles dans DefectDojo. [Client Jenkins](../jenkins/Dockerfile) · [Dockerfile Trivy](../trivy/Dockerfile)

## SonarQube · analyse statique et Quality Gate

- **Prérequis et entrée.** Services Jenkins, SonarQube et PostgreSQL, projet SonarQube, code source, SonarScanner installé, jeton d’analyse et webhook. Ajouter les artefacts de compilation si le langage l’exige.
- **Configuration et commande.** Dans l’environnement `withSonarQubeEnv('SonarQube')`, lancer `sonar-scanner -Dsonar.projectKey=devsecops-demo -Dsonar.sources=demo.py` avec le binaire configuré. Le job enchaîne avec `waitForQualityGate abortPipeline: true` sous délai.
- **Rapport et réussite.** SonarQube affiche les problèmes et le statut du Quality Gate. Jenkins reçoit le statut et consigne l’issue dans la console. Une erreur d’analyse, un gate refusé ou le dépassement du délai fait échouer le job de démonstration.
- **Vérification locale.** Suivre le premier build du [guide](installation.md#premier-build-et-résultats), vérifier l’analyse et la livraison du webhook, puis exécuter le cas négatif avec une condition de gate non satisfaite. [Plugins](../jenkins/plugins.txt) · [Exemple historique](../01_docs/Jenkins/Readme.md)

## OWASP ZAP · analyse dynamique sur une cible de test

- **Prérequis et entrée.** Définir le périmètre de test, utiliser une application locale autorisée et générer la clé API du service Compose. Le profil `security-tools` configure un daemon en interne. Le pipeline ne déclenche aucun scan ZAP par défaut.
- **Configuration et disponibilité.** Démarrer avec `docker compose --profile security-tools up -d zap`. Vérifier localement la connectivité depuis Jenkins avec `docker compose exec -T jenkins curl -sS --noproxy zap http://zap:8090/JSON/core/view/version/`. Une réponse JSON contenant la version valide la disponibilité. Une demande de clé ou un refus confirme seulement que l’API répond. Pour tout appel authentifié, injecter la clé depuis un secret local sans l’écrire dans le job ni sa console.
- **Commande de vérification indépendante.** Sur Linux, dans un répertoire temporaire accessible en écriture à l’utilisateur du conteneur, créer une page `index.html` et servir ce répertoire sur la boucle locale avec `python3 -m http.server 8000 --bind 127.0.0.1`. Dans un second terminal, depuis ce répertoire, exécuter un scan de référence à règles passives. Le conteneur utilise le réseau de l’hôte pour atteindre cette cible locale.

```sh
docker run --rm --network host -v "$PWD:/zap/wrk:rw" ghcr.io/zaproxy/zaproxy:stable \
  zap-baseline.py -t http://127.0.0.1:8000/ -r zap.html -J zap.json
```

- **Rapport et réussite.** Les rapports HTML et JSON listent les alertes. Le code 0 correspond à l’absence d’échec ou d’avertissement selon la politique baseline, 1 à un échec, 2 à des avertissements et 3 à une autre erreur. Vérifier la présence de la cible dans le rapport et arrêter le serveur de test. Pour Jenkins, définir les règles bloquantes, archiver les rapports et importer le format pris en charge dans DefectDojo. [Configuration du daemon](../docker-compose.yml) · [Image](../owasp-zap/Dockerfile) · [Documentation du scan baseline](https://www.zaproxy.org/docs/docker/baseline-scan/)

## DefectDojo · import et suivi

- **Prérequis et entrée.** DefectDojo initialisé, produit, engagement actif, compte autorisé et rapport Trivy JSON compatible. Pour une automatisation ultérieure, créer un jeton API à droits restreints.
- **Configuration et commande.** Dans l’engagement, ouvrir **Import Scan Results**, sélectionner **Trivy Scan**, choisir `trivy-image.json` et valider. Pour automatiser, utiliser la requête multipart `POST /api/v2/import-scan/` décrite par le schéma API de l’instance. Transmettre le jeton via les credentials Jenkins et vérifier les champs obligatoires de cette version. Un réimport du même flux se configure sur le test existant.
- **Rapport et réussite.** Un test rattaché à l’engagement et des constats consultables. Vérifier que le type de parseur, le nombre de constats et l’artefact cible sont cohérents avec le rapport, puis effectuer un réimport contrôlé pour observer la déduplication. Une réponse HTTP réussie doit être complétée par le contrôle du résultat du traitement. Pour tester le connecteur SonarQube séparément, créer une configuration d’outil SonarQube dans DefectDojo avec l’URL `http://sonarqube:9000/api` et un jeton ayant accès au projet. Vérifier la connexion puis contrôler la présence des constats dans l’engagement après import.
- **Vérification locale.** Suivre l’initialisation du [guide](installation.md#services-optionnels), sélectionner le rapport produit lors du test Trivy et vérifier le résultat dans l’interface. [Services et réseaux](../docker-compose.yml) · [Chargement des secrets](../dojo/load-secrets.sh)

## Cosign · signature et vérification

- **Prérequis et entrée.** Cosign 3.1.4, un registre de test avec une image publiée et référencée par digest, droits de lecture et d’écriture, et une paire de clés de test. Utiliser un répertoire hors dépôt et générer la paire avec `cosign generate-key-pair`.
- **Configuration et commandes.** Créer `reports/` avec `mkdir -p reports`. Pointer `IMAGE_DIGEST` sur l’image et utiliser le même digest pour signer et vérifier.

```sh
cosign sign --key cosign.key "$IMAGE_DIGEST"
cosign verify --key cosign.pub "$IMAGE_DIGEST" > reports/cosign-verification.json
```

- **Rapport et réussite.** La signature est stockée dans le registre. Conserver le JSON de vérification et exiger un code nul avec la clé publique attendue avant toute promotion de l’image.
- **Vérification locale.** Utiliser un registre de test et vérifier le même digest avec la bonne clé, puis avec une autre paire publique de test. La seconde vérification doit échouer. [Intégration du binaire](../jenkins/Dockerfile)

## Infrastructure et secrets

| Contrôle | Entrée et configuration | Vérification locale et résultat attendu |
|---|---|---|
| Segmentation et réduction des privilèges | Réseaux internes, retrait des capacités, `no-new-privileges`, utilisateurs dédiés, systèmes de fichiers en lecture seule selon les services | `docker compose config --quiet`, puis inspecter localement les réseaux et les options de sécurité des conteneurs démarrés. Contrôler les accès positifs et négatifs depuis les seuls services de ce clone. |
| Filtrage Squid | Liste de destinations HTTPS par adresse source et refus global | Depuis Jenkins, comparer `curl -sS -o /dev/null --proxy http://egress-proxy:3128 https://github.com/` et la même requête vers `https://example.org/`. Vérifier les statuts dans les journaux Squid. |
| Filtrage Nginx | Hôtes virtuels, réponse de santé et limite par IP sur les routes de connexion | `curl -fsS http://127.0.0.1:8081/healthz` doit réussir. Un hôte inconnu hors `/healthz` doit voir sa connexion fermée. Sur l’instance locale uniquement, utiliser la [checklist historique](../01_docs/checklist.md) en adaptant les noms d’hôte pour observer la limite `429`. |
| Secrets par fichiers | Montages `/run/secrets` et credentials Jenkins | Vérifier la présence et la lisibilité avec `test -r` dans le conteneur sans lire la valeur. Vérifier à l’inverse l’absence du montage dans un conteneur sans besoin d’accès. |

[Compose](../docker-compose.yml) · [Nginx](../nginx/conf.d/default.conf) · [Squid](../squid/squid.conf) · [Secrets](secrets.md)
