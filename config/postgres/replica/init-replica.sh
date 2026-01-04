#!/bin/bash
set -e

# This script runs inside the replica container to setup replication

# Check if data directory is empty or not initialized
if [ ! -s "$PGDATA/PG_VERSION" ]; then
    echo "Data directory is empty. Running pg_basebackup..."

    # Wait for master to be ready
    until pg_isready -h pg-master -U replicator -d postgres; do
        echo "Waiting for master to be ready..."
        sleep 2
    done

    # Perform base backup from master
    rm -rf "$PGDATA"/*
    pg_basebackup -h pg-master -D "$PGDATA" -U replicator -v -P -W -R

    echo "Base backup completed successfully"
fi

# Create standby.signal to enable hot standby mode
touch "$PGDATA/standby.signal"

echo "Replica initialization completed"
