# Installation locale

Ce guide décrit les étapes d’une installation future. La présente qualification s’appuie sur les [fichiers et preuves existantes](etat-des-lieux.md). Pour le pipeline complet, voir la [personnalisation Jenkins](jenkins.md).

Les noms sous `your-domain.example` sont fictifs. Dans les commandes et les URL, utilise les noms d’hôte définis dans `nginx/conf.d/default.conf` pour ton instance.

## Prérequis

Utiliser un hôte Linux x86-64, Docker Engine avec accès à son démon, le plugin Docker Compose v2 ou compatible, OpenSSL et curl. Jenkins télécharge actuellement le binaire Linux x86-64 de Trivy. Prévoir au moins 8 Gio de mémoire disponible pour le socle et davantage avec DefectDojo et ZAP. La configuration a été rendue avec Compose v5.8.0. Les références d’images sont Jenkins 2.580.2 LTS, SonarQube Community 26.10.0.133078, PostgreSQL 17, Squid 7.2 et DefectDojo 3.5.102-alpine. Nginx est épinglé par digest et ZAP utilise le tag flottant `stable`. Les plugins Jenkins sont déclarés sans versions dans `jenkins/plugins.txt`.

Depuis la racine du clone, vérifier Docker et le paramètre noyau utilisé par Elasticsearch :

```sh
docker version
docker compose version
sysctl vm.max_map_count
```

