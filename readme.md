# 🚀 PostgreSQL High Availability (HA) Cluster Manager

Sistem manajemen cluster PostgreSQL High Availability yang modern dengan fitur auto-scaling, monitoring real-time, dan antarmuka web yang elegan.

## 🏗️ Arsitektur Sistem

Sistem ini menggunakan kombinasi **PgBouncer** untuk connection pooling dan **HAProxy** untuk load balancing replika baca.

- **Write Path**: `Client` → `proxy-db-rw (PgBouncer:6432)` → `pg-master:5432`
- **Read Path**: `Client` → `proxy-db-ro (PgBouncer:6433)` → `haproxy:5433` → `pg-replica-n:5432`

## ✨ Fitur Utama

- **Modern Web UI**: Dashboard berbasis Glassmorphism untuk mengelola cluster.
- **Zero-Downtime Scaling**: Tambah atau kurangi replika tanpa mematikan master.
- **SQL Editor & AI**: Editor SQL terintegrasi dengan asisten AI untuk pembuatan query.
- **Full Monitoring**: Integrasi Prometheus & Grafana untuk metrik performa.
- **Security**: Koneksi antar node diamankan dengan SSL/TLS.
- **Connection Pooling**: Efisiensi koneksi menggunakan PgBouncer.

## 🛠️ Prasyarat

- Docker & Docker Compose
- Python 3.9+ (untuk Manager UI)
- Bash Shell (Linux/macOS)

## 🚀 Cara Menjalankan

### 1. Persiapan Environment
Salin file `.env.example` ke `.env` dan sesuaikan kredensial Anda:
```bash
cp .env.example .env
```

### 2. Jalankan Cluster
Gunakan script `manage.sh` untuk menginisialisasi cluster (default 2 replika):
```bash
./manage.sh 2
```

### 3. Jalankan Manager UI
Jalankan dashboard web untuk manajemen visual:
```bash
./run_manager.sh
```
Akses dashboard di: **[http://localhost:8000](http://localhost:8000)**

## 📊 Detail Endpoint

| Layanan | Endpoint | Deskripsi |
| :--- | :--- | :--- |
| **Proxy Write** | `localhost:6432` | PgBouncer (RW) -> Master |
| **Proxy Read** | `localhost:6433` | PgBouncer (RO) -> HAProxy -> Replicas |
| **Direct Master** | `localhost:5432` | HAProxy -> Master |
| **Direct Read** | `localhost:5433` | HAProxy -> Replicas |
| **Grafana** | `http://localhost:3000` | Dashboard Monitoring |
| **HAProxy Stats** | `http://localhost:8404/stats` | Statistik Load Balancer |
| **pgAdmin** | `http://localhost:5050` | Database Management Tool |

## 📁 Struktur Proyek

- `manager/`: Source code FastAPI untuk Web UI.
- `config/`: Konfigurasi PostgreSQL, HAProxy, PgBouncer, dan Prometheus.
- `scripts/`: Script utilitas (SSL generation, dll).
- `data/`: Direktori penyimpanan data (diabaikan oleh Git).
- `manage.sh`: Script orkestrasi utama.

---
Dibuat dengan ❤️ untuk manajemen database yang lebih mudah.
