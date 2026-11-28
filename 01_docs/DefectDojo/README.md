



docker compose build nginx-pipeline &&
docker compose run --rm --no-deps --no-build --entrypoint nginx nginx-pipeline -t &&
docker compose up -d --no-deps --no-build nginx-pipeline