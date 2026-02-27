#!/usr/bin/env bash

set -euo pipefail

docker compose -f docker-compose-multiple-instances.yml up -d

until docker exec neo4j-1 neo4j status > /dev/null 2>&1; do
    sleep 2
done

until docker exec neo4j-2 neo4j status > /dev/null 2>&1; do
    sleep 2
done

docker exec --user root neo4j-1 chmod -R 777 /var/lib/neo4j/import
docker exec --user root neo4j-2 chmod -R 777 /var/lib/neo4j/import
