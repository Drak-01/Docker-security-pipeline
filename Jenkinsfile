// Pipeline à utiliser dans le dépôt applicatif. Voir docs/jenkins.md.

def dojoImport(String scanType, String file, String testTitle) {
    if (!params.ENABLE_DOJO) {
        return
    }
    withCredentials([string(credentialsId: 'dojo-api-key', variable: 'DOJO_API_KEY')]) {
        withEnv(["DOJO_SCAN_TYPE=${scanType}", "DOJO_FILE=${file}", "DOJO_TEST=${testTitle}"]) {
            sh(label: "Import DefectDojo : ${testTitle}", script: '''
                set +x
                set -eu

                test -s "$DOJO_FILE"

                resp="$(mktemp)"
                trap 'rm -f "$resp"' EXIT
                code="$(printf 'Authorization: Token %s\\n' "$DOJO_API_KEY" |
                  curl -sS --noproxy '*' \
                    --connect-timeout 5 --max-time 120 \
                    -H @- \
                    -o "$resp" -w '%{http_code}' \
                    -X POST "$DOJO_URL/api/v2/reimport-scan/" \
                    -F "scan_type=$DOJO_SCAN_TYPE" \
                    -F "file=@$DOJO_FILE" \
                    -F "test_title=$DOJO_TEST" \
                    -F "product_type_name=$DOJO_PRODUCT_TYPE" \
                    -F "product_name=$DOJO_PRODUCT" \
                    -F "engagement_name=$DOJO_ENGAGEMENT" \
                    -F "auto_create_context=true")"

                echo "DefectDojo HTTP $code"

                case "$code" in 2*) ;; *) exit 1 ;; esac
            ''')
        }
    }
}


