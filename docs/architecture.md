# Architecture

La [cartographie réseau](reseau.md) détaille les frontières, les ACL et la matrice des communications. La [cartographie du moteur de détection](detection.md) décrit les conditions par étape, les rapports et la centralisation DefectDojo.

## Services, réseaux et flux applicatifs configurés

![jenkins flow](../assets/jenkinsflow.png)


Les traits pointillés indiquent des usages manuels ou des intégrations à ajouter. Les flèches représentent les flux applicatifs. L’appartenance à un réseau Docker partagé permet aussi d’autres connexions entre ses membres si un service y écoute. SonarQube appartient à `dd_back` en plus de `ci`, `db` et `proxy`. Le fichier Compose déclare sept réseaux internes. `edge` et `egress` sont des réseaux bridge avec sortie possible. Le port uWSGI provient de la configuration de l’image DefectDojo attendue et reste à confirmer en exécution.

Nginx route par nom d’hôte, refuse les hôtes inconnus et limite les tentatives de connexion. Squid autorise les sorties vers une liste de destinations par adresse source et refuse les autres demandes, y compris les plages privées IPv4 déclarées dans sa configuration. Les téléchargements d’images par le démon Docker suivent la configuration de l’hôte. Le tunnel Cloudflare décrit dans les anciennes notes relève d’un déploiement externe. [Compose](../docker-compose.yml) · [Nginx](../nginx/conf.d/default.conf) · [Squid](../squid/squid.conf)

## Ordre des étapes Jenkins

![jenkins flow](../assets/architecture.png)

Hadolint, Cosign, Trivy, ZAP et les imports sont gérés comme étapes pouvant rendre le build instable. Trivy signale les constats sans bloquer. Le Quality Gate SonarQube fait échouer le build en cas de refus. [Jenkinsfile](../Jenkinsfile) · [Paramètres et rapports](jenkins.md)
