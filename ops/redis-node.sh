#!/bin/sh
set -eu

config=/data/redis.conf
if [ ! -s "$config" ]; then
    umask 077
    cat > "$config" <<EOF
bind 0.0.0.0
port 6379
protected-mode no
appendonly yes
dir /data
replica-announce-ip $REDIS_NODE
replica-announce-port 6379
min-replicas-to-write 1
min-replicas-max-lag 4
EOF
    if [ -n "${REDIS_INITIAL_UPSTREAM:-}" ]; then
        printf 'replicaof %s 6379\n' "$REDIS_INITIAL_UPSTREAM" >> "$config"
    fi
fi

# Preserve data and the elected role when migrating existing nodes to fixed addresses.
sed -i -E \
    -e 's/^replica-announce-ip .*/replica-announce-ip '"$REDIS_NODE"'/' \
    -e 's/^replicaof redis 6379$/replicaof 10.253.251.11 6379/' \
    -e 's/^replicaof redis-replica-1 6379$/replicaof 10.253.251.12 6379/' \
    -e 's/^replicaof redis-replica-2 6379$/replicaof 10.253.251.13 6379/' \
    "$config"

exec docker-entrypoint.sh redis-server "$config"