pipeline {
    agent any

    // ------------------------------------------------------------------------
    // Options générales
    // ------------------------------------------------------------------------
    options {
        disableConcurrentBuilds()
        timeout(time: 30, unit: 'MINUTES')
        buildDiscarder(logRotator(numToKeepStr: '10'))
        skipDefaultCheckout(true)
    }

    // ------------------------------------------------------------------------
    // Variables
    // ------------------------------------------------------------------------
    parameters {
        string(name: 'SONAR_PROJECT_KEY', defaultValue: '', description: 'Clé du projet SonarQube. Vide pour désactiver SonarQube.')
        string(name: 'SONAR_SOURCES', defaultValue: '.', description: 'Chemin des sources dans le dépôt.')
        string(name: 'COSIGN_IMAGE', defaultValue: '', description: 'Image OCI par digest sha256. Vide pour ignorer la vérification.')
        string(name: 'COSIGN_IDENTITY', defaultValue: '', description: 'Identité exacte du signataire attendu.')
        string(name: 'COSIGN_ISSUER', defaultValue: '', description: 'Émetteur OIDC exact attendu.')
        booleanParam(name: 'ZAP_ALLOW_TEST_CA', defaultValue: false, description: 'Ignorer la validation TLS uniquement sur une cible de test isolée.')
        string(name: 'ZAP_TARGET', defaultValue: '', description: 'URL d’une cible de test autorisée. Vide pour ignorer ZAP.')
        booleanParam(name: 'ENABLE_DOJO', defaultValue: false, description: 'Réimporter les rapports dans DefectDojo.')
        string(name: 'DOJO_PRODUCT_TYPE', defaultValue: 'Applications internes', description: 'Type de produit DefectDojo.')
        string(name: 'DOJO_PRODUCT', defaultValue: 'application-demo', description: 'Produit DefectDojo.')
        string(name: 'DOJO_ENGAGEMENT', defaultValue: 'Pipeline CI', description: 'Engagement DefectDojo.')
    }

    environment {
        ZAP_URL = 'http://zap:8090'
        DOJO_URL = 'http://dojo-nginx:8080'
    }

    stages {

        // ====================================================================
        // 1. Récupération du code
        // ====================================================================
        stage('Checkout') {
            steps {
                checkout scm
            }
        }

        // ====================================================================
        // 2. Hadolint : analyse statique des Dockerfiles
        //    Échec seulement sur les erreurs (les avertissements restent visibles)
        // ====================================================================
        stage('Hadolint') {
            steps {
                catchError(
                    buildResult: 'UNSTABLE',
                    stageResult: 'UNSTABLE',
                    catchInterruptions: false
                ) {
                    sh '''
                        set -eu
                        mkdir -p hadolint-reports

                        reports="$(mktemp -d)"
                        trap 'rm -rf "$reports"' EXIT
                        export reports
                        find . -type f -name 'Dockerfile*' \
                            -not -path './.git/*' -not -path '*/node_modules/*' \
                            -exec sh -ec '
                                for file do
                                    report="$(mktemp "$reports/result.XXXXXX")"
                                    hadolint --no-fail -f json "$file" > "$report"
                                    jq -e "type == \"array\"" "$report" >/dev/null
                                done
                            ' sh {} +
                        find "$reports" -type f -exec cat {} + |
                            jq -s 'add // []' > hadolint-reports/hadolint.json
                    '''

                    archiveArtifacts artifacts: 'hadolint-reports/hadolint.json', allowEmptyArchive: true
                    sh '''jq -e 'all(.[]; .level != "error")' hadolint-reports/hadolint.json'''
                    script { dojoImport('Hadolint Dockerfile check', 'hadolint-reports/hadolint.json', 'Hadolint') }

                }
            }
        }

        // ====================================================================
        // 3. Cosign : vérification de la signature de l'image cosign
        //    Nécessite les règles Squid pour src_jenkins (ghcr.io, sigstore)
        // ====================================================================
        stage('Cosign Verify') {
            when { expression { params.COSIGN_IMAGE?.trim() } }
            steps {
                catchError(
                    buildResult: 'UNSTABLE',
                    stageResult: 'UNSTABLE',
                    catchInterruptions: false
                ) {
                    sh '''
                        set -eu

                        printf '%s\n' "$COSIGN_IMAGE" | grep -Eq '@sha256:[0-9a-f]{64}$'
                        test -n "$COSIGN_IDENTITY"
                        test -n "$COSIGN_ISSUER"
                        cosign verify \
                          --certificate-identity "$COSIGN_IDENTITY" \
                          --certificate-oidc-issuer "$COSIGN_ISSUER" \
                          "$COSIGN_IMAGE" > cosign-verification.json

                        echo "Signature vérifiée."
                    '''
                    archiveArtifacts artifacts: 'cosign-verification.json'
                }
            }
        }

        // ====================================================================
        // 4. Trivy : vulnérabilités et secrets dans le dépôt
        // ====================================================================
        stage('Trivy Scan') {
            steps {
                catchError(
                    buildResult: 'UNSTABLE',
                    stageResult: 'UNSTABLE',
                    catchInterruptions: false
                ) {
                    sh '''
                        set -eu
                        umask 077

                        TRIVY_CACHE_DIR="${TRIVY_CACHE_DIR:-/tmp/trivy}"
                        mkdir -p "$TRIVY_CACHE_DIR/tmp"
                        export TMPDIR="$TRIVY_CACHE_DIR/tmp"
                        rm -f trivy-report.json

                        trivy fs \
                          --cache-dir "$TRIVY_CACHE_DIR" \
                          --db-repository mirror.gcr.io/aquasec/trivy-db:2 \
                          --scanners vuln,secret \
                          --severity HIGH,CRITICAL \
                          --exit-code 0 \
                          --format json \
                          --output trivy-report.json \
                          .
                    '''

                    archiveArtifacts artifacts: 'trivy-report.json'

                    script { dojoImport('Trivy Scan', 'trivy-report.json', 'Trivy') }
                }
            }
        }

        // ====================================================================
        // 5. ZAP : analyse passive du site
        //    Les appels à l'API ZAP n'utilisent pas de proxy (--noproxy '*').
        //    Seule la requête vers la cible passe par ZAP, qui sort via Squid.
        // ====================================================================
        stage('ZAP Passive Scan') {
            when { expression { params.ZAP_TARGET?.trim() } }
            steps {
                catchError(
                    buildResult: 'UNSTABLE',
                    stageResult: 'UNSTABLE',
                    catchInterruptions: false
                ) {
                    withCredentials([
                        string(credentialsId: 'zap-api-key', variable: 'ZAP_API_KEY')
                    ]) {
                        sh '''
                            set +x
                            set -eu
                            umask 077

                            mkdir -p zap-reports
                            rm -f zap-reports/zap-report.html zap-reports/zap-report.json

                            # Appel à l'API ZAP (clé passée par stdin, jamais en argument)
                            api() {
                                endpoint="$1"
                                shift
                                printf 'X-ZAP-API-Key: %s\\n' "$ZAP_API_KEY" |
                                  curl -fsS --noproxy '*' \
                                    --connect-timeout 5 --max-time 15 \
                                    -G -H @- "$ZAP_URL$endpoint" "$@"
                            }

                            # --- ZAP doit être démarré -------------------------------
                            attempt=0
                            until api /JSON/core/view/version/ >/dev/null 2>&1; do
                                attempt=$((attempt + 1))
                                if [ "$attempt" -ge 20 ]; then
                                    echo "ZAP injoignable. Lancez-le : docker compose --profile security-tools up -d zap"
                                    exit 1
                                fi
                                sleep 3
                            done

                            api /JSON/core/view/version/ |
                              jq -e '.version | strings | select(length > 0)' >/dev/null

                            api /JSON/core/action/newSession/ |
                              jq -e '.Result == "OK"' >/dev/null



                            # --- Requête vers la cible, à travers ZAP ------------------
                            set --
                            if [ "$ZAP_ALLOW_TEST_CA" = true ]; then set -- --insecure; fi
                            status="$(curl -sS "$@" --noproxy '' --proxy "$ZAP_URL" \
                                --connect-timeout 5 --max-time 30 \
                                -o /dev/null -w '%{http_code}' "$ZAP_TARGET")"

                            echo "Réponse de la page test via ZAP: HTTP $status"
                            [ "$status" = 200 ] || exit 1

                            # --- Attente de la fin de l'analyse passive ----------------
                            attempt=0
                            while :; do
                                pending="$(api /JSON/pscan/view/recordsToScan/ |
                                  jq -er '.recordsToScan | tonumber')"
                                [ "$pending" -eq 0 ] && break

                                attempt=$((attempt + 1))
                                if [ "$attempt" -ge 20 ]; then
                                    echo "Délai dépassé pour l’analyse passive ZAP."
                                    exit 1
                                fi
                                sleep 3
                            done

                            # --- Rapports ----------------------------------------------
                            api /OTHER/core/other/htmlreport/ \
                              -o zap-reports/zap-report.html
                            api /OTHER/core/other/jsonreport/ \
                              -o zap-reports/zap-report.json

                            api /OTHER/core/other/xmlreport/ \
                              -o zap-reports/zap-report.xml

                            test -s zap-reports/zap-report.html
                            jq -e 'type == "object" and has("site")' \
                              zap-reports/zap-report.json >/dev/null
                        '''
                    }

                    archiveArtifacts artifacts: 'zap-reports/zap-report.*'

                    script { dojoImport('ZAP Scan', 'zap-reports/zap-report.xml', 'ZAP') }

                    publishHTML(target: [
                        reportDir: 'zap-reports',
                        reportFiles: 'zap-report.html',
                        reportName: 'Rapport ZAP',
                        keepAll: true,
                        alwaysLinkToLastBuild: false,
                        allowMissing: false
                    ])

                    // Build instable si une alerte de risque High est relevée
                    script {
                        int highAlerts = sh(
                            returnStdout: true,
                            script: '''
                                jq '[.site[]?.alerts[]? |
                                  select((.riskcode | tostring) == "3")] | length' \
                                  zap-reports/zap-report.json
                            '''
                        ).trim().toInteger()

                        if (highAlerts > 0) {
                            unstable("ZAP a relevé ${highAlerts} alerte(s) High.")
                        }
                    }
                }
            }
        }

        // ====================================================================
        // 6. SonarQube : analyse du code et Quality Gate
        // ====================================================================
        stage('SonarQube Analysis & Quality Gate') {
            when { expression { params.SONAR_PROJECT_KEY?.trim() } }
            steps {
                script {
                    def scannerHome = tool 'SonarScanner'

                    withSonarQubeEnv('SonarQube') {
                        sh """
                            '${scannerHome}/bin/sonar-scanner' \
                              -Dsonar.projectKey=\"\$SONAR_PROJECT_KEY\" \
                              -Dsonar.sources=\"\$SONAR_SOURCES\" \
                              '-Dsonar.exclusions=**/node_modules/**,**/dist/**,**/.git/**,trivy-report.json,zap-reports/**,hadolint-reports/**' \
                              -Dsonar.scanner.skipJreProvisioning=true \
                              -Dsonar.qualitygate.wait=true \
                              -Dsonar.qualitygate.timeout=300
                        """
                    }
                }
            }
            post {
                always {
                    catchError(buildResult: 'UNSTABLE', stageResult: 'UNSTABLE', catchInterruptions: false) {
                        withSonarQubeEnv('SonarQube') {
                            sh '''
                                set +x
                                set -eu
                                umask 077

                                mkdir -p sonar-reports
                                rm -f sonar-reports/sonar-issues.json

                                # Jeton passé par stdin, jamais en argument
                                printf 'Authorization: Bearer %s\\n' "$SONAR_AUTH_TOKEN" |
                                  curl -fsS --noproxy '*' \
                                    --connect-timeout 5 --max-time 60 \
                                    -G -H @- "$SONAR_HOST_URL/api/issues/search" \
                                    --data-urlencode "componentKeys=$SONAR_PROJECT_KEY" \
                                    --data-urlencode "resolved=false" \
                                    --data-urlencode "ps=500" \
                                    -o sonar-reports/sonar-issues.json

                                jq -e 'has("issues")' sonar-reports/sonar-issues.json >/dev/null
                            '''
                        }
                        archiveArtifacts artifacts: 'sonar-reports/sonar-issues.json'
                        script { dojoImport('SonarQube Scan', 'sonar-reports/sonar-issues.json', 'SonarQube') }
                    }
                }
            }
        }
    }
}
