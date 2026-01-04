#!/bin/bash

# Default number of replicas
NUM_REPLICAS=${1:-2}

echo "Setting up RDS Cluster with 1 Master and $NUM_REPLICAS Replicas..."

# Load environment variables
if [ -f .env ]; then
    export $(grep -v '^#' .env | xargs)
fi

# 1. Generate SSL if needed
if [ ! -f config/postgres/ssl/server.key ]; then
    bash scripts/generate-ssl.sh
fi

# Create directories
mkdir -p data/postgres/master data/prometheus data/grafana data/pgadmin
mkdir -p config/pgbouncer/master config/pgbouncer/replica
mkdir -p config/grafana/provisioning/datasources config/grafana/provisioning/dashboards config/grafana/dashboards
mkdir -p config/prometheus config/haproxy config/postgres/master config/postgres/replica config/postgres/ssl

for i in $(seq 1 $NUM_REPLICAS); do
    mkdir -p data/postgres/replica-$i
done

# Generate PgBouncer Userlist
echo "\"$POSTGRES_USER\" \"$POSTGRES_PASSWORD\"" > config/pgbouncer/master/userlist.txt
echo "\"$POSTGRES_USER\" \"$POSTGRES_PASSWORD\"" > config/pgbouncer/replica/userlist.txt

# Generate PgBouncer Configs
cat <<EOF > config/pgbouncer/master/pgbouncer.ini
[databases]
* = host=pg-master port=5432

[pgbouncer]
listen_port = 6432
listen_addr = *
auth_type = md5
auth_file = /etc/pgbouncer/userlist.txt
pool_mode = transaction
max_client_conn = 1000
default_pool_size = 20
admin_users = $POSTGRES_USER
stats_users = $POSTGRES_USER
EOF

cat <<EOF > config/pgbouncer/replica/pgbouncer.ini
[databases]
* = host=haproxy port=5433

[pgbouncer]
listen_port = 6433
listen_addr = *
auth_type = md5
auth_file = /etc/pgbouncer/userlist.txt
pool_mode = transaction
max_client_conn = 1000
default_pool_size = 20
admin_users = $POSTGRES_USER
stats_users = $POSTGRES_USER
EOF

# Generate PostgreSQL Configs
cat <<EOF > config/postgres/master/postgresql.conf
listen_addresses = '*'
max_connections = 200
shared_buffers = 512MB
effective_cache_size = 1536MB
maintenance_work_mem = 128MB
checkpoint_completion_target = 0.9
wal_buffers = 16MB
default_statistics_target = 100
random_page_cost = 1.1
effective_io_concurrency = 200
work_mem = 2621kB
huge_pages = off
min_wal_size = 1GB
max_wal_size = 4GB
wal_level = replica
hot_standby = on
max_wal_senders = 10
max_replication_slots = 10
wal_keep_size = 512MB
archive_mode = on
archive_command = 'test ! -f /var/lib/postgresql/data/archive/%f && cp %p /var/lib/postgresql/data/archive/%f'
ssl = on
ssl_cert_file = '/etc/postgresql/ssl/server.crt'
ssl_key_file = '/etc/postgresql/ssl/server.key'
log_destination = 'stderr'
logging_collector = off
EOF

cat <<EOF > config/postgres/replica/postgresql.conf
listen_addresses = '*'
max_connections = 200
shared_buffers = 512MB
effective_cache_size = 1536MB
maintenance_work_mem = 128MB
checkpoint_completion_target = 0.9
wal_buffers = 16MB
default_statistics_target = 100
random_page_cost = 1.1
effective_io_concurrency = 200
work_mem = 2621kB
huge_pages = off
min_wal_size = 1GB
max_wal_size = 4GB
wal_level = replica
hot_standby = on
max_wal_senders = 10
max_replication_slots = 10
ssl = on
ssl_cert_file = '/etc/postgresql/ssl/server.crt'
ssl_key_file = '/etc/postgresql/ssl/server.key'
log_destination = 'stderr'
logging_collector = off
primary_conninfo = 'host=pg-master port=5432 user=replicator password=$REPLICATION_PASSWORD'
EOF

# Update Master Init Script
cat <<EOF > config/postgres/master/init-replication.sh
#!/bin/bash
set -e
mkdir -p /var/lib/postgresql/data/archive
psql -v ON_ERROR_STOP=1 --username "\$POSTGRES_USER" --dbname "\$POSTGRES_DB" <<-EOSQL
    CREATE USER replicator WITH REPLICATION ENCRYPTED PASSWORD '\$REPLICATION_PASSWORD';
EOSQL
EOF

# 2. Generate docker-compose.yml
cat <<EOF > docker-compose.yml
version: '3.8'

