# Neo4j Docker Performance Tuning Guide

## Problem

Neo4j in Docker runs slow by default because the Docker image ships with minimal settings (~1GB total usable memory). Neo4j Desktop auto-tunes to the host system, but Docker does not.

## Memory Formula

```
Total container RAM = JVM Heap + Page Cache + JVM Overhead (~1GB) + Transaction Memory
```

## Recommended Config for 7GB Container Limit

### neo4j.conf memory settings

```properties
server.memory.heap.initial_size=2g
server.memory.heap.max_size=2g
server.memory.pagecache.size=3500m
db.memory.transaction.total.max=1g
db.memory.transaction.max=512m
```

- Heap initial MUST equal max to avoid GC pauses from resizing.
- Page cache should be as large as possible after heap and overhead — it caches graph store + indexes in memory. Page cache misses = disk reads = slow queries.
- If the graph store is larger than the page cache, prioritize page cache over heap (e.g. heap=1500m, pagecache=4g).

### Docker run flags

```bash
docker run \
  --memory=7g \
  --memory-swap=7g \
  --memory-swappiness=0 \
  --cpus=4 \
  --ulimit nofile=60000:60000 \
  --volume=/path/on/ssd/data:/data \
  --volume=/path/on/ssd/logs:/logs \
  ...
```

- `--memory-swap` equal to `--memory` disables swap (critical for DB performance).
- `--memory-swappiness=0` prevents anonymous page swapping.
- `--ulimit nofile=60000:60000` because Docker default can be as low as 1024; Neo4j needs 40000+.
- Bind-mount `/data` to host SSD — Docker's overlay2 filesystem does copy-on-write which is very slow for databases.

### JVM tuning (add to neo4j.conf)

```properties
server.jvm.additional=-XX:+ExitOnOutOfMemoryError
server.jvm.additional=-XX:G1HeapRegionSize=8m
server.jvm.additional=-XX:MaxGCPauseMillis=200
server.jvm.additional=-XX:InitiatingHeapOccupancyPercent=40
server.jvm.additional=-XX:G1ReservePercent=15
server.jvm.additional=-XX:+ParallelRefProcEnabled
server.jvm.additional=-XX:+UseCompressedOops
server.jvm.additional=-XX:ActiveProcessorCount=4
server.jvm.additional=-XX:+AlwaysPreTouch
server.jvm.additional=-XX:MaxMetaspaceSize=256m
```

- `ActiveProcessorCount` should match `--cpus` value from Docker run.
- `G1HeapRegionSize=8m` for 2GB heap; use 16m if heap is 4GB+.
- `AlwaysPreTouch` pre-allocates heap pages at startup — avoids page faults during queries.

### Bolt thread pool

```properties
server.bolt.thread_pool_min_size=5
server.bolt.thread_pool_max_size=50
server.bolt.thread_pool_keep_alive=5m
```

### Checkpoint I/O

```properties
db.checkpoint.iops.limit=600
```

Set to 1000 on fast NVMe SSDs, or -1 to disable the limit entirely.

## Scaling Guide for Different RAM Budgets

| Container RAM | Heap | Page Cache | Transaction Total | JVM Overhead |
|---------------|------|------------|-------------------|--------------|
| 4GB           | 1g   | 2g         | 512m              | ~1GB         |
| 7GB           | 2g   | 3500m      | 1g                | ~1GB         |
| 12GB          | 4g   | 6g         | 2g                | ~1GB         |
| 20GB          | 6g   | 10g        | 3g                | ~1GB         |
| 28GB          | 8g   | 12g        | 6g                | ~2GB         |

## Verification After Applying

1. `docker stats <container>` — confirm container sees allocated memory/CPU.
2. In Neo4j Browser run `SHOW INDEXES` — no amount of memory fixes a missing index.
3. Check `/logs/gc.log` for long GC pauses if queries are still slow.
4. Run `neo4j-admin server memory-recommendation --memory=7g` inside the container to get Neo4j's own recommendation for your specific setup.
