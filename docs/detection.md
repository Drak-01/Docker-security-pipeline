# Moteur de détection et centralisation

**CONFIRMÉ PAR LE CODE.** Cette cartographie décrit le [Jenkinsfile à la racine](../Jenkinsfile). Les [commandes de contrôle et exemples indépendants](controles.md) servent de référence. Un exemple local de scan d’image Trivy ou de signature Cosign ne constitue pas une étape du pipeline.

| Étape | Déclenchement et cible | Détection et résultat | Statut Jenkins et réseau |
|---|---|---|---|
| Checkout | Par défaut, sources du SCM | Workspace alimenté par `checkout scm` | Une erreur arrête le job. Réseau vers le SCM, selon l’URL et les credentials. |
| Hadolint | Par défaut, `Dockerfile*` hors `.git` et `node_modules` | Agrège les diagnostics JSON dans `hadolint-reports/hadolint.json`. Hadolint collecte avec `--no-fail`, puis jq recherche le niveau `error`. | Une erreur de lint rend le build instable et empêche l’import de cette étape. Analyse hors réseau, sauf réimport. |
| Cosign | `COSIGN_IMAGE` renseignée, référence par digest SHA-256 | Vérification keyless de la signature existante avec identité et émetteur OIDC attendus. Archive `cosign-verification.json`. | Une vérification en échec rend le build instable. Accès au registre et aux services Sigstore selon le chemin de vérification. Aucune commande de signature. |
| Trivy | Par défaut, système de fichiers du dépôt | `trivy fs`, scanners `vuln,secret`, filtre HIGH/CRITICAL, `trivy-report.json`. Les dépendances dépendent des manifestes reconnus présents dans le dépôt. | `--exit-code 0` laisse passer les constats. Une erreur d’exécution rend le build instable. Base sur `mirror.gcr.io`; le job n’utilise pas de serveur Trivy. |
| OWASP ZAP | `ZAP_TARGET` renseignée, daemon disponible et clé Jenkins | Nouvelle session, requête via ZAP, attente de la file passive, rapports HTML, JSON et XML. Le code attend HTTP 200 et ne lance ni crawler ni scan actif. | Une erreur ou une alerte High rend le build instable. API locale par l’URL ZAP :8090. Pour une cible externe, le daemon dépend des ACL Squid. Une erreur de réimport peut interrompre l’étape avant le calcul des alertes High. |
| SonarQube | `SONAR_PROJECT_KEY` renseignée, sources via `SONAR_SOURCES` | Analyse statique et Quality Gate obtenu par polling avec délai de 300 s. Tableau SonarQube, console Jenkins et export JSON en post-traitement de l’étape, limité à 500 problèmes ouverts. | Analyse ou gate en échec arrête le pipeline. Les erreurs d’export ou de réimport sont traitées comme instabilité et ne remplacent pas un échec existant. Scanner → SonarQube, supplément réseau si téléchargement de l’outil. |

Le pipeline fixe un délai global de 30 minutes, désactive les builds concurrents d’un même job et conserve jusqu’à dix builds via le discarder. Aucun job de déploiement, promotion d’image ou critère de refus basé sur DefectDojo n’apparaît dans ce fichier.

## Centralisation des résultats dans DefectDojo

**CONFIRMÉ PAR LE CODE.** L’import est désactivé par défaut. Il est déclenché par les étapes qui appellent `dojoImport` lorsque `ENABLE_DOJO` est actif. Le job appelle `POST /api/v2/reimport-scan/` avec le credential Jenkins `dojo-api-key`, un rapport non vide et les identifiants de contexte. Le multipart utilise `auto_create_context=true`. Le script contrôle le statut HTTP 2xx. **NON VÉRIFIÉ EN EXÉCUTION** pour ce Jenkinsfile, la compatibilité des parseurs et le traitement effectif des constats.

```mermaid
flowchart LR
    H[Hadolint JSON] --> R[Réimport multipart, si activé]
    T[Trivy JSON] --> R
    Z[ZAP XML] --> R
    S[SonarQube issues JSON] --> R
    R -->|"dd_front · dojo-nginx:8080"| D[DefectDojo web / uWSGI]
    D --> P[Produit → Engagement → Test → Constats]
    D -->|"dd_back"| B[PostgreSQL]
    D -->|"dd_back"| V[Valkey]
    V --- C[Celery]
    C --> B
```

| Rapport transmis | Type de scan demandé | Titre de test |
|---|---|---|
| JSON Hadolint | `Hadolint Dockerfile check` | Hadolint |
| JSON Trivy | `Trivy Scan` | Trivy |
| XML ZAP | `ZAP Scan` | ZAP |
| JSON des problèmes SonarQube | `SonarQube Scan` | SonarQube |

**DÉDUIT DE L’ARCHITECTURE.** Les titres stables et le contexte servent à retrouver les tests lors des réimports. Deux applications qui réutilisent le même contexte peuvent mélanger leurs résultats. La déduplication et la clôture des constats dépendent du parseur et des règles de l’instance. Le connecteur SonarQube historique est une intégration distincte de l’import JSON. La signature Cosign reste dans l’artefact de vérification Jenkins.

**RECOMMANDATION D’AMÉLIORATION.** Réserver un contexte par application, un daemon ZAP par périmètre de test, des credentials à droits limités et un accès restreint aux artefacts. Les rapports de secrets ou de trafic peuvent contenir des données sensibles. Le caractère booléen de `ZAP_ALLOW_TEST_CA` autorise une désactivation facultative de la vérification TLS dans le script de démonstration. La signature des images, le scan d’image et le blocage selon une politique de vulnérabilités constituent des contrôles distincts à intégrer si requis.
