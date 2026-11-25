FROM jenkins/jenkins:2.580.2-lts-alpine@sha256:36ec665a8d5db42c9087d980b609a02c2a1f5d20c283b1c5e0eeda0b159edede

LABEL org.opencontainers.image.title="Jenkins - Docker Security Pipeline"

USER root

# Trivy + Docker CLI pour Alpine
RUN apk add --no-cache \
    wget \
    ca-certificates \
    docker-cli \
    trivy

# Revenir à l'utilisateur Jenkins
USER jenkins

# Plugins nécessaires au pipeline
RUN jenkins-plugin-cli --plugins \
    workflow-aggregator \
    git \
    sonar \
    credentials-binding \
    htmlpublisher
