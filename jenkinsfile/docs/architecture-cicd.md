# Architecture CI/CD DevSecOps : GitHub, Jenkins, registre, déploiement

Ce document décrit l'architecture cible du pipeline et la relie ligne à ligne au [Jenkinsfile de référence](../Jenkinsfile). Il complète [docs/jenkins.md](jenkins.md) et [docs/controles.md](controles.md).

Les mentions suivent la convention de la documentation existante :

- **CONFIRMÉ PAR LE CODE** : visible dans le Jenkinsfile ou dans `deploy/deploy.sh`.
- **DÉDUIT DE L'ARCHITECTURE** : conséquence logique, non écrite dans le code.
- **RECOMMANDATION D'AMÉLIORATION** : choix proposé, à valider.
- **NON VÉRIFIÉ EN EXÉCUTION** : jamais exécuté sur votre Jenkins (voir la section 13).

## 1. Résumé

Chaque commit poussé sur GitHub déclenche un webhook vers Jenkins. Jenkins exécute les sept phases de la documentation (jobs J01 à J14) et renvoie son verdict à GitHub. Seule la branche `main` peut publier une image et la déployer. Un commit est **conforme** quand le build finit `SUCCESS` et que tous les contrôles requis ont réellement été exécutés (section 5).

| Sujet | Décision |
|---|---|
| Déclenchement | Webhook GitHub vers un job Multibranch Pipeline (section 6) |
| Branches de travail et pull requests | CI seule : phases 1 à 4 et J11. Ni publication ni déploiement |
| Branche `main` | CI complète, puis publication, signature, staging, DAST, production |
| Kubernetes | Absent : déploiement par `deploy/deploy.sh` (pilote `compose`), pilote `k8s` réservé |
| CD | Désactivé par défaut (`ENABLE_PUBLISH` et `ENABLE_DEPLOY` à `false`) |
| Production | Approbation manuelle par défaut ; automatique avec `AUTO_DEPLOY_PROD=true` |

## 2. Analyse de l'existant

### 2.1 Ce que fait le Jenkinsfile actuel

**CONFIRMÉ PAR LE CODE.** Six étapes : Checkout, Hadolint, Cosign Verify (image fournie en paramètre), Trivy `fs`, ZAP passif (cible fournie en paramètre), SonarQube avec Quality Gate. Tous les rapports peuvent être réimportés dans DefectDojo. Le pipeline ne construit aucune image, ne publie rien et ne déploie rien : c'est un **pipeline d'analyse**, pas encore un pipeline de livraison.

### 2.2 Couverture des 14 jobs

**DÉDUIT DE L'ARCHITECTURE.** La documentation ne détaille pas J03, J06, J07, J08 et J12. Leur rôle suit l'ordre logique des phases : tests unitaires, build, scan de l'image, Dockle, déploiement de staging.

| Job | Contrôle | Existant | Nouveau Jenkinsfile |
|---|---|---|---|
| J01 | Checkout | Présent | J01 + préflight des outils |
| J02 | Secrets | Partiel : Trivy `secret` sur les fichiers courants, pas l'historique Git | Gitleaks sur tout l'historique, rapport expurgé |
| J03 | Tests unitaires | Absent | `TEST_CMD`, rapports JUnit |
| J04 | SAST | Présent, mais en dernière position | SonarQube en phase 2 |
| J05 | SCA | Présent, mais jamais bloquant (`--exit-code 0`) | Trivy `fs` avec règle HIGH et CRITICAL |
| J06 | Lint et build | Hadolint seul, avec un défaut (2.3) | Hadolint, vérification de l'image de base, build |
| J07 | Scan de l'image | Absent (seulement le dépôt) | Trivy `image` : CVE et secrets |
| J08 | Hygiène de l'image | Absent | Dockle |
| J09 | SBOM et signature | Partiel : vérifie une image existante, ne signe rien | J09a SBOM, J09b signature et attestation |
| J10 | Registre | Absent | Push par digest vers GHCR |
| J11 | IaC | Absent | Trivy `config` |
| J12 | Déploiement staging | Absent | `deploy.sh`, désactivé par défaut |
| J13 | DAST | Partiel : ZAP passif sur une cible saisie à la main | ZAP sur le staging déployé |
| J14 | Production | Absent | Approbation, puis `deploy.sh`, désactivé par défaut |

### 2.3 Constats sur le code existant

Du plus important au moins important.

