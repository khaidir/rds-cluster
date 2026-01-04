#!/bin/bash

# Generate SSL certificates for PostgreSQL
mkdir -p config/postgres/ssl
openssl req -new -x509 -days 3650 -nodes -text -out config/postgres/ssl/server.crt \
  -keyout config/postgres/ssl/server.key -subj "/CN=postgres-cluster"

# Set proper permissions (600 for key, 644 for cert)
chmod 600 config/postgres/ssl/server.key
chmod 644 config/postgres/ssl/server.crt

echo "SSL certificates generated successfully"
