# État des lieux du pipeline

Le dépôt fournit une plateforme Docker Compose pour expérimenter des contrôles DevSecOps. L’intégration continue et la livraison continue (CI/CD) de bout en bout exigent encore un dépôt applicatif, un job déclenché sur commit et une politique de promotion d’image.

| Composant | État et preuve |
|---|---|
| Jenkins et Git | **Exécutés historiquement.** Le build visible dans les captures a franchi les étapes Checkout SCM et Checkout. Le job est configuré dans l’interface ou le dépôt applicatif. Le [Jenkinsfile réutilisable](../Jenkinsfile) adapte le pipeline fourni par le mainteneur. [Capture Jenkins](../01_docs/Jenkins/assets/11.png) · [Plugins](../jenkins/plugins.txt) |
| SonarQube et Quality Gate | **Analyse exécutée historiquement.** Jenkins montre l’étape d’analyse terminée, puis le statut de tâche `IN_PROGRESS` pendant l’attente du gate. Le tableau de bord contient des résultats. L’exemple historique utilise `abortPipeline: true`. Le Jenkinsfile actuel demande au scanner d’attendre le verdict. La capture ne donne pas le statut final du gate ou du build. [Jenkins](../01_docs/Jenkins/assets/11.png) · [Résultats SonarQube](../01_docs/Jenkins/assets/10.png) · [Exemple de pipeline](installation.md#premier-build-et-résultats) |
| PostgreSQL | **Configuré.** Base SonarQube, healthcheck `pg_isready`, secret monté et aucun port hôte. DefectDojo partage cette instance via un rôle et une base propres à créer. [Compose](../docker-compose.yml) · [Guide](installation.md#services-optionnels) |
| Docker Compose, Nginx et Squid | **Configurés.** Nginx publie deux ports sur la boucle locale, vérifie l’hôte et limite les requêtes de connexion. Squid filtre les sorties vers une liste autorisée. Les règles sont déclarées. Leur efficacité est **NON VÉRIFIÉE EN EXÉCUTION** dans cette analyse. [Compose](../docker-compose.yml) · [Nginx](../nginx/conf.d/default.conf) · [Squid](../squid/squid.conf) · [Checklist manuelle](../01_docs/checklist.md) |
| Hadolint | **Installé par la recette de l’image Jenkins.** Une étape de lint et d’archivage figure dans le [Jenkinsfile](../Jenkinsfile). [Dockerfile Jenkins](../jenkins/Dockerfile) |
| Trivy | **Installé par la recette de l’image Jenkins.** La recette prévoit la vérification de la somme de contrôle de l’archive. Le mode serveur et le scan d’images restent des extensions possibles. Le Jenkinsfile fourni exécute Trivy en mode filesystem sur le dépôt. Le Dockerfile Trivy est autonome et le Compose actif ne déclare aucun service `trivy-server`. [Image Jenkins](../jenkins/Dockerfile) · [Dockerfile Trivy](../trivy/Dockerfile) · [Compose](../docker-compose.yml) |
| OWASP ZAP | **Configuré** en daemon optionnel sur le réseau `scan`, port interne 8090, avec clé d’API. Le test de version est documenté. Analyse passive et rapports configurés dans le [Jenkinsfile](../Jenkinsfile). [Compose](../docker-compose.yml) · [Test documenté](../01_docs/ZAP/README.md) |
| DefectDojo et Valkey | **Configurés.** Initialisation, serveur web, tâches Celery et broker déclarés. La capture locale de configuration du connecteur SonarQube montre un formulaire. Un import consommé et un constat suivi restent à prouver. [Compose](../docker-compose.yml) · [Chargement des secrets](../dojo/load-secrets.sh) |
| Cosign | **Installé par la recette de l’image Jenkins.** La vérification d’une signature existante est configurable dans le Jenkinsfile. La signature d’une nouvelle image reste **prévue**. [Dockerfile Jenkins](../jenkins/Dockerfile) |
| Cloudflare, Harbor, Vault et supervision | **Déploiement externe ou cible.** Les anciens diagrammes mentionnent aussi Checkov, Prometheus, Grafana et Falco. [Architecture historique](../01_docs/architecture.md#architecture-cible) |

## Qualification des constats

| Statut | Périmètre |
|---|---|
| **CONFIRMÉ PAR LE CODE** | Comportement écrit dans le Jenkinsfile ou un script. |
| **CONFIRMÉ PAR LA CONFIGURATION** | Déclaration dans Compose, un Dockerfile, Nginx ou Squid. |
| **CONFIRMÉ PAR UNE PREUVE D’EXÉCUTION EXISTANTE** | Fait directement visible dans une preuve du dépôt. |
| **DÉDUIT DE L’ARCHITECTURE** | Possibilité ou risque inféré des configurations et des frontières de confiance. |
| **NON VÉRIFIÉ EN EXÉCUTION** | Comportement effectif restant à qualifier. |
| **RECOMMANDATION D’AMÉLIORATION** | Mesure proposée pour un travail futur. |

La [capture Jenkins](../01_docs/Jenkins/assets/11.png) montre le checkout et l’analyse SonarQube terminés, puis une tâche en attente pendant l’étape Quality Gate. La [capture SonarQube](../01_docs/Jenkins/assets/10.png) montre un tableau de résultats. Ces observations sont **CONFIRMÉES PAR UNE PREUVE D’EXÉCUTION EXISTANTE** pour le pipeline historique. Le statut final et la capacité du Jenkinsfile généralisé à bloquer ou à centraliser les rapports restent **NON VÉRIFIÉS EN EXÉCUTION**.

**Points à qualifier ultérieurement.** Respect des ACL, accessibilité effective des interfaces, exécution de chaque étape conditionnelle, blocage sur gate refusé, compatibilité des parseurs DefectDojo et comportement des réimports. Voir les [risques réseau](reseau.md#risques-et-limites), la [centralisation](detection.md#centralisation-des-résultats-dans-defectdojo) et les [actions de publication relatives aux secrets](secrets.md#audit-et-actions-avant-publication).