1. **Hadolint termine en `UNSTABLE` dès qu'un Dockerfile existe.** **CONFIRMÉ PAR LE CODE** pour la cause, **NON VÉRIFIÉ EN EXÉCUTION** sur votre Jenkins pour l'effet. Dans un bloc Groovy `'''`, `\"array\"` devient `"array"` sans antislash. Le shell imbriqué (`sh -ec '...'`) reçoit `jq -e "type == "array""`, retire les guillemets, et `jq` voit `type == array` : erreur `array/0 is not defined`, code de sortie 3. J'ai reproduit les deux moitiés hors de Jenkins (Groovy 3.0.24 pour l'échappement, shell et `jq` pour la suite). Vérifiez dans le journal d'un build existant. Le nouveau Jenkinsfile remplace cette boucle par un `while read` sans shell imbriqué.
2. **Aucun contrôle ne peut interdire un déploiement.** Trivy passe en `--exit-code 0` et tout est enveloppé dans `catchError(UNSTABLE)`. Seul le Quality Gate SonarQube peut faire échouer le build. Pour un déploiement automatique, il faut une définition explicite de « conforme » (section 5).
3. **L'ordre ne suit pas la documentation.** SonarQube arrive en dernier alors que le SAST est en phase 2.
4. **Le délai global de 30 minutes** est incompatible avec une approbation manuelle. Il passe à 90 minutes, avec un délai propre à chaque étape.
5. **Les builds déclenchés par GitHub utilisent les valeurs par défaut des paramètres.** Avec `SONAR_PROJECT_KEY`, `ZAP_TARGET` et `COSIGN_IMAGE` vides par défaut, un build déclenché par un commit n'exécuterait que Checkout, Hadolint et Trivy. SonarQube se configure donc par dépôt, et un contrôle ignoré n'est jamais compté comme réussi (section 5).
6. **Un échec d'import DefectDojo peut interrompre l'étape** avant le calcul des alertes ZAP (déjà signalé dans votre doc). L'import devient non bloquant.
7. **Un réimport DefectDojo ferme les constats absents du dernier rapport.** **DÉDUIT DE L'ARCHITECTURE** (à vérifier sur votre instance). Importer depuis une branche de travail fermerait les constats de `main` : l'import est limité à `main`.
8. **Les rapports sont dispersés** (`trivy-report.json`, `zap-reports/`, `hadolint-reports/`, `sonar-reports/`). Ils sont regroupés dans `reports/<outil>/` et archivés une seule fois en fin de build, même en cas d'échec.

## 3. Architecture cible

```mermaid
flowchart LR
    DEV["Développeur"] -->|"push, pull request"| GH["GitHub<br/>dépôt applicatif"]
    GH -->|"webhook /github-webhook/"| JK["Jenkins<br/>Multibranch Pipeline"]
    JK -->|"statut du commit"| GH

    subgraph CI["Intégration continue : toutes les branches"]
        direction TB
        P1["Phase 1 : J01 Checkout, J02 Gitleaks"]
        P23["Phases 2 et 3 en parallèle<br/>J03 Tests, J04 SAST, J05 SCA"]
        P4["Phase 4 : J06 Hadolint et build<br/>J07 Trivy, J08 Dockle, J09a SBOM"]
        P6a["J11 Scan IaC"]
        P1 --> P23 --> P4 --> P6a
    end

    JK --> P1
    P6a --> GATE{"Gate de conformité<br/>branche main, build SUCCESS<br/>contrôles requis réussis"}
    GATE -->|"non conforme"| STOP["Arrêt : ni publication ni déploiement"]
    GATE -->|"conforme"| P5

    subgraph CD["Livraison continue : désactivée par défaut"]
        direction TB
        P5["Phase 5 : J10 Push par digest<br/>J09b Signature Cosign"] --> J12["J12 Déploiement staging"] --> J13["J13 DAST ZAP"] --> J14{"J14 Approbation<br/>manuelle ou automatique"} --> PRD["Production"]
    end

    P5 --> REG[("GHCR ou Harbor")]
    J12 --> STG["Staging : docker compose"]
    PRD --> PROD["Production : docker compose<br/>Kubernetes plus tard"]
    CI -.->|"rapports"| ART["Artefacts Jenkins<br/>reports/"]
    ART -.-> DD["DefectDojo"]
```

### 3.1 Composants

