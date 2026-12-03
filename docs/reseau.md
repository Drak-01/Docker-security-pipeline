# Topologie réseau et frontières de confiance

**CONFIRMÉ PAR LA CONFIGURATION.** La référence est [docker-compose.yml](../docker-compose.yml). Les neuf réseaux portent le préfixe `docker-security-pipeline_`. Les sous-réseaux marqués « automatiques » sont attribués par Docker. Le [fichier de sauvegarde](../docker-compose.bak.yml) contient notamment `trivy-server`, absent de la configuration active.

Les noms de domaine propres à l’instance sont anonymisés sous `your-domain.example` dans les diagrammes et les tableaux.

| Réseau | Sous-réseau | Membres | Frontière |
|---|---|---|---|
| edge | 172.31.250.0/24 | nginx-pipeline | Bridge exposant les interfaces sur la boucle locale |
| ci | Automatique | nginx-pipeline, Jenkins, SonarQube | Interne, applications CI |
| tools | Automatique | Jenkins | Interne, réservé aux outils |
| proxy | 172.31.251.0/24, plage dynamique 172.31.251.128/25 | Squid .2, Jenkins .10, ZAP .40, SonarQube .50 | Interne, accès au proxy |
| db | Automatique | SonarQube, PostgreSQL | Interne, accès à la base SonarQube |
| egress | Automatique | Squid | Bridge de sortie |
| scan | 172.31.252.0/24 | Jenkins .10, ZAP .2 | Interne, API et proxy ZAP |
| dd_front | Automatique | Jenkins, nginx-pipeline, dojo-nginx, dojo-uwsgi | Interne, accès web et imports |
| dd_back | Automatique | SonarQube, PostgreSQL, dojo-uwsgi, dojo-initializer, dojo-celerybeat, dojo-celeryworker, dojo-valkey | Interne, traitement et données |

Les services multiréseaux sont Jenkins, nginx-pipeline, SonarQube, PostgreSQL, Squid, dojo-uwsgi et ZAP. ZAP appartient aux réseaux indiqués lorsque le profil `security-tools` est activé. Les liens du diagramme indiquent une appartenance, sans garantie de filtrage entre membres.

```mermaid
flowchart LR
    J[Jenkins] --- CI[ci]
    J --- T[tools]
    J --- F[dd_front]
    J --- X[proxy]
    J --- SC[scan]
    N[Nginx] --- E[edge]
    N --- CI
    N --- F
    S[SonarQube] --- CI
    S --- DB[db]
    S --- B[dd_back]
    S --- X
    P[PostgreSQL] --- DB
    P --- B
    Q[Squid] --- X
    Q --- EG[egress]
    Z[ZAP] --- X
    Z --- SC
    D[dojo-nginx] --- F
    U[dojo-uwsgi] --- F
    U --- B
    W[Initializer, Celery, Valkey] --- B
```

## Flux entrants

**CONFIRMÉ PAR LA CONFIGURATION.** Les volumes et ports hôte sont définis dans Compose. Le routage par en-tête Host, la limite de débit et la confiance accordée à `CF-Connecting-IP` proviennent de [Nginx](../nginx/conf.d/default.conf). Le tunnel décrit dans [les archives](../01_docs/architecture.md) dépend d’une configuration externe.

```mermaid
flowchart LR
    H[Client local ou tunnel externe] -->|"127.0.0.1:8081 → 80"| A[Nginx port 80]
    H -->|"127.0.0.1:8082 → 8082"| B[Nginx port 8082]
    A -->|"jenkins.your-domain.example"| J[Jenkins :8080]
    A -->|"dojo.your-domain.example"| D[dojo-nginx :8080]
    B -->|"sonar.your-domain.example"| S[SonarQube :9000]
    A -->|"GET /healthz sur hôte par défaut"| UP[200]
    A -->|"Autre chemin avec Host inconnu"| DROP[444]
    B -->|"Host inconnu"| DROP
```

## Flux sortants et ACL

**CONFIRMÉ PAR LA CONFIGURATION.** [Squid](../squid/squid.conf) écoute sur `172.31.251.2:3128`. Dans l’ordre, les ACL refusent les ports hors 443, les tunnels CONNECT hors 443, les plages IPv4 privées, de boucle locale et link-local déclarées, puis les requêtes de gestion. Les autorisations par source et destination suivent. Toute demande restante est refusée.

```mermaid
flowchart LR
    J[Jenkins .10] --> P[Squid :3128]
    S[SonarQube .50] --> P
    Z[ZAP .40] --> P
    P --> A[Contrôles port, destination et source]
    A -->|"ACL correspondante"| I[Destinations autorisées :443 via egress]
    A -->|"Refus prioritaire ou absence de règle"| D[Refus]
```

| Source sur proxy | Destinations autorisées | Particularité |
|---|---|---|
| Jenkins .10 | `.jenkins.io`, `.jenkins-ci.org`, `github.com`, `api.github.com`, `raw.githubusercontent.com`, `objects.githubusercontent.com`, `release-assets.githubusercontent.com`, `repo1.maven.org`, `ghcr.io`, `pkg-containers.githubusercontent.com`, `mirror.gcr.io`, `fulcio.sigstore.dev`, `rekor.sigstore.dev`, `tuf-repo-cdn.sigstore.dev` | Règles CONNECT explicites pour `binaries.sonarsource.com` et `sonar.your-domain.example`. `mirror.gcr.io` apparaît aussi dans une règle CONNECT dédiée. |
| SonarQube .50 | `api.github.com`, `github.com`, `jenkins.your-domain.example` | CONNECT explicite pour `jenkins.your-domain.example` |
| ZAP .40 | `your-domain.example`, `www.your-domain.example` | Doit être adapté pour une autre cible externe |
| Trivy .20 et Cosign .30 | Trivy vers le groupe `dst_ghcr`. Cosign vers `dst_ghcr` et `dst_sigstore`. | Aucun conteneur actif n’emploie ces adresses dans Compose. Les binaires exécutés dans Jenkins utilisent sa source. |

