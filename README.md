# Docker Security Pipeline

Plateforme de sécurité applicative sous Docker Compose. Jenkins et SonarQube servent à expérimenter l’analyse statique et le Quality Gate. Nginx expose les interfaces sur la boucle locale, Squid filtre les sorties et DefectDojo fournit une interface de suivi des résultats. OWASP ZAP est disponible sous un profil optionnel.

1. [Installer la plateforme et lancer un premier build](docs/installation.md)
2. [Consulter l’état réel et les preuves disponibles](docs/etat-des-lieux.md)
3. [Voir l’architecture réseau et le déroulement Jenkins](docs/architecture.md)
4. [Vérifier les contrôles de sécurité](docs/controles.md)
5. [Créer et gérer les secrets locaux](docs/secrets.md)

Les anciens guides et diagrammes de `01_docs/` décrivent des versions antérieures ou la cible du projet. La configuration de référence est [docker-compose.yml](docker-compose.yml).

Pour réutiliser le pipeline fourni sur un autre dépôt, suivre le [guide de personnalisation Jenkins](docs/jenkins.md).

## Dossier d’architecture

- [Topologie Docker, zones de confiance, flux et ACL](docs/reseau.md)
- [Détection Jenkins et centralisation DefectDojo](docs/detection.md)
- [Architecture globale et déroulement du pipeline](docs/architecture.md)

Les documents distinguent le comportement prévu par les fichiers du dépôt et les observations historiques. Le périmètre des preuves figure dans l’[état des lieux](docs/etat-des-lieux.md).

Les [référentiels de sécurité appliqués au projet](docs/referentiels.md) relient les choix de configuration et de pipeline aux recommandations Docker, ANSSI, CIS, NIST et OWASP. Ils incluent un parcours pédagogique en français.