| Composant | Rôle | État |
|---|---|---|
| GitHub | Dépôt, webhook, protection de branche, statuts de commit | À configurer (section 6) |
| Jenkins | Exécution du pipeline, archivage des rapports | Existant |
| Agent Jenkins | Doit fournir : `git`, `jq`, `curl`, `trivy`, `gitleaks`, `docker`, `hadolint`, `dockle`, `cosign` | À compléter (section 11) |
| SonarQube | SAST et Quality Gate | Existant |
| OWASP ZAP | DAST passif (daemon `zap:8090`) | Existant |
| DefectDojo | Centralisation des constats | Existant, optionnel |
| Squid | Sortie Internet du Jenkins | Existant, règles à compléter (6.3) |
| GHCR (ou Harbor) | Registre des images signées | À créer |
| Staging et production | Hôtes Docker avec compose | À créer |
| Kubernetes et Kyverno | Cible future et contrôle d'admission | Plus tard (section 9) |

### 3.2 Parcours selon la branche

**CONFIRMÉ PAR LE CODE.**

| Événement GitHub | Phases exécutées | Publication et déploiement | DefectDojo |
|---|---|---|---|
| Push sur une branche de travail | 1 à 4 et J11 | Jamais | Non |
| Pull request | 1 à 4 et J11 | Jamais | Non |
| Push ou merge sur `main` | 1 à 4, J11, puis gate | Si `ENABLE_PUBLISH` : J10, J09b. Si `ENABLE_DEPLOY` : J12, J13, J14 | Si `ENABLE_DOJO` |

SonarQube ne s'exécute que sur `main` par défaut (variable `SONAR_SCOPE`, voir la section 10).

## 4. Correspondance phases, jobs et étapes du Jenkinsfile

**CONFIRMÉ PAR LE CODE.** « Bloquant » signifie : `FAILURE` en mode `enforce`, `UNSTABLE` en mode `audit` (section 5). « Avertissement » signifie `UNSTABLE` dans les deux modes. Dans tous les cas, `UNSTABLE` interdit la publication et le déploiement.

| Phase | Étape | Outil | Règle de décision | Effet | Rapport (`reports/…`) |
|---|---|---|---|---|---|
| 1 | J01 Checkout | Git | Outil manquant sur l'agent | Bloquant | n/a |
| 1 | J02 Gitleaks | Gitleaks | Au moins un secret | Bloquant | `gitleaks/gitleaks.json` |
| 2 | J03 Tests unitaires | `TEST_CMD` | Code de sortie non nul | Bloquant | `junit/*.xml` |
| 2 | J04 SAST | SonarQube | Quality Gate en échec | Bloquant | `sonar/sonar-issues.json` |
| 3 | J05 SCA | Trivy `fs` | Au moins un constat HIGH ou CRITICAL | Bloquant | `trivy/trivy-fs.json` |
| 4 | J06 Hadolint | Hadolint | Niveau `error` | Avertissement | `hadolint/hadolint.json` |
| 4 | J06 Image de base | Cosign (keyless) | Vérification en échec | Avertissement | `cosign/base-image-verification.json` |
| 4 | J06 Build | Docker | Build en échec | Échec toujours | n/a |
| 4 | J07 Image | Trivy `image` | CVE ou secret HIGH ou CRITICAL | Bloquant | `trivy/trivy-image.json` |
| 4 | J08 Hygiène | Dockle | Niveau FATAL ou `CIS-DI-0001` (root) | Bloquant | `dockle/dockle.json` |
| 4 | J09a SBOM | Trivy (CycloneDX) | Génération impossible | Bloquant | `sbom/sbom.cdx.json` |
| 5 | Gate | Jenkinsfile | Contrôle requis non réussi | Bloquant | n/a |
| 5 | J10 Registre | Docker | Push ou digest en échec | Échec toujours | `release/image-ref.txt` |
| 5 | J09b Signature | Cosign (clé) | Signature, attestation ou vérification en échec | Échec toujours | `cosign/*.json`, `release/release-manifest.json` |
| 6 | J11 IaC | Trivy `config` | Constat HIGH ou CRITICAL | Bloquant | `trivy/trivy-config.json` |
| 6 | J12 Staging | `deploy.sh` | Signature invalide, déploiement ou test de fumée en échec | Échec toujours | n/a |
| 6 | J13 DAST | ZAP passif | Alerte de risque High | Avertissement | `zap/zap-report.*` |
| 7 | J14 Prérequis | Jenkinsfile | J12 ou J13 non réussis | Bloquant | n/a |
| 7 | J14 Approbation | `input` | Refus ou délai de 30 min dépassé | Build annulé | n/a |
| 7 | J14 Production | `deploy.sh` | Idem J12 | Échec toujours | `release/deploy-production.json` |

Les phases 2 et 3 s'exécutent **en parallèle**, comme le recommande la documentation, pour tenir la CI sous 10 à 15 minutes.