## Communications internes

```mermaid
flowchart LR
    J[Jenkins] -->|"ci · analyse et statut :9000"| S[SonarQube]
    J -->|"scan · API et proxy :8090"| Z[ZAP]
    J -->|"dd_front · import :8080"| D[dojo-nginx]
    D -->|"dd_front · alias uwsgi"| U[dojo-uwsgi]
    S -->|"db · :5432"| P[PostgreSQL]
    U -->|"dd_back · :5432"| P
    W[Initializer et Celery] -->|"dd_back · :5432"| P
    U -->|"dd_back · :6379"| V[Valkey]
    W -->|"dd_back · broker Celery :6379"| V
```

| Source | Destination | Réseau et port | Usage et qualification |
|---|---|---|---|
| Hôte | nginx-pipeline | edge, TCP 8081 → 80 et 8082 → 8082 par défaut | Publication sur 127.0.0.1 uniquement. **CONFIRMÉ PAR LA CONFIGURATION.** |
| nginx-pipeline | Jenkins, SonarQube | ci, TCP 8080 et 9000 | Interfaces HTTP. **CONFIRMÉ PAR LA CONFIGURATION.** |
| nginx-pipeline et Jenkins | dojo-nginx | dd_front, TCP 8080 | Interface web via Nginx et réimport direct Jenkins. **CONFIRMÉ PAR LE CODE** et la configuration. |
| Jenkins | SonarQube | ci, TCP 9000 | Soumission, interrogation du gate, export des problèmes. **CONFIRMÉ PAR LE CODE** et la configuration. |
| Jenkins | ZAP | scan, TCP 8090 | API à clé et trafic de test proxifié. **CONFIRMÉ PAR LE CODE** et la configuration. |
| dojo-nginx | dojo-uwsgi | dd_front, protocole uWSGI | Alias `uwsgi` déclaré. Le port 3031 attendu dépend de l’image, dont la configuration interne est absente du dépôt. **DÉDUIT DE L’ARCHITECTURE.** |
| SonarQube | PostgreSQL | db, TCP 5432 | JDBC, rôle SonarQube. Un réseau commun existe également via dd_back. **CONFIRMÉ PAR LA CONFIGURATION.** |
| Initializer, uWSGI et Celery | PostgreSQL | dd_back, TCP 5432 | Base DefectDojo, rôle dédié. **CONFIRMÉ PAR LA CONFIGURATION.** |
| Services Django et Celery | Valkey | dd_back, TCP 6379 | URL du broker Redis déclarée dans l’environnement partagé. **CONFIRMÉ PAR LA CONFIGURATION.** |
| Jenkins, SonarQube, ZAP | Squid | proxy, TCP 3128 | Clients applicatifs HTTP(S). **CONFIRMÉ PAR LA CONFIGURATION.** |
| Squid | Services HTTPS externes | egress, TCP 443 | Destinations par ACL. **CONFIRMÉ PAR LA CONFIGURATION.** |
| SonarQube | Jenkins | ci, TCP 8080 ou URL publique via Squid | Possibilité historique de webhook. Le Jenkinsfile actuel utilise le polling. **DÉDUIT DE L’ARCHITECTURE.** |
| Jenkins | Agents distants | Port 50000 exposé par l’image Jenkins selon ses réglages | Aucun port hôte déclaré dans Compose pour ce mécanisme. Écoute effective **NON VÉRIFIÉE EN EXÉCUTION**. |

Les ports 5432, 6379, 8090 et 3128 ne sont pas publiés sur l’hôte par le Compose actif. Un port interne peut être accessible à tout autre membre de son réseau si un service l’écoute et que ses propres restrictions l’autorisent.

## Risques et limites

- **DÉDUIT DE L’ARCHITECTURE.** Un processus compromis sur un service multiréseau peut tenter de relayer des requêtes entre ses zones. PostgreSQL et SonarQube partagent `dd_back` avec DefectDojo et Jenkins partage `dd_front` avec uWSGI. L’appartenance au réseau permet une tentative de connexion, indépendamment des flèches documentées.
- **DÉDUIT DE L’ARCHITECTURE.** Squid filtre les clients qui l’utilisent. Le bridge `edge` de Nginx, les téléchargements du démon Docker et les accès depuis l’hôte relèvent d’autres chemins. Une ACL de source IP ne confère pas une identité cryptographique au client.
- **DÉDUIT DE L’ARCHITECTURE.** Les services autorisés sur des domaines partagés peuvent accéder à des ressources de plusieurs organisations. Les ACL présentées filtrent des domaines et ports. La validation exhaustive de tous les chemins IPv4 et IPv6, des redirections et de la résolution DNS demeure **NON VÉRIFIÉE EN EXÉCUTION**.
- **DÉDUIT DE L’ARCHITECTURE.** Les en-têtes transférés et `CF-Connecting-IP` influencent l’identité et le schéma vus en amont. La confiance accordée au sous-réseau `edge` rend sa composition importante. Les appels d’API internes Jenkins–DefectDojo et Jenkins–ZAP sont en HTTP.
- **RECOMMANDATION D’AMÉLIORATION.** Qualifier plus tard chaque flux autorisé et refusé, y compris l’accès direct potentiel depuis nginx-pipeline, la limitation par IP effective et la séparation des rôles PostgreSQL.
