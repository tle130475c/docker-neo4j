#!/usr/bin/env bash

set -euo pipefail

docker compose up -d

until docker exec neo4j-container neo4j status > /dev/null 2>&1; do
    sleep 2
done

docker exec --user root neo4j-container chmod -R 777 /var/lib/neo4j/import
