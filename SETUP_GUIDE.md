# PostgreSQL RDS Cluster - High Availability Setup

## Arsitektur Cluster
Platform RDS PostgreSQL dengan setup High Availability (HA) yang lengkap:
- **1 Master Node** (Read/Write)
- **N Replica Nodes** (Read-Only, dynamically scalable)
- **PgBouncer** untuk connection pooling
- **HAProxy** untuk load balancing
- **Prometheus + Grafana** untuk monitoring
- **cAdvisor** untuk container metrics

## Perbaikan yang Dilakukan

### 1. **SSL Certificate Permissions**
   - Menghapus `chown` yang menyebabkan permission error
   - Set proper permissions: 600 untuk key, 644 untuk cert

### 2. **Replication Setup**
   - Menambahkan proper `pg_basebackup` command dengan PGPASSWORD
   - Menambahkan `standby.signal` untuk hot standby mode
   - Menambahkan wait mechanism untuk master readiness
   - Menggunakan `-R` flag untuk auto-generate replication config

### 3. **Container Orchestration**
   - Menambahkan `restart: unless-stopped` untuk auto-recovery
   - Menambahkan `healthcheck` dengan `start_period` untuk initialization
   - Menggunakan `depends_on` dengan condition `service_healthy`
   - Proper `entrypoint` untuk replicas dengan initialization logic

### 4. **Monitoring - Grafana Dashboards**
   - Dashboard dengan metrics:
     - Active Connections per database
     - Container Memory Usage
     - Container CPU Usage
     - Network Traffic (RX/TX)
     - PostgreSQL Status (up/down)
     - Transaction Rate (commits/rollbacks)
   - Auto-refresh setiap 10 detik

### 5. **Container Metrics - cAdvisor**
   - Mengumpulkan resource metrics dari semua containers
   - Expose metrics ke Prometheus
   - Monitoring: CPU, Memory, Network, Disk I/O

### 6. **HAProxy Improvements**
   - Menambahkan `option tcp-check` untuk health checking
   - Stats page dengan admin interface

## Endpoints

| Service | Port | Purpose | Connection String |
|---------|------|---------|-------------------|
| **proxy-db-rw** | 6432 | Write to Master via PgBouncer | `postgresql://admin:securepassword@localhost:6432/rds_db` |
| **proxy-db-ro** | 6433 | Read from Replicas via PgBouncer | `postgresql://admin:securepassword@localhost:6433/rds_db` |
| Direct Master | 5432 | Direct access to Master | `postgresql://admin:securepassword@localhost:5432/rds_db` |
| Direct Replicas | 5433 | Direct access to Replicas (load balanced) | `postgresql://admin:securepassword@localhost:5433/rds_db` |
| Grafana | 3000 | Monitoring Dashboard | `http://localhost:3000` (admin/admin) |
| pgAdmin | 5050 | Database GUI | `http://localhost:5050` (admin@admin.com) |
| Prometheus | 9090 | Metrics Storage | `http://localhost:9090` |
| HAProxy Stats | 8404 | Load Balancer Stats | `http://localhost:8404/stats` |
| cAdvisor | 8080 | Container Metrics | `http://localhost:8080` |

## Penggunaan

### Start Cluster
```bash
./manage.sh 3  # Start dengan 3 replicas
```

### Check Status
```bash
docker compose ps
docker compose logs -f pg-master
docker compose logs -f pg-replica-1
```

### Verifikasi Replication
```bash
# Pada Master - cek replication status
docker exec -it pg-master psql -U admin -d rds_db -c "SELECT * FROM pg_stat_replication;"

# Pada Replica - cek apakah dalam recovery mode
docker exec -it pg-replica-1 psql -U admin -d rds_db -c "SELECT pg_is_in_recovery();"
```

### Test Write/Read
```bash
# Write ke Master via PgBouncer
psql "postgresql://admin:securepassword@localhost:6432/rds_db" \
  -c "CREATE TABLE test (id SERIAL PRIMARY KEY, data TEXT);"
psql "postgresql://admin:securepassword@localhost:6432/rds_db" \
  -c "INSERT INTO test (data) VALUES ('test data');"

# Read dari Replica via PgBouncer
psql "postgresql://admin:securepassword@localhost:6433/rds_db" \
  -c "SELECT * FROM test;"
```

## Monitoring di Grafana

1. Akses Grafana: `http://localhost:3000`
2. Login: `admin` / `admin` (atau sesuai `.env`)
3. Dashboard sudah ter-provisioning otomatis: **PostgreSQL RDS Cluster Monitoring**
4. Metrics yang dimonitor:
   - PostgreSQL: Connections, Transactions, Database size
   - Containers: CPU, Memory, Network traffic
   - PgBouncer: Connection pool status

## Best Practices yang Diimplementasikan

1. **Connection Pooling** - PgBouncer dengan `transaction` mode
2. **Load Balancing** - HAProxy dengan round-robin untuk reads
3. **Health Checking** - Semua services memiliki healthcheck
4. **Auto Recovery** - Restart policy untuk semua containers
5. **Replication** - Streaming replication dengan hot standby
6. **Monitoring** - Full stack monitoring dengan Prometheus + Grafana
7. **Security** - SSL ready, md5 authentication, password dari .env

## Troubleshooting

### Replicas tidak sync
```bash
# Cek replication lag
docker exec -it pg-master psql -U admin -c "SELECT client_addr, state, sync_state, replay_lag FROM pg_stat_replication;"
```

### Container restart terus
```bash
docker compose logs <container_name>
```

### HAProxy menunjukkan backend down
- Tunggu hingga healthcheck selesai (start_period)
- Verify PostgreSQL sedang running: `docker compose ps`