**DÉDUIT DE L'ARCHITECTURE.** Un échec de build (J06), de publication (J10), de signature (J09b) ou de déploiement n'est jamais converti en `UNSTABLE` par le mode `audit` : ce sont des pannes d'infrastructure, pas des constats de sécurité à observer.

## 5. Politique de conformité

### 5.1 Qu'est-ce qu'un commit conforme ?

**CONFIRMÉ PAR LE CODE.** Un commit est conforme, donc publiable et déployable, si **toutes** ces conditions sont vraies :

1. Le build est sur la branche principale (`MAIN_BRANCH`, par défaut `main`).
2. Le résultat est `SUCCESS` : aucun échec, aucun `UNSTABLE`.
3. Les contrôles de `REQUIRED_CONTROLS` (par défaut `J02,J04,J05,J07,J08`) ont été exécutés **et** ont réussi.
4. Les interrupteurs de la section 8 sont activés.

Le point 3 est essentiel. Sans lui, un dépôt dont la clé SonarQube est vide passerait tous les contrôles… parce que le SAST n'a pas tourné. Un contrôle ignoré n'est jamais un contrôle réussi. Avant la production, `PROD_REQUIRED_CONTROLS` (par défaut `J12,J13`) exige en plus un staging déployé et un DAST propre.

### 5.2 Modes `enforce` et `audit`

| Mode | Contrôle bloquant en échec | Usage |
|---|---|---|
| `enforce` (défaut) | Le build échoue et s'arrête | Régime normal |
| `audit` | Le build devient `UNSTABLE` et continue | Adoption sur un dépôt existant, pour voir tous les constats sans bloquer les développeurs |

**RECOMMANDATION D'AMÉLIORATION.** Démarrer chaque dépôt en `audit`, corriger les constats, puis passer en `enforce`. Le mode `audit` ne contourne rien : `UNSTABLE` interdit déjà tout déploiement.

### 5.3 Seuils

**CONFIRMÉ PAR LE CODE.** Valeurs de la documentation, modifiables dans le bloc `environment` :

| Variable | Valeur | Effet |
|---|---|---|
| `SCAN_SEVERITIES_BLOCK` | `HIGH,CRITICAL` | Sévérités qui bloquent (Trivy) |
| `SCAN_SEVERITIES_REPORT` | `LOW,MEDIUM,HIGH,CRITICAL` | Sévérités écrites dans le rapport ; les autres sont affichées comme avertissements |
| `SCAN_IGNORE_UNFIXED` | `false` | `true` ignore les CVE sans correctif publié |
| `SCAN_DOCKLE_BLOCK_CODES` | `CIS-DI-0001` | Codes Dockle rendus bloquants en plus du niveau FATAL |

Dockle classe l'exécution en root (`CIS-DI-0001`) en **WARN** et non en FATAL (d'après son README). Sans cette variable, une image qui tourne en root passerait malgré la règle « non-root » de votre documentation.

### 5.4 Exceptions

