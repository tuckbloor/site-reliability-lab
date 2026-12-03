#!/bin/sh
set -eu

config=/data/sentinel.conf
if [ ! -s "$config" ]; then
    umask 077
    cat > "$config" <<EOF
bind 0.0.0.0
port 26379
protected-mode no
dir /data
sentinel resolve-hostnames no
sentinel announce-hostnames no
sentinel announce-ip $SENTINEL_NODE
sentinel monitor sre-cache 10.253.251.11 6379 2
sentinel down-after-milliseconds sre-cache 4000
sentinel failover-timeout sre-cache 30000
sentinel parallel-syncs sre-cache 1
EOF
fi

# Translate persisted peer addresses without resetting Sentinel's election state.
sed -i -E \
    -e 's/^sentinel (resolve-hostnames|announce-hostnames) yes$/sentinel \1 no/' \
    -e 's/^sentinel announce-ip .*/sentinel announce-ip '"$SENTINEL_NODE"'/' \
    -e 's/[[:space:]]redis 6379/ 10.253.251.11 6379/g' \
    -e 's/[[:space:]]redis-replica-1 6379/ 10.253.251.12 6379/g' \
    -e 's/[[:space:]]redis-replica-2 6379/ 10.253.251.13 6379/g' \
    -e 's/[[:space:]]redis-sentinel-1 26379/ 10.253.251.21 26379/g' \
    -e 's/[[:space:]]redis-sentinel-2 26379/ 10.253.251.22 26379/g' \
    -e 's/[[:space:]]redis-sentinel-3 26379/ 10.253.251.23 26379/g' \
    "$config"

exec docker-entrypoint.sh redis-server "$config" --sentinel
