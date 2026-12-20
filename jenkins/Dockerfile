FROM jenkins/jenkins:2.580.2-lts-alpine@sha256:36ec665a8d5db42c9087d980b609a02c2a1f5d20c283b1c5e0eeda0b159edede

LABEL org.opencontainers.image.title="Jenkins - Docker Security Pipeline"

USER root

# Aligné sur la version de local/trivy:server
ARG TRIVY_VERSION=0.76.2
ARG GITLEAKS_VERSION=8.30.1


# pipefail : une erreur dans le grep ne doit pas masquer l'échec de la vérification (DL4006)
SHELL ["/bin/ash", "-o", "pipefail", "-c"]

# Trivy en mode client uniquement (la base de vulnérabilités est sur trivy-server)
WORKDIR /tmp
# hadolint ignore=DL3018
RUN set -eux; \
    apk add --no-cache ca-certificates libstdc++ libgcc jq; \
    f="trivy_${TRIVY_VERSION}_Linux-64bit.tar.gz"; \
    base="https://github.com/aquasecurity/trivy/releases/download/v${TRIVY_VERSION}"; \
    curl -fsSLO "${base}/${f}"; \
    curl -fsSLO "${base}/trivy_${TRIVY_VERSION}_checksums.txt"; \
    grep " ${f}\$" "trivy_${TRIVY_VERSION}_checksums.txt" | sha256sum -c -; \
    tar -xzf "${f}" trivy; \
    install -m 0755 trivy /usr/local/bin/trivy; \
    rm -f /tmp/trivy*; \
    trivy --version
# Gitleaks : recherche de secrets dans le code et l'historique Git
RUN set -eux; \
    f="gitleaks_${GITLEAKS_VERSION}_linux_x64.tar.gz"; \
    base="https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}"; \
    curl -fsSLO "${base}/${f}"; \
    curl -fsSLO "${base}/gitleaks_${GITLEAKS_VERSION}_checksums.txt"; \
    grep " ${f}\$" "gitleaks_${GITLEAKS_VERSION}_checksums.txt" | sha256sum -c -; \
    tar -xzf "${f}" gitleaks; \
    install -m 0755 gitleaks /usr/local/bin/gitleaks; \
    rm -f /tmp/gitleaks*; \
    gitleaks version
WORKDIR /

# Hadolint et Cosign : binaires copiés depuis des images épinglées par digest
COPY --from=hadolint/hadolint:v2.15.1-alpine@sha256:a1d49ae1a4e83c1dbad26b8c1ad7588c8bd1e04f4866b34ad3cac50335198552 \
     /bin/hadolint /usr/local/bin/hadolint
COPY --from=ghcr.io/sigstore/cosign/cosign:v3.1.4@sha256:0f06154836d2de34f887a5c273506d52ca43edaa1d9e53e6510fa78a48f69c2d \
     /ko-app/cosign /usr/local/bin/cosign

USER 1000:1000

ENV TRIVY_CACHE_DIR=/tmp/trivy

COPY --chown=1000:1000 plugins.txt /usr/share/jenkins/ref/plugins.txt
RUN jenkins-plugin-cli --plugin-file /usr/share/jenkins/ref/plugins.txt