**RECOMMANDATION D'AMÉLIORATION.** Toute exception passe par un fichier versionné, relu en pull request, avec motif et date d'expiration : `.trivyignore`, `.gitleaks.toml` (liste d'autorisation), `.dockleignore`. Aucune exception ne se règle dans l'interface Jenkins.

## 6. Synchronisation avec GitHub

### 6.1 Type de job

**RECOMMANDATION D'AMÉLIORATION.** Créer un job **Multibranch Pipeline** avec la source **GitHub** (plugin GitHub Branch Source). Il découvre les branches et les pull requests, exécute le `Jenkinsfile` de chaque branche et publie le statut du commit sur GitHub. Un job « Pipeline depuis SCM » classique fonctionne aussi (déclencheur `GitHub hook trigger for GITScm polling`), mais ne voit qu'une branche et ne distingue pas les pull requests : le Jenkinsfile gère les deux cas (`BRANCH_NAME` ou `GIT_BRANCH`).

### 6.2 Étapes de configuration

1. **Credential GitHub dans Jenkins.** Une GitHub App, ou un jeton fine-grained limité aux dépôts concernés, avec au minimum : Contents en lecture, Metadata en lecture, Pull requests en lecture, Commit statuses en lecture et écriture. À ajuster selon la version du plugin.
2. **Créer le job Multibranch.** Source de branche : GitHub, dépôt, credential. Comportements : découvrir les branches, découvrir les pull requests du dépôt d'origine. Mode de construction : `Jenkinsfile`.
3. **URL publique de Jenkins.** `Administrer Jenkins`, `System`, `Jenkins URL` : l'adresse que GitHub appellera.
4. **Webhook GitHub.** Dépôt, `Settings`, `Webhooks`, `Add webhook` :
   - Payload URL : `https://<jenkins-public>/github-webhook/` (la barre finale est obligatoire).
   - Content type : `application/json`.
   - Secret : une valeur aléatoire, configurée aussi côté Jenkins si la version du plugin GitHub le permet.
   - Événements : `Pushes` et `Pull requests`.
5. **Protection de la branche `main`** (6.4).
6. **Premier build.** Pousser un commit sur une branche de test, vérifier que le build démarre seul et que le statut apparaît sur le commit.

### 6.3 Réseau

**DÉDUIT DE L'ARCHITECTURE.** Votre Jenkins sort par Squid ; GitHub, lui, doit pouvoir **entrer**.

- **Entrant :** n'exposer que le chemin `/github-webhook/` (reverse proxy), jamais l'interface Jenkins. Autoriser uniquement les adresses de la clé `hooks` de `https://api.github.com/meta`. L'administration reste sur le réseau interne ou le VPN.
- **Sans port entrant possible :** un tunnel sortant (Cloudflare Tunnel, par exemple) restreint à ce chemin, ou en dernier recours le scan périodique du job Multibranch (de 1 à 5 minutes de latence au lieu d'un déclenchement immédiat).
- **Sortant, règles Squid pour `src_jenkins` :** `github.com` et `api.github.com` (scan, statuts), `ghcr.io` (push, pull, bundle de règles Trivy), `mirror.gcr.io` (base Trivy), les services Sigstore selon la version de Cosign (section 13), le serveur SonarQube et le registre d'images de base.

### 6.4 Protection de la branche `main`

**RECOMMANDATION D'AMÉLIORATION.** `Settings`, `Branches`, règle sur `main` :

- Pull request obligatoire avec au moins une approbation.
- Vérifications obligatoires : les contextes Jenkins. Avec GitHub Branch Source, ils s'appellent habituellement `continuous-integration/jenkins/pr-merge` et `continuous-integration/jenkins/branch` (à vérifier après le premier build).
- Branche à jour avant le merge, force-push interdit.
- Fichier `CODEOWNERS` sur `Jenkinsfile`, `deploy/` et `security/` : ces fichiers s'exécutent avec les secrets du pipeline, ils exigent une revue.

### 6.5 Deux garde-fous complémentaires

| Niveau | Garde-fou | Ce qu'il empêche |
|---|---|---|
| GitHub | Protection de `main` et vérifications obligatoires | Fusionner du code dont la CI est rouge |
| Jenkins | Gate de conformité, `UNSTABLE` interdit le déploiement | Publier ou déployer un build non conforme, même poussé directement |

**DÉDUIT DE L'ARCHITECTURE.** Une pull request venue d'un fork ou d'un contributeur non fiable peut modifier le `Jenkinsfile` et lire les credentials. Dans la source GitHub du job, laisser la confiance sur « Contributeurs » ou plus strict. Les credentials de déploiement ne servent que dans des étapes réservées à `main`.

## 7. Sans Kubernetes : la cible de déploiement

**CONFIRMÉ PAR LE CODE.** Le Jenkinsfile ne contient aucune commande de déploiement. Il appelle toujours `bash deploy/deploy.sh <environnement> <image@sha256:…>`. Ce script, versionné dans le dépôt applicatif, sépare deux responsabilités :

| Responsabilité | Où | Change quand Kubernetes arrive ? |
|---|---|---|
| Quand et à quelles conditions déployer (gates, signature, approbation, test de fumée) | Jenkinsfile | Non |
| Comment déployer (compose, Helm) | `deploy/deploy.sh` | Oui : le pilote `k8s` remplace `compose` |

Le pilote `compose` copie `deploy/compose.<environnement>.yml` sur l'hôte cible par SSH, puis lance `docker compose up -d --wait` avec l'image passée par digest. Le pilote `k8s` existe, mais s'arrête avec le code 3 tant qu'il n'est pas écrit.

- **Même digest partout.** Staging et production reçoivent exactement l'image testée et signée, jamais une reconstruction.
- **Contrôle d'admission.** Sans cluster, Kyverno ou Gatekeeper ne sont pas utilisables. Le pipeline vérifie la signature Cosign avant chaque déploiement (fonction `deployTo`). **DÉDUIT DE L'ARCHITECTURE :** ce contrôle protège les déploiements faits par le pipeline, pas un `docker compose up` lancé à la main sur l'hôte.
- **Retour arrière.** L'hôte garde l'historique des digests déployés dans `deployments.log`. Le retour arrière se fait aujourd'hui en relançant `deploy.sh` à la main avec un digest précédent. **RECOMMANDATION D'AMÉLIORATION :** en faire un paramètre du job une fois le CD en service.
- **Isolation.** Ne pas déployer la production sur l'hôte qui porte Jenkins. Les builds utilisent le socket Docker de l'agent, qui donne de fait les droits root sur cet hôte : à terme, un agent de build dédié ou un constructeur sans privilèges (BuildKit rootless, Kaniko).

## 8. Activer la livraison continue

**CONFIRMÉ PAR LE CODE.** Quatre paramètres pilotent le CD. Les builds lancés par GitHub prennent leur valeur par défaut : pour activer une option durablement, changer le `defaultValue` dans Git (donc par pull request), pas la case dans Jenkins.

| Paramètre | Défaut | Effet |
|---|---|---|
| `ENABLE_PUBLISH` | `false` | Active J10 (push) et J09b (signature), sur `main` seulement |
| `ENABLE_DEPLOY` | `false` | Active J12, J13, J14. Exige `ENABLE_PUBLISH` |
| `DEPLOY_DRIVER` | `compose` | Pilote de `deploy.sh` (`k8s` réservé) |
| `AUTO_DEPLOY_PROD` | `false` | `false` : approbation manuelle avant la production. `true` : déploiement automatique d'un commit conforme |

Vous avez demandé que la production se lance quand le commit est conforme. C'est `AUTO_DEPLOY_PROD=true`. Votre documentation prévoit pourtant une approbation manuelle (phase 7), d'où le défaut à `false`.

**RECOMMANDATION D'AMÉLIORATION.** Garder l'approbation manuelle au début. Avant de passer en automatique :

1. Ajouter `J03` à `REQUIRED_CONTROLS` : les tests sont le seul filet fonctionnel, la sécurité ne dit pas si l'application marche.
2. Constater plusieurs déploiements de staging et passes ZAP propres de suite.
3. Avoir réussi un retour arrière à la main.
4. Rappel : ZAP est ici **passif**. Une production automatique repose alors surtout sur les tests et sur les scans statiques.

## 9. Passage à Kubernetes

**DÉDUIT DE L'ARCHITECTURE.** Ce qui change, dans cet ordre :

1. Écrire le pilote `k8s` de `deploy.sh` (Helm, `--atomic --wait`, image par `image.repository` et `image.digest`) et le chart dans `deploy/chart/`.
2. Remplacer les credentials SSH par un `kubeconfig` lié à un compte de service limité à un namespace par environnement.
3. Passer `DEPLOY_DRIVER` à `k8s` : le Jenkinsfile ne change pas.
4. Installer **Kyverno** (ou Gatekeeper) avec une politique de vérification de signature utilisant la clé publique `security/cosign.pub`. Le contrôle d'admission devient alors celui de la documentation, et plus seulement celui du pipeline.
5. J11 prend toute sa valeur : les manifestes et le chart sont analysés avant déploiement.
6. Option GitOps (Argo CD ou Flux) : au lieu de déployer, le pipeline modifie le digest dans un dépôt d'environnement, et le cluster se synchronise. J12 et J14 deviennent des commits dans ce dépôt.

## 10. Écarts avec la documentation et décisions à valider

| # | Sujet | Documentation | Jenkinsfile | Raison | Votre décision |
|---|---|---|---|---|---|
| 1 | Signature (J09) | Avant la publication (J10) | J09a SBOM avant, J09b signature après le push | Cosign signe un digest qui existe dans le registre. Aucune image n'est publiée avant la réussite des scans | Mettre la doc à jour |
| 2 | Mode de signature | « Cosign / Sigstore » | Signature par **clé** pour nos images, keyless conservé pour vérifier des images tierces | Le mode keyless exige une identité OIDC que Jenkins ne fournit pas | Valider |
| 3 | Secrets dans J05 | Trivy `vuln,secret` (existant) | `vuln` seulement | Les secrets sont couverts par Gitleaks (J02) et par Trivy sur l'image (J07) | Valider |
| 4 | Hadolint | Non cité | Dans J06, avant le build | Un Dockerfile se vérifie avant de le construire | Valider |
| 5 | SonarQube | SAST en pull request | `main` seulement (`SONAR_SCOPE=main`) | À vérifier : l'édition Community n'analyse pas les branches et mélangerait leurs résultats | Dépend de votre édition |
| 6 | Production | Approbation manuelle | Manuelle par défaut, automatique avec `AUTO_DEPLOY_PROD` | Voir la section 8 | À arbitrer |
| 7 | DefectDojo | Non précisé | Import depuis `main` uniquement | Un réimport ferme les constats absents du rapport | Valider |
| 8 | Dockle et root | « Exécution en non-root » | `CIS-DI-0001` rendu bloquant | Dockle le classe en WARN | Valider |
| 9 | Gitleaks en local | Hook `pre-commit` recommandé | Non géré par Jenkins | Se configure chez chaque développeur (annexe C) | À faire |
| 10 | Chemins des rapports | `trivy-report.json`, `zap-reports/`, etc. | `reports/<outil>/…` | Un seul dossier à archiver et à exclure de Sonar | Mettre `docs/jenkins.md` à jour |

Autres changements sur le code existant : l'import DefectDojo se fait avant la règle de décision (les preuves sont conservées même en cas d'échec) ; ZAP accepte les réponses 2xx et 3xx de la cible (la racine d'un site redirige souvent vers une page de connexion) ; la requête ZAP exige toujours que la cible réponde.

## 11. Prérequis

### 11.1 Outils sur l'agent Jenkins

Le préflight de J01 s'arrête avec un message clair si l'un manque.

| Outil | Pour | Remarque |
|---|---|---|
| `git`, `jq`, `curl` | Tout le pipeline | |
| `trivy` | J05, J07, J09a, J11 | Base via `mirror.gcr.io` comme aujourd'hui |
| `gitleaks` | J02 | Version 8.19 ou plus : `git`. Avant : `detect`, géré |
| `docker` | J06 à J10 | Accès au démon (socket) |
| `hadolint`, `dockle` | J06, J08 | Seulement si le dépôt a un Dockerfile |
| `cosign` | J09b, J12, J14 et vérification de l'image de base | Écrit pour la version 2.x (section 13) |

### 11.2 Plugins

Pipeline (Declarative), Git, GitHub Branch Source, Credentials Binding, SSH Credentials, SonarQube Scanner, JUnit, HTML Publisher.

### 11.3 Credentials Jenkins

| ID | Type | Usage |
|---|---|---|
| (GitHub App ou jeton) | Selon le plugin | Scan des branches, statuts de commit |
| `ghcr-credentials` | Username with password | J10 : utilisateur et jeton `write:packages` (à vérifier : les jetons fine-grained ne couvraient pas GHCR à ma connaissance) |
| `cosign-private-key` | Secret file | J09b : `cosign.key` chiffrée (annexe B) |
| `cosign-password` | Secret text | J09b : son mot de passe |
| `staging-ssh`, `prod-ssh` | SSH Username with private key | J12, J14. Un compte distinct par environnement |
| `zap-api-key`, `dojo-api-key` | Secret text | Existants |
| `SonarQube` et `SonarScanner` | Configuration globale | Existants |

### 11.4 Fichiers du dépôt applicatif

`Jenkinsfile`, `deploy/deploy.sh`, `deploy/compose.staging.yml`, `deploy/compose.production.yml`, `deploy/known_hosts.staging`, `deploy/known_hosts.production`, `security/cosign.pub`. Dans `.gitignore` : `reports/`. Optionnels : `.gitleaks.toml`, `.trivyignore`, `.dockleignore`, `.pre-commit-config.yaml`.

## 12. Feuille de route d'activation

| Étape | Action | Critère de réussite |
|---|---|---|
| 0 | Passer le linter déclaratif (section 13), installer les outils manquants sur l'agent | Le préflight de J01 est vert |
| 1 | Créer le job Multibranch et le webhook, mode `audit`, CD éteint | Un commit lance un build seul, le statut apparaît sur GitHub |
| 2 | Corriger les constats, passer en `enforce`, protéger `main` | Un build propre est `SUCCESS`, une pull request rouge ne peut pas être fusionnée |
| 3 | Créer la paire de clés Cosign et `ghcr-credentials`, puis `ENABLE_PUBLISH=true` | `cosign verify --key security/cosign.pub <image@digest>` réussit depuis une autre machine |
| 4 | Préparer l'hôte de staging, `deploy/*`, `staging-ssh`, puis `ENABLE_DEPLOY=true` | J12 et J13 verts, l'application répond sur `STAGING_URL` |
| 5 | Préparer la production, `prod-ssh`, `PROD_APPROVERS` | Un premier déploiement approuvé à la main, puis un retour arrière réussi |
| 6 | Option : `AUTO_DEPLOY_PROD=true` | Critères de la section 8 remplis |
| 7 | Option : Kubernetes (section 9) | `DEPLOY_DRIVER=k8s`, Kyverno actif |

## 13. Statut de vérification

**Vérifié hors Jenkins**, avec Groovy 3.0.24, `jq` 1.7, `dash` et des outils factices :

- Le Jenkinsfile compile : la syntaxe Groovy est valide.
- Les 24 scripts shell extraits passent `sh -n` ; ils ont été extraits via l'arbre syntaxique Groovy, donc tels que Jenkins les transmettra.
- Les règles de décision Trivy, Dockle, Gitleaks et Hadolint donnent le bon verdict sur des rapports fabriqués : sans constat, avec constats bloquants, avertissements seuls, rapport absent.
- J10, J09b, `deployTo` et `deploy.sh` enchaînent les bonnes commandes avec de faux `docker`, `cosign`, `ssh` et `curl`. Ils refusent un tag mutable, une tentative d'injection et une signature invalide.
- La logique Groovy (contrôles requis, modes `enforce` et `audit`, branches, conditions de déploiement) passe 24 cas dans un contexte Jenkins simulé.

**NON VÉRIFIÉ EN EXÉCUTION :**

- **La validation par Jenkins lui-même.** À faire avant le premier build : `curl -s -X POST -u utilisateur:jeton -F "jenkinsfile=<Jenkinsfile" "$JENKINS_URL/pipeline-model-converter/validate"`. Le Jenkinsfile d'un SCM tourne dans le bac à sable Groovy : j'ai évité les méthodes rares, mais un `RejectedAccessException` reste possible. Il se corrige par une approbation de signature.
- **Les versions réelles des outils.** Les options viennent des README de Gitleaks et de Dockle. Cosign : écrit pour la 2.x ; en 3.x, `--tlog-upload` est déprécié au profit des signing-config. Les variables `SIGN_EXTRA_ARGS` et `VERIFY_EXTRA_ARGS` existent pour ça. En 2.x, la signature par clé écrit par défaut dans le journal public Rekor (`--tlog-upload=false` pour l'éviter, avec `--insecure-ignore-tlog=true` à la vérification).
- **DefectDojo.** Les noms de parseurs `Gitleaks Scan` et `Dockle Scan`, et l'import de `trivy config` et `trivy image` sous `Trivy Scan`. Un nom inexact donne une erreur HTTP, sans bloquer le build.
- **GitHub.** Les noms exacts des contextes de statut et les permissions minimales du credential.
- **SonarQube.** Le comportement de votre édition sur les branches.
- **Docker réel.** Build, push, accès au socket, résolution des digests.

Références consultées : [README Gitleaks](https://github.com/gitleaks/gitleaks), [README Dockle](https://github.com/goodwithtech/dockle), [documentation de `cosign sign`](https://github.com/sigstore/cosign/blob/main/doc/cosign_sign.md), [annonce de Cosign 3](https://blog.sigstore.dev/cosign-3-0-available/).

## Annexe A : gabarit `deploy/compose.staging.yml`

À adapter à l'application. `--wait` exige un `healthcheck`, et l'image vient de `APP_IMAGE`, fixée par `deploy.sh`.

```yaml
services:
  app:
    image: ${APP_IMAGE:?APP_IMAGE requis}
    restart: unless-stopped
    user: "10001:10001"
    read_only: true
    cap_drop: [ALL]
    security_opt: ["no-new-privileges:true"]
    ports: ["8080:8080"]
    healthcheck:
      test: ["CMD", "wget", "-qO-", "http://localhost:8080/health"]
      interval: 10s
      timeout: 3s
      retries: 5
```

## Annexe B : clés Cosign

Une fois, sur un poste de confiance :

```bash
cosign generate-key-pair   # écrit cosign.key (chiffrée) et cosign.pub
```

- `cosign.key` : credential Jenkins `cosign-private-key` (Secret file), puis supprimer la copie locale.
- Mot de passe saisi : credential `cosign-password` (Secret text).
- `cosign.pub` : commité dans `security/cosign.pub`. C'est la clé que Kyverno utilisera plus tard.
- Rotation : générer une nouvelle paire, publier la nouvelle clé publique, re-signer les images encore déployées.

## Annexe C : Gitleaks en local (`pre-commit`)

Le même contrôle que J02, chez chaque développeur, avant même le commit :

```yaml
# .pre-commit-config.yaml
repos:
  - repo: https://github.com/gitleaks/gitleaks
    rev: <version épinglée>
    hooks:
      - id: gitleaks
```

Puis `pre-commit install` dans le dépôt cloné. Le hook est contournable (`--no-verify`) : J02 reste le contrôle qui fait foi.