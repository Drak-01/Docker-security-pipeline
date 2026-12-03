# Architecture

La [cartographie réseau](reseau.md) détaille les frontières, les ACL et la matrice des communications. La [cartographie du moteur de détection](detection.md) décrit les conditions par étape, les rapports et la centralisation DefectDojo.

## Services, réseaux et flux applicatifs configurés

```mermaid
flowchart LR
    Client["Hôte local"]
    N["Nginx"]
    J["Jenkins"]
    S["SonarQube"]
    P["PostgreSQL"]
    E["Squid • 172.31.251.2"]
    Z["ZAP • profil security-tools"]
    D["DefectDojo Nginx"]
    U["DefectDojo uWSGI"]
    W["Initializer et Celery"]
    V["Valkey"]
    I["Destinations HTTPS autorisées"]
    Client -->|"edge • 127.0.0.1:8081 → 80 / 8082 → 8082"| N
    N -->|"ci • Jenkins :8080"| J
    N -->|"ci • SonarQube :9000"| S
    J -->|"ci • analyse :9000"| S
    S -.->|"ci • webhook historique :8080"| J
    S -->|"db • :5432"| P
    N -->|"dd_front • :8080"| D
    J -.->|"dd_front • import prévu :8080"| D
    D -->|"dd_front • uWSGI :3031"| U
    U -->|"dd_back • SQL :5432"| P
    W -->|"dd_back • SQL :5432"| P
    U -->|"dd_back • broker :6379"| V
    W -->|"dd_back • broker :6379"| V
    J -.->|"scan • API ZAP :8090"| Z
    J -->|"proxy • :3128"| E
    S -->|"proxy • :3128"| E
    Z -->|"proxy • :3128, liste autorisée"| E
    E -->|"egress • :443 selon ACL"| I
    J --- T["tools • réseau interne, Jenkins seul"]
    Z -.-> A["Cible de test autorisée • à ajouter au réseau scan"]
```

Les traits pointillés indiquent des usages manuels ou des intégrations à ajouter. Les flèches représentent les flux applicatifs. L’appartenance à un réseau Docker partagé permet aussi d’autres connexions entre ses membres si un service y écoute. SonarQube appartient à `dd_back` en plus de `ci`, `db` et `proxy`. Le fichier Compose déclare sept réseaux internes. `edge` et `egress` sont des réseaux bridge avec sortie possible. Le port uWSGI provient de la configuration de l’image DefectDojo attendue et reste à confirmer en exécution.

Nginx route par nom d’hôte, refuse les hôtes inconnus et limite les tentatives de connexion. Squid autorise les sorties vers une liste de destinations par adresse source et refuse les autres demandes, y compris les plages privées IPv4 déclarées dans sa configuration. Les téléchargements d’images par le démon Docker suivent la configuration de l’hôte. Le tunnel Cloudflare décrit dans les anciennes notes relève d’un déploiement externe. [Compose](../docker-compose.yml) · [Nginx](../nginx/conf.d/default.conf) · [Squid](../squid/squid.conf)

## Ordre des étapes Jenkins

```mermaid
flowchart TD
    C["Commit du dépôt applicatif"] --> J["Job Jenkins configuré depuis Git"]
    J --> H["Checkout puis Hadolint"]
    H --> V["Cosign Verify si une image est renseignée"]
    V --> T["Trivy filesystem"]
    T --> Z["ZAP passif si une cible est renseignée"]
    Z --> S["SonarScanner si une clé projet est renseignée"]
    S --> Q{"Quality Gate interrogé par le scanner"}
    Q -->|"Refus, erreur ou délai dépassé"| F["Échec du build"]
    Q -->|"OK ou étape SonarQube désactivée"| R["Statut Jenkins"]
    H -.-> A["Rapports archivés dans Jenkins"]
    V -.-> A
    T -.-> A
    Z -.-> A
    S -.-> A
    A -.->|"Rapports compatibles si activé"| D["DefectDojo"]
```

Hadolint, Cosign, Trivy, ZAP et les imports sont gérés comme étapes pouvant rendre le build instable. Trivy signale les constats sans bloquer. Le Quality Gate SonarQube fait échouer le build en cas de refus. [Jenkinsfile](../Jenkinsfile) · [Paramètres et rapports](jenkins.md)