services:
  pg-master:
    image: postgres:16-alpine
    container_name: pg-master
    restart: unless-stopped
    environment:
      POSTGRES_USER: \${POSTGRES_USER}
      POSTGRES_PASSWORD: \${POSTGRES_PASSWORD}
      POSTGRES_DB: \${POSTGRES_DB}
      REPLICATION_PASSWORD: \${REPLICATION_PASSWORD}
    volumes:
      - ./config/postgres/master/postgresql.conf:/etc/postgresql/postgresql.conf
      - ./config/postgres/master/pg_hba.conf:/etc/postgresql/pg_hba.conf
      - ./config/postgres/master/init-replication.sh:/docker-entrypoint-initdb.d/init-replication.sh
      - ./config/postgres/ssl:/etc/postgresql/ssl
      - ./data/postgres/master:/var/lib/postgresql/data
    command: ["postgres", "-c", "config_file=/etc/postgresql/postgresql.conf", "-c", "hba_file=/etc/postgresql/pg_hba.conf"]
    networks:
      - rds-net
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U \${POSTGRES_USER} -d \${POSTGRES_DB}"]
      interval: 10s
      timeout: 5s
      retries: 5
      start_period: 30s

  postgres-exporter-master:
    image: prometheuscommunity/postgres-exporter
    container_name: postgres-exporter-master
    restart: unless-stopped
    environment:
      DATA_SOURCE_NAME: "postgresql://\${POSTGRES_USER}:\${POSTGRES_PASSWORD}@pg-master:5432/\${POSTGRES_DB}?sslmode=disable"
    networks:
      - rds-net
    depends_on:
      pg-master:
        condition: service_healthy

EOF