Si `vm.max_map_count` est inférieur à 524288, demander à l’administrateur de le relever sur l’hôte Docker avant de démarrer SonarQube. [Prérequis Linux SonarSource](https://docs.sonarsource.com/sonarqube-server/2026.1/server-installation/pre-installation/linux)

Le clone utilise les ports locaux 8081 et 8082 ainsi que les sous-réseaux Docker 172.31.250.0/24, 172.31.251.0/24 et 172.31.252.0/24.

## Configuration initiale

Exécuter dans un clone neuf. Conserver les secrets existants si les volumes contiennent déjà des données.

```sh
cp .env.example .env
mkdir -m 700 secrets
(
  umask 077
  for secret in sonar_db_password zap_api_key dojo_db_password dojo_secret_key dojo_admin_password; do
    openssl rand -hex 32 | tr -d '\n' > "secrets/$secret"
  done
  openssl rand -hex 16 | tr -d '\n' > secrets/dojo_aes_key
  chmod 444 secrets/*
)
docker compose config --quiet
docker compose --profile security-tools config --quiet
```

Pour accéder aux interfaces dans le navigateur, ajouter la ligne suivante au fichier `/etc/hosts` de la machine qui ouvre le navigateur. Si Docker tourne sur un hôte distant, établir un transfert de ports SSH vers sa boucle locale avant d’utiliser ces URL.

```text
127.0.0.1 jenkins.your-domain.example sonar.your-domain.example dojo.your-domain.example
```

## Démarrer le socle

```sh
docker compose up -d --build --wait --wait-timeout 600 egress-proxy nginx-pipeline
docker compose ps -a
curl -fsS http://127.0.0.1:8081/healthz
curl -fsS -H 'Host: sonar.your-domain.example' http://127.0.0.1:8082/api/system/status
```

Nginx entraîne le démarrage de Jenkins et de SonarQube, puis SonarQube dépend de PostgreSQL. Ouvrir Jenkins sur `http://jenkins.your-domain.example:8081` et déverrouiller l’assistant avec le mot de passe initial lu localement avec la commande suivante. Créer un compte administrateur et configurer l’URL Jenkins sur cette même adresse.

```sh
docker compose exec -T jenkins cat /var/jenkins_home/secrets/initialAdminPassword
```

Ouvrir SonarQube sur `http://sonar.your-domain.example:8082`, terminer l’initialisation et changer immédiatement le mot de passe du compte initial. Créer manuellement le projet `devsecops-demo`, puis un jeton d’analyse propre à ce projet. Dans Jenkins, enregistrer ce jeton comme **Secret text**, ID `sonarqube-token`. Dans **Manage Jenkins → System**, ajouter une installation SonarQube nommée `SonarQube` avec l’URL interne `http://sonarqube:9000` et ce credential. Dans **Manage Jenkins → Tools**, configurer `SonarScanner` avec l’installation automatique ou avec le chemin de l’installation manuelle ci-dessous.

```sh
docker compose exec -T jenkins sh -ec '
  cd /var/jenkins_home
  curl -fsSL --retry 3 --max-time 240 https://binaries.sonarsource.com/Distribution/sonar-scanner-cli/sonar-scanner-cli-8.0.1.6346.zip -o /tmp/sonar-scanner.zip
  unzip -qo /tmp/sonar-scanner.zip
  rm /tmp/sonar-scanner.zip
  sonar-scanner-8.0.1.6346/bin/sonar-scanner --version
'
```

Dans ce cas, désactiver **Install automatically** pour cet outil et renseigner `/var/jenkins_home/sonar-scanner-8.0.1.6346` comme emplacement. [Distribution officielle SonarScanner CLI](https://docs.sonarsource.com/sonarqube-server/analyzing-source-code/scanners/sonarscanner)

## Premier build et résultats

Créer un job Jenkins de type **Pipeline**, avec **Pipeline script**. Coller l’exemple ci-dessous, puis lancer **Build Now**. Il crée une source de démonstration dans le workspace et lance l’analyse, sans dépendre d’un dépôt applicatif externe.

```groovy
pipeline {
    agent any
    stages {
        stage('Source de demonstration') {
            steps {
                writeFile file: 'demo.py', text: 'def greet(name):\n    return f"Bonjour {name}"\n'
            }
        }
        stage('Analyse SonarQube et Quality Gate') {
            steps {
                script {
                    def scanner = tool 'SonarScanner'
                    withSonarQubeEnv('SonarQube') {
                        sh "'${scanner}/bin/sonar-scanner' -Dsonar.projectKey=devsecops-demo -Dsonar.sources=demo.py -Dsonar.scanner.skipJreProvisioning=true -Dsonar.qualitygate.wait=true -Dsonar.qualitygate.timeout=300"
                    }
                }
            }
        }
    }
}
```

Le scanner interroge SonarQube jusqu’au résultat du Quality Gate. La version incluse refuse par défaut les webhooks vers les adresses privées de Compose. Ce premier build conserve cette protection et utilise les requêtes sortantes du scanner vers SonarQube.

Consulter **Console Output** pour le statut du build et le tableau de bord du projet SonarQube pour les mesures et le détail du Quality Gate. Pour tester le blocage, appliquer au projet de démonstration un Quality Gate dont une condition échoue sur l’analyse, puis relancer et relever le statut du gate et celui du build. Pour un projet Git, remplacer la création de `demo.py` par `checkout scm` dans un job **Pipeline script from SCM**, et placer le pipeline dans le dépôt applicatif.

## Services optionnels

Sur une base neuve, créer une fois le rôle et la base de DefectDojo. Cette commande utilise le secret hexadécimal généré plus haut et transmet la requête sur l’entrée standard. Garder la trace shell désactivée.

```sh
(
  set +x
  password=$(cat secrets/dojo_db_password)
  case "$password" in
    ''|*[!0-9a-f]*) exit 1 ;;
  esac
  [ "${#password}" -eq 64 ] || exit 1
  printf "CREATE ROLE defectdojo LOGIN PASSWORD '%s';\nCREATE DATABASE defectdojo OWNER defectdojo;\n" "$password" |
    docker compose exec -T sonarqube-db psql -U sonar -d sonarqube -v ON_ERROR_STOP=1
)
docker compose up -d dojo-nginx dojo-celeryworker dojo-celerybeat
docker compose ps -a
```

Après la sortie réussie de `dojo-initializer`, ouvrir `http://dojo.your-domain.example:8081` avec le compte `admin` et le mot de passe du fichier `secrets/dojo_admin_password`. Compose déclare une origine de confiance en HTTPS. Une connexion directe en HTTP peut rencontrer un refus CSRF lors d’une soumission. Le déploiement historique utilise un frontal TLS externe. Pour ZAP et les imports de rapports, suivre le [guide des contrôles](controles.md).

## Dépannage

| Symptôme | Vérification |
|---|---|
| Accès au socket Docker refusé | Vérifier le contexte Docker et les droits accordés par l’administrateur. |
| `pull` échoue ou le build ne trouve pas une image | Inspecter le tag ou digest dans le Dockerfile, l’architecture et l’accès aux registres depuis le démon Docker. Ce téléchargement ne passe pas par Squid. |
| Nginx refuse un nom d’hôte ou renvoie 502 | Vérifier `/etc/hosts`, le port et l’en-tête Host, puis `docker compose ps -a` et les logs des services amont. |
| SonarQube reste indisponible | Vérifier `vm.max_map_count`, la mémoire, le montage du secret et l’état PostgreSQL. |
| Quality Gate en attente | Vérifier la tâche de calcul dans SonarQube, l’URL interne et le délai défini par `sonar.qualitygate.timeout`. Pour le pipeline historique à webhook, vérifier aussi les livraisons et la politique d’URL autorisées. |
| DefectDojo signale une erreur de base ou de CSRF | Vérifier que le rôle et la base existent, puis faire correspondre l’origine exacte du navigateur à `DD_CSRF_TRUSTED_ORIGINS` dans la configuration Django. |
| Squid bloque un téléchargement | Relever le domaine et le code dans les logs, puis vérifier sa présence dans la liste d’autorisation du client dans `squid/squid.conf`. |

Consulter les journaux localement avec `docker compose logs --tail 100 <service>`. Expurger identifiants, jetons, URL privées et données applicatives avant partage. Pour arrêter les services en conservant leurs données, exécuter `docker compose --profile security-tools down`.
