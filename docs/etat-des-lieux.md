# État des lieux du pipeline

Le dépôt fournit une plateforme Docker Compose pour expérimenter des contrôles DevSecOps. L’intégration continue et la livraison continue (CI/CD) de bout en bout exigent encore un dépôt applicatif, un job déclenché sur commit et une politique de promotion d’image.

| Composant | État et preuve |
|---|---|
| Jenkins et Git | **Exécutés historiquement.** Le build visible dans les captures a franchi les étapes Checkout SCM et Checkout. Le job est configuré dans l’interface ou le dépôt applicatif. Le [Jenkinsfile réutilisable](../Jenkinsfile) adapte le pipeline fourni par le mainteneur. [Capture Jenkins](../01_docs/Jenkins/assets/11.png) · [Plugins](../jenkins/plugins.txt) |
| SonarQube et Quality Gate | **Analyse exécutée historiquement.** Jenkins montre l’étape d’analyse terminée, puis le statut de tâche `IN_PROGRESS` pendant l’attente du gate. Le tableau de bord contient des résultats. **Blocage configuré dans l’exemple** avec `abortPipeline: true`. La capture ne donne pas le statut final du gate ou du build. [Jenkins](../01_docs/Jenkins/assets/11.png) · [Résultats SonarQube](../01_docs/Jenkins/assets/10.png) · [Exemple de pipeline](installation.md#premier-build-et-résultats) |
| PostgreSQL | **Configuré.** Base SonarQube, healthcheck `pg_isready`, secret monté et aucun port hôte. DefectDojo partage cette instance via un rôle et une base propres à créer. [Compose](../docker-compose.yml) · [Guide](installation.md#services-optionnels) |
| Docker Compose, Nginx et Squid | **Configurés.** Nginx publie deux ports sur la boucle locale, vérifie l’hôte et limite les requêtes de connexion. Squid filtre les sorties vers une liste autorisée. Le rendu Compose a été **exécuté** avec et sans le profil de sécurité. [Compose](../docker-compose.yml) · [Nginx](../nginx/conf.d/default.conf) · [Squid](../squid/squid.conf) · [Checklist manuelle](../01_docs/checklist.md) |
| Hadolint | **Installé par la recette de l’image Jenkins.** Une étape de lint et d’archivage figure dans le [Jenkinsfile](../Jenkinsfile). [Dockerfile Jenkins](../jenkins/Dockerfile) |
| Trivy | **Installé par la recette de l’image Jenkins.** Archive vérifiée lors de la construction. Le serveur, le scan d’images restent **prévus** dans le flux Jenkins. Le Jenkinsfile fourni exécute Trivy en mode filesystem sur le dépôt. Le Dockerfile Trivy est autonome et le Compose actif ne déclare aucun service `trivy-server`. [Image Jenkins](../jenkins/Dockerfile) · [Dockerfile Trivy](../trivy/Dockerfile) · [Compose](../docker-compose.yml) |
| OWASP ZAP | **Configuré** en daemon optionnel sur le réseau `scan`, port interne 8090, avec clé d’API. Le test de version est documenté. Analyse passive et rapports configurés dans le [Jenkinsfile](../Jenkinsfile). [Compose](../docker-compose.yml) · [Test documenté](../01_docs/ZAP/README.md) |
| DefectDojo et Valkey | **Configurés.** Initialisation, serveur web, tâches Celery et broker déclarés. La capture locale de configuration du connecteur SonarQube montre un formulaire. Un import consommé et un constat suivi restent à prouver. [Compose](../docker-compose.yml) · [Chargement des secrets](../dojo/load-secrets.sh) |
| Cosign | **Installé par la recette de l’image Jenkins.** La vérification d’une signature existante est configurable dans le Jenkinsfile. La signature d’une nouvelle image reste **prévue**. [Dockerfile Jenkins](../jenkins/Dockerfile) |
| Cloudflare, Harbor, Vault et supervision | **Déploiement externe ou cible.** Les anciens diagrammes mentionnent aussi Checkov, Prometheus, Grafana et Falco. [Architecture historique](../01_docs/architecture.md#architecture-cible) |

## Validation depuis une copie propre

La validation utilise une copie temporaire des sources à publier, sans volumes applicatifs préexistants pour le socle, sans `.env` de travail et avec six nouveaux secrets générés selon le guide. Le démon de test est Docker Engine 29.10.1, avec Compose v5.8.0. L’hôte avait déjà une valeur `vm.max_map_count` de 1048576 et un réseau Compose `scan` vide. Le test réutilise ce réseau et ne démarre pas le conteneur ZAP préexistant.

| Commande | Résultat |
|---|---|
| Bloc de création de `.env` et des secrets du guide | Six fichiers générés localement. |
| `docker compose config --quiet` et `docker compose --profile security-tools config --quiet` | Codes de sortie 0. |
| Démarrage du socle depuis la copie propre | Cinq services sains, Nginx `/healthz` répond `ok`, SonarQube répond `UP`. Le test utilisait temporairement des noms locaux différents de ceux du dépôt. |
| `nginx -t`, versions des outils Jenkins et essai Squid | Configuration Nginx valide. Hadolint, Trivy et Cosign exécutables. Squid a répondu `CONNECT 200` pour GitHub et `CONNECT 403` pour example.org. |
| Webhook SonarQube vers Jenkins interne | Adresse privée refusée par SonarQube. Le Jenkinsfile interroge directement le Quality Gate. |

Le Jenkinsfile généralisé reste à exécuter dans un job Jenkins. Les preuves du pipeline historique documentent le déploiement d’origine.
