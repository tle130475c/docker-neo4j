#!/usr/bin/env bash

set -euo pipefail

# =============================================================================
# Neo4j High-Performance Docker Launcher
#
# Usage:
#   ./start_high_performance.sh [CONTAINER_RAM] [DATA_DIR]
#
# Examples:
#   ./start_high_performance.sh                     # 18GB RAM, data in ./neo4j-data
#   ./start_high_performance.sh 12g                 # 12GB RAM
#   ./start_high_performance.sh 18g /mnt/ssd/neo4j  # 18GB RAM, custom data dir
# =============================================================================

CONTAINER_RAM="${1:-18g}"
DATA_DIR="${2:-$(pwd)/neo4j-data}"
LOGS_DIR="${DATA_DIR}/logs"

# Parse the numeric part of the RAM string (e.g., "7g" -> 7, "12g" -> 12)
RAM_NUM="${CONTAINER_RAM%[gG]}"

# Memory allocation based on container RAM budget
# Format: HEAP|PAGECACHE|TX_TOTAL|TX_MAX|G1_REGION
# Formula: Container RAM = Heap + Page Cache + JVM Overhead (~1GB) + Transaction Memory
declare -A PROFILES=(
    [4]="1g|2g|512m|512m|8m"
    [7]="2g|3500m|1g|512m|8m"
    [12]="4g|6g|2g|1g|16m"
    [18]="4g|6g|6g|5g|16m"
    [20]="4g|8g|6g|5g|16m"
    [28]="6g|12g|8g|6g|16m"
)

if [[ -v "PROFILES[$RAM_NUM]" ]]; then
    IFS='|' read -r HEAP PAGECACHE TX_TOTAL TX_MAX G1_REGION <<< "${PROFILES[$RAM_NUM]}"
else
    echo "No preset for ${CONTAINER_RAM} RAM. Available presets: 4g, 7g, 12g, 18g, 20g, 28g"
    echo "Using 18g defaults. Set NEO4J_HEAP_SIZE, NEO4J_PAGECACHE_SIZE, etc. manually for custom sizes."
    HEAP="4g"
    PAGECACHE="6g"
    TX_TOTAL="6g"
    TX_MAX="5g"
    G1_REGION="16m"
fi

# Determine CPU count: use available cores, capped at 8
AVAILABLE_CPUS=$(nproc 2>/dev/null || echo 4)
CPUS=$(( AVAILABLE_CPUS > 8 ? 8 : AVAILABLE_CPUS ))

# Set checkpoint IOPS based on whether data dir is on NVMe
CHECKPOINT_IOPS=600
if [[ -d "$DATA_DIR" ]]; then
    DEVICE=$(df "$DATA_DIR" 2>/dev/null | tail -1 | awk '{print $1}')
    if [[ -n "$DEVICE" ]] && lsblk -dno ROTA "${DEVICE%[0-9]*}" 2>/dev/null | grep -q '^0$'; then
        CHECKPOINT_IOPS=1000
    fi
fi

echo "============================================="
echo " Neo4j High-Performance Docker"
echo "============================================="
echo " Container RAM : $CONTAINER_RAM"
echo " CPUs          : $CPUS"
echo " Heap          : $HEAP"
echo " Page Cache    : $PAGECACHE"
echo " TX Total Max  : $TX_TOTAL"
echo " TX Max        : $TX_MAX"
echo " G1 Region     : $G1_REGION"
echo " Checkpoint IO : $CHECKPOINT_IOPS IOPS"
echo " Data Dir      : $DATA_DIR"
echo " Logs Dir      : $LOGS_DIR"
echo "============================================="

# Create directories if they don't exist
mkdir -p "$DATA_DIR" "$LOGS_DIR"

# Export environment for docker compose
export NEO4J_CONTAINER_RAM="$CONTAINER_RAM"
export NEO4J_DATA_DIR="$DATA_DIR"
export NEO4J_LOGS_DIR="$LOGS_DIR"
export NEO4J_HEAP_SIZE="$HEAP"
export NEO4J_PAGECACHE_SIZE="$PAGECACHE"
export NEO4J_TX_TOTAL_MAX="$TX_TOTAL"
export NEO4J_TX_MAX="$TX_MAX"
export NEO4J_G1_REGION_SIZE="$G1_REGION"
export NEO4J_CPUS="$CPUS"
export NEO4J_CHECKPOINT_IOPS="$CHECKPOINT_IOPS"

docker compose -f docker-compose-high-performance.yml up -d

echo "Waiting for Neo4j to become ready..."
until docker exec neo4j-container cypher-shell -u neo4j -p 12345678 'RETURN 1' > /dev/null 2>&1; do
    sleep 3
done

docker exec --user root neo4j-container chmod -R 777 /var/lib/neo4j/import

echo ""
echo "Neo4j is ready!"
echo "  Browser : http://localhost:7474"
echo "  Bolt    : bolt://localhost:7687"
echo ""
echo "Verify settings:"
echo "  docker stats neo4j-container"
echo "  docker exec neo4j-container cat /var/lib/neo4j/conf/neo4j.conf | grep memory"