# Add Replicas to docker-compose.yml
for i in $(seq 1 $NUM_REPLICAS); do
cat <<EOF >> docker-compose.yml
  pg-replica-$i:
    image: postgres:16-alpine
    container_name: pg-replica-$i
    restart: unless-stopped
    environment:
      POSTGRES_USER: \${POSTGRES_USER}
      POSTGRES_PASSWORD: \${POSTGRES_PASSWORD}
      POSTGRES_DB: \${POSTGRES_DB}
      REPLICATION_PASSWORD: \${REPLICATION_PASSWORD}
    volumes:
      - ./config/postgres/replica/postgresql.conf:/etc/postgresql/postgresql.conf
      - ./config/postgres/replica/pg_hba.conf:/etc/postgresql/pg_hba.conf
      - ./config/postgres/ssl:/etc/postgresql/ssl
      - ./data/postgres/replica-$i:/var/lib/postgresql/data
    command: >
      sh -c "
      set -ex;
      chown -R postgres:postgres /var/lib/postgresql/data;
      chmod 700 /var/lib/postgresql/data;
      if [ ! -s /var/lib/postgresql/data/PG_VERSION ]; then
        echo 'Waiting for master to be ready...';
        until pg_isready -h pg-master -U \${POSTGRES_USER} -d \${POSTGRES_DB}; do sleep 2; done;
        echo 'Cleaning data directory...';
        rm -rf /var/lib/postgresql/data/*;
        echo 'Performing base backup from master...';
        PGPASSWORD=\${REPLICATION_PASSWORD} su-exec postgres pg_basebackup -h pg-master -D /var/lib/postgresql/data -U replicator -v -P -R;
        echo 'Base backup completed';
      fi;
      touch /var/lib/postgresql/data/standby.signal;
      chown postgres:postgres /var/lib/postgresql/data/standby.signal;
      exec su-exec postgres postgres -c config_file=/etc/postgresql/postgresql.conf -c hba_file=/etc/postgresql/pg_hba.conf
      "
    networks:
      - rds-net
    depends_on:
      pg-master:
        condition: service_healthy
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U \${POSTGRES_USER} -d \${POSTGRES_DB}"]
      interval: 10s
      timeout: 5s
      retries: 5
      start_period: 60s

  postgres-exporter-replica-$i:
    image: prometheuscommunity/postgres-exporter
    container_name: postgres-exporter-replica-$i
    restart: unless-stopped
    environment:
      DATA_SOURCE_NAME: "postgresql://\${POSTGRES_USER}:\${POSTGRES_PASSWORD}@pg-replica-$i:5432/\${POSTGRES_DB}?sslmode=disable"
    networks:
      - rds-net
    depends_on:
      pg-replica-$i:
        condition: service_healthy

EOF
done

# Add Proxies, HAProxy, Prometheus, Grafana, cAdvisor, pgAdmin
cat <<EOF >> docker-compose.yml
  proxy-db-rw:
    image: edoburu/pgbouncer
    container_name: proxy-db-rw
    restart: unless-stopped
    environment:
      DATABASE_URL: "postgresql://\${POSTGRES_USER}:\${POSTGRES_PASSWORD}@pg-master:5432/\${POSTGRES_DB}"
    volumes:
      - ./config/pgbouncer/master/pgbouncer.ini:/etc/pgbouncer/pgbouncer.ini:ro
      - ./config/pgbouncer/master/userlist.txt:/etc/pgbouncer/userlist.txt:ro
    ports:
      - "6432:6432"
    networks:
      - rds-net
    depends_on:
      pg-master:
        condition: service_healthy

  proxy-db-ro:
    image: edoburu/pgbouncer
    container_name: proxy-db-ro
    restart: unless-stopped
    environment:
      DATABASE_URL: "postgresql://\${POSTGRES_USER}:\${POSTGRES_PASSWORD}@haproxy:5433/\${POSTGRES_DB}"
    volumes:
      - ./config/pgbouncer/replica/pgbouncer.ini:/etc/pgbouncer/pgbouncer.ini:ro
      - ./config/pgbouncer/replica/userlist.txt:/etc/pgbouncer/userlist.txt:ro
    ports:
      - "6433:6433"
    networks:
      - rds-net
    depends_on:
      - haproxy

  pgbouncer-exporter:
    image: prometheuscommunity/pgbouncer-exporter
    container_name: pgbouncer-exporter
    restart: unless-stopped
    environment:
      PGBOUNCER_EXPORTER_CONNECTION_STRING: "postgresql://\${POSTGRES_USER}:\${POSTGRES_PASSWORD}@proxy-db-rw:6432/pgbouncer?sslmode=disable"
    networks:
      - rds-net
    depends_on:
      - proxy-db-rw

  haproxy:
    image: haproxy:2.8-alpine
    container_name: haproxy
    restart: unless-stopped
    volumes:
      - ./config/haproxy/haproxy.cfg:/usr/local/etc/haproxy/haproxy.cfg:ro
    ports:
      - "5432:5432"
      - "5433:5433"
      - "8404:8404"
    networks:
      - rds-net
    depends_on:
      pg-master:
        condition: service_healthy

  cadvisor:
    image: gcr.io/cadvisor/cadvisor:latest
    container_name: cadvisor
    restart: unless-stopped
    privileged: true
    devices:
      - /dev/kmsg:/dev/kmsg
    volumes:
      - /:/rootfs:ro
      - /var/run:/var/run:ro
      - /sys:/sys:ro
      - /var/lib/docker/:/var/lib/docker:ro
      - /dev/disk/:/dev/disk:ro
    ports:
      - "8080:8080"
    networks:
      - rds-net

  prometheus:
    image: prom/prometheus:latest
    container_name: prometheus
    restart: unless-stopped
    volumes:
      - ./config/prometheus/prometheus.yml:/etc/prometheus/prometheus.yml
      - ./data/prometheus:/prometheus
    ports:
      - "9090:9090"
    networks:
      - rds-net

  grafana:
    image: grafana/grafana:latest
    container_name: grafana
    restart: unless-stopped
    environment:
      GF_SECURITY_ADMIN_PASSWORD: \${GRAFANA_ADMIN_PASSWORD}
    volumes:
      - ./config/grafana/provisioning:/etc/grafana/provisioning
      - ./config/grafana/dashboards:/var/lib/grafana/dashboards
      - ./data/grafana:/var/lib/grafana
    ports:
      - "3000:3000"
    networks:
      - rds-net
    depends_on:
      - prometheus

  pgadmin:
    image: dpage/pgadmin4:latest
    container_name: pgadmin
    restart: unless-stopped
    environment:
      PGADMIN_DEFAULT_EMAIL: "admin@admin.com"
      PGADMIN_DEFAULT_PASSWORD: "\${POSTGRES_PASSWORD}"
      PGADMIN_CONFIG_SERVER_MODE: "False"
    volumes:
      - ./data/pgadmin:/var/lib/pgadmin
    ports:
      - "5050:80"
    networks:
      - rds-net
    depends_on:
      - pg-master

networks:
  rds-net:
    driver: bridge
EOF

# 3. Generate HAProxy Config
cat <<EOF > config/haproxy/haproxy.cfg
global
    log stdout format raw local0
    maxconn 4096

defaults
    log global
    mode tcp
    option tcplog
    timeout connect 5s
    timeout client 30m
    timeout server 30m

frontend postgres-master
    bind *:5432
    default_backend pg-master

frontend postgres-replica
    bind *:5433
    default_backend pg-replicas

frontend stats
    bind *:8404
    mode http
    stats enable
    stats uri /stats
    stats refresh 10s

backend pg-master
    server master pg-master:5432 check

backend pg-replicas
    balance roundrobin
EOF

for i in $(seq 1 $NUM_REPLICAS); do
    echo "    server replica$i pg-replica-$i:5432 check" >> config/haproxy/haproxy.cfg
done

# 4. Generate Prometheus Config
cat <<EOF > config/prometheus/prometheus.yml
global:
  scrape_interval: 15s
  evaluation_interval: 15s

scrape_configs:
  - job_name: 'prometheus'
    static_configs:
      - targets: ['localhost:9090']

  - job_name: 'postgres-exporter'
    static_configs:
      - targets: ['postgres-exporter-master:9187']
EOF

for i in $(seq 1 $NUM_REPLICAS); do
    echo "      - targets: ['postgres-exporter-replica-$i:9187']" >> config/prometheus/prometheus.yml
done

cat <<EOF >> config/prometheus/prometheus.yml
  - job_name: 'pgbouncer-exporter'
    static_configs:
      - targets: ['pgbouncer-exporter:9127']
  - job_name: 'cadvisor'
    static_configs:
      - targets: ['cadvisor:8080']
EOF

# 5. Generate Grafana Provisioning
cat <<EOF > config/grafana/provisioning/datasources/datasource.yml
apiVersion: 1
datasources:
  - name: Prometheus
    type: prometheus
    access: proxy
    url: http://prometheus:9090
    isDefault: true
EOF

cat <<EOF > config/grafana/provisioning/dashboards/dashboard.yml
apiVersion: 1
providers:
  - name: 'RDS Cluster'
    orgId: 1
    folder: ''
    type: file
    disableDeletion: false
    editable: true
    options:
      path: /var/lib/grafana/dashboards
EOF

# Create a comprehensive dashboard JSON
cat <<EOF > config/grafana/dashboards/postgres-cluster.json
{
  "annotations": { "list": [] },
  "editable": true,
  "fiscalYearStartMonth": 0,
  "graphTooltip": 0,
  "id": 1,
  "links": [],
  "liveNow": false,
  "panels": [
    {
      "title": "PostgreSQL Status (Up/Down)",
      "type": "stat",
      "gridPos": { "h": 4, "w": 24, "x": 0, "y": 0 },
      "targets": [
        { "expr": "pg_up", "legendFormat": "{{instance}}" }
      ],
      "options": {
        "colorMode": "background",
        "graphMode": "none",
        "justifyMode": "auto",
        "orientation": "horizontal",
        "reduceOptions": { "calcs": ["lastNotNull"], "fields": "", "values": false },
        "textMode": "auto"
      }
    },
    {
      "title": "Container CPU Usage",
      "type": "timeseries",
      "gridPos": { "h": 8, "w": 12, "x": 0, "y": 4 },
      "targets": [
        { "expr": "rate(container_cpu_usage_seconds_total{container_label_com_docker_compose_project=\"rds\"}[5m])", "legendFormat": "{{name}}" }
      ]
    },
    {
      "title": "Container Memory Usage",
      "type": "timeseries",
      "gridPos": { "h": 8, "w": 12, "x": 12, "y": 4 },
      "targets": [
        { "expr": "container_memory_usage_bytes{container_label_com_docker_compose_project=\"rds\"}", "legendFormat": "{{name}}" }
      ]
    },
    {
      "title": "Network Traffic (RX/TX)",
      "type": "timeseries",
      "gridPos": { "h": 8, "w": 24, "x": 0, "y": 12 },
      "targets": [
        { "expr": "rate(container_network_receive_bytes_total{container_label_com_docker_compose_project=\"rds\"}[5m])", "legendFormat": "RX: {{name}}" },
        { "expr": "rate(container_network_transmit_bytes_total{container_label_com_docker_compose_project=\"rds\"}[5m])", "legendFormat": "TX: {{name}}" }
      ]
    },
    {
      "title": "Active Connections per Database",
      "type": "timeseries",
      "gridPos": { "h": 8, "w": 12, "x": 0, "y": 20 },
      "targets": [
        { "expr": "pg_stat_activity_count", "legendFormat": "{{instance}} - {{datname}}" }
      ]
    },
    {
      "title": "Transaction Rate (Commits/Rollbacks)",
      "type": "timeseries",
      "gridPos": { "h": 8, "w": 12, "x": 12, "y": 20 },
      "targets": [
        { "expr": "rate(pg_stat_database_xact_commit[5m])", "legendFormat": "Commits: {{datname}}" },
        { "expr": "rate(pg_stat_database_xact_rollback[5m])", "legendFormat": "Rollbacks: {{datname}}" }
      ]
    }
  ],
  "refresh": "10s",
  "schemaVersion": 36,
  "style": "dark",
  "tags": ["rds", "postgres"],
  "templating": { "list": [] },
  "time": { "from": "now-15m", "to": "now" },
  "timepicker": {},
  "timezone": "",
  "title": "PostgreSQL RDS Cluster Monitoring",
  "uid": "rds-overview",
  "version": 2
}
EOF

echo "Configuration generated. Starting containers..."
# Use up -d --remove-orphans to scale without downtime and preserve data
docker compose up -d --remove-orphans
