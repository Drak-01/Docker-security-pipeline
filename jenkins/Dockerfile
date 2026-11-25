FROM jenkins/jenkins:2.580.2-lts-alpine@sha256:36ec665a8d5db42c9087d980b609a02c2a1f5d20c283b1c5e0eeda0b159edede


LABEL org.opencontainers.image.title="Jenkins - Docker Security Pipeline"

USER root

# Trivy + client Docker (uniquement le CLI, pas le démon)
RUN apt-get update \
 && apt-get install -y --no-install-recommends wget gnupg ca-certificates docker-cli \
 && wget -qO - https://aquasecurity.github.io/trivy-repo/deb/public.key | gpg --dearmor -o /usr/share/keyrings/trivy.gpg \
 && echo "deb [signed-by=/usr/share/keyrings/trivy.gpg] https://aquasecurity.github.io/trivy-repo/deb generic main" > /etc/apt/sources.list.d/trivy.list \
 && apt-get update \
 && apt-get install -y --no-install-recommends trivy \
 && rm -rf /var/lib/apt/lists/*

USER jenkins

# Plugins nécessaires au pipeline
RUN jenkins-plugin-cli --plugins \
    workflow-aggregator \
    git \
    sonar \
    credentials-binding \
    htmlpublisher