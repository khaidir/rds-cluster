import psycopg2
from psycopg2 import sql
import time
import os
from dotenv import load_dotenv

load_dotenv(os.path.join(os.path.dirname(__file__), '../.env'))

class DBManager:
    def __init__(self):
        self.host = "localhost"
        self.user = os.getenv("POSTGRES_USER", "admin")
        self.password = os.getenv("POSTGRES_PASSWORD", "securepassword")
        self.dbname = os.getenv("POSTGRES_DB", "rds_db")
        self.port = 5432 # Direct to master

    def get_connection(self, dbname=None):
        return psycopg2.connect(
            host=self.host,
            user=self.user,
            password=self.password,
            dbname=dbname or self.dbname,
            port=self.port,
            connect_timeout=5
        )

    def list_databases(self):
        conn = self.get_connection("postgres")
        cur = conn.cursor()
        cur.execute("SELECT datname FROM pg_database WHERE datistemplate = false;")
        dbs = [r[0] for r in cur.fetchall()]
        cur.close()
        conn.close()
        return dbs

    def create_database(self, name):
        conn = self.get_connection("postgres")
        conn.autocommit = True
        cur = conn.cursor()
        try:
            cur.execute(sql.SQL("CREATE DATABASE {}").format(sql.Identifier(name)))
        finally:
            cur.close()
            conn.close()

    def create_user(self, username, password):
        conn = self.get_connection("postgres")
        conn.autocommit = True
        cur = conn.cursor()
        try:
            cur.execute(sql.SQL("CREATE USER {} WITH PASSWORD %s").format(sql.Identifier(username)), (password,))
        finally:
            cur.close()
            conn.close()

    def execute_query(self, query, dbname=None):
        start_time = time.time()
        conn = self.get_connection(dbname)
        cur = conn.cursor()
        try:
            cur.execute(query)
            if cur.description:
                columns = [desc[0] for desc in cur.description]
                results = cur.fetchall()
                data = [dict(zip(columns, row)) for row in results]
            else:
                conn.commit()
                data = "Query executed successfully"
            status = "success"
        except Exception as e:
            status = f"error: {str(e)}"
            data = None

        execution_time = time.time() - start_time
        cur.close()
        conn.close()
        return {"data": data, "execution_time": execution_time, "status": status}

    def list_tables(self, dbname):
        conn = self.get_connection(dbname)
        cur = conn.cursor()
        cur.execute("""
            SELECT table_name
            FROM information_schema.tables
            WHERE table_schema = 'public'
            ORDER BY table_name;
        """)
        tables = [r[0] for r in cur.fetchall()]
        cur.close()
        conn.close()
        return tables

    def get_table_schema(self, dbname, tablename):
        conn = self.get_connection(dbname)
        cur = conn.cursor()
        cur.execute("""
            SELECT column_name, data_type, is_nullable, column_default
            FROM information_schema.columns
            WHERE table_name = %s
            ORDER BY ordinal_position;
        """, (tablename,))
        columns = [dict(zip(['name', 'type', 'nullable', 'default'], r)) for r in cur.fetchall()]
        cur.close()
        conn.close()
        return columns

    def drop_table(self, dbname, tablename):
        conn = self.get_connection(dbname)
        conn.autocommit = True
        cur = conn.cursor()
        try:
            cur.execute(sql.SQL("DROP TABLE IF EXISTS {} CASCADE").format(sql.Identifier(tablename)))
        finally:
            cur.close()
            conn.close()
