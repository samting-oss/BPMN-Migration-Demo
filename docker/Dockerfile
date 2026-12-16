FROM eclipse-temurin:21-jre
ARG CAMUNDA_VERSION=7.24.0
RUN apt-get update && apt-get install -y --no-install-recommends curl && rm -rf /var/lib/apt/lists/* \
 && mkdir /camunda && curl -fsSL "https://downloads.camunda.cloud/release/camunda-bpm/run/7.24/camunda-bpm-run-${CAMUNDA_VERSION}.tar.gz" | tar xz -C /camunda
WORKDIR /camunda
EXPOSE 8080
CMD ["./start.sh", "--webapps", "--rest", "--example"]
