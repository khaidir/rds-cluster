Arsitektur Akhir:
Write Path: Client → proxy-db-rw:6432 → pg-master:5432
Read Path: Client → proxy-db-ro:6433 → haproxy:5433 → pg-replica-n:5432
Cara Menjalankan:
Jalankan kembali script dengan jumlah replika yang diinginkan:

Detail Endpoint:
Proxy Write (PgBouncer): localhost:6432
Proxy Read (PgBouncer): localhost:6433
Direct Master (HAProxy): localhost:5432
Direct Read (HAProxy): localhost:5433
Grafana Dashboard: http://localhost:3000
HAProxy Stats: http://localhost:8404/stats
Konfigurasi PgBouncer (pgbouncer.ini dan userlist.txt) sekarang di-generate secara otomatis oleh manage.sh berdasarkan variabel di file .env, sehingga sistem ini sangat port
