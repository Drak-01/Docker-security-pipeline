# Utiliser le Jenkinsfile dans un autre projet

Copier le [Jenkinsfile](../Jenkinsfile) dans le dépôt applicatif et créer un job **Pipeline script from SCM** ou **Multibranch Pipeline**. Utiliser un agent équipé de Git, curl, jq, Hadolint, Trivy et Cosign. L’image Jenkins de ce projet fournit les outils de contrôle. Installer les plugins déclarés dans [plugins.txt](../jenkins/plugins.txt).

Le premier lancement charge les paramètres du Jenkinsfile. Utiliser ensuite **Build with Parameters** pour activer et personnaliser les contrôles.

| Contrôle | Configuration | Résultat |
|---|---|---|
| Hadolint | Automatique sur les fichiers `Dockerfile*`. Le seuil est défini dans l’étape. | Rapport JSON archivé. Une erreur de lint rend le build instable. |
| Cosign | Renseigner `COSIGN_IMAGE` avec une référence par digest, puis `COSIGN_IDENTITY` et `COSIGN_ISSUER` selon la politique de provenance du projet. | Vérification d’une signature keyless existante et rapport JSON. Un échec rend le build instable. |
| Trivy | Le scan du dépôt est automatique, avec un filtre HIGH et CRITICAL. Adapter le miroir de la base si nécessaire. | Rapport JSON de vulnérabilités et secrets. Les constats sont archivés sans blocage. Une erreur d’exécution rend le build instable. |
| ZAP | Démarrer le daemon, renseigner une cible de test autorisée dans `ZAP_TARGET` et créer le credential **Secret text** `zap-api-key`. Adapter `ZAP_URL` dans le Jenkinsfile si nécessaire. Réserver un daemon à ce job car l’étape ouvre une nouvelle session ZAP. | Analyse passive du trafic de la requête, rapports HTML, JSON et XML. Une alerte High ou une erreur d’exécution rend le build instable. |
| SonarQube | Configurer l’installation serveur `SonarQube` et l’outil `SonarScanner` dans Jenkins. Renseigner `SONAR_PROJECT_KEY` et `SONAR_SOURCES`. | Le scanner attend le Quality Gate pendant 300 secondes. Un échec d’analyse ou du gate arrête le build. L’export JSON récupère jusqu’à 500 problèmes ouverts. |
| DefectDojo | Activer `ENABLE_DOJO`, renseigner le type de produit, le produit et l’engagement, puis créer le credential **Secret text** `dojo-api-key`. Adapter `DOJO_URL` dans le Jenkinsfile si nécessaire. | Réimport des rapports compatibles dans des tests aux titres stables. Utiliser un produit et un engagement distincts par application pour isoler le suivi. |

Configurer les droits Jenkins et la rétention des artefacts avant de lancer un scan de secrets. Les rapports peuvent contenir des données sensibles. Pour une cible ZAP située hors des réseaux Docker, adapter la liste d’autorisation de Squid au domaine de test choisi.
