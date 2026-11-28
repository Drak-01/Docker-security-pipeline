FROM jenkins/jenkins:2.580.2-lts-alpine@sha256:36ec665a8d5db42c9087d980b609a02c2a1f5d20c283b1c5e0eeda0b159edede

LABEL org.opencontainers.image.title="Jenkins - Docker Security Pipeline"

USER root

# Aligné sur la version de local/trivy:server
ARG TRIVY_VERSION=0.76.2

# Trivy en mode client uniquement (la base de vulnérabilités est sur trivy-server)
RUN set -eux; \
    apk add --no-cache ca-certificates libstdc++ libgcc jp; \
    cd /tmp; \
    f="trivy_${TRIVY_VERSION}_Linux-64bit.tar.gz"; \
    base="https://github.com/aquasecurity/trivy/releases/download/v${TRIVY_VERSION}"; \
    curl -fsSLO "${base}/${f}"; \
    curl -fsSLO "${base}/trivy_${TRIVY_VERSION}_checksums.txt"; \
    grep " ${f}\$" "trivy_${TRIVY_VERSION}_checksums.txt" | sha256sum -c -; \
    tar -xzf "${f}" trivy; \
    install -m 0755 trivy /usr/local/bin/trivy; \
    rm -f /tmp/trivy*; \
    trivy --version

USER jenkins

ENV TRIVY_CACHE_DIR=/tmp/trivy

COPY --chown=jenkins:jenkins plugins.txt /usr/share/jenkins/ref/plugins.txt
RUN jenkins-plugin-cli --plugin-file /usr/share/jenkins/ref/plugins.txt