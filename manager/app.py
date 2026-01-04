from fastapi import FastAPI, HTTPException, Depends
from fastapi.staticfiles import StaticFiles
from fastapi.responses import FileResponse
from pydantic import BaseModel
from typing import List, Optional
import os
import requests

from .models import init_db, SessionLocal, ClusterState, QueryLog
from .orchestrator import Orchestrator
from .db_manager import DBManager

app = FastAPI()
init_db()

# Get base path (parent of manager folder)
BASE_PATH = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
orchestrator = Orchestrator(BASE_PATH)
db_manager = DBManager()

class ScaleRequest(BaseModel):
    replicas: int

class QueryRequest(BaseModel):
    query: str
    database: Optional[str] = None

class DBRequest(BaseModel):
    name: str

class UserRequest(BaseModel):
    username: str
    password: str

class AIRequest(BaseModel):
    prompt: str

@app.get("/")
async def read_index():
    return FileResponse(os.path.join(os.path.dirname(__file__), "static/index.html"))

@app.get("/api/containers")
async def get_containers():
    return orchestrator.get_containers()

@app.post("/api/cluster/scale")
async def scale_cluster(req: ScaleRequest):
    return orchestrator.scale(req.replicas)

@app.get("/api/databases")
async def list_databases():
    return db_manager.list_databases()

@app.post("/api/databases")
async def create_database(req: DBRequest):
    db_manager.create_database(req.name)
    return {"message": f"Database {req.name} created"}

@app.get("/api/databases/{dbname}/tables")
async def list_tables(dbname: str):
    return db_manager.list_tables(dbname)

@app.get("/api/databases/{dbname}/tables/{tablename}/schema")
async def get_table_schema(dbname: str, tablename: str):
    return db_manager.get_table_schema(dbname, tablename)

@app.delete("/api/databases/{dbname}/tables/{tablename}")
async def drop_table(dbname: str, tablename: str):
    db_manager.drop_table(dbname, tablename)
    return {"message": f"Table {tablename} dropped"}

@app.post("/api/users")
async def create_user(req: UserRequest):
    db_manager.create_user(req.username, req.password)
    return {"message": f"User {req.username} created"}

@app.post("/api/query")
async def execute_query(req: QueryRequest):
    result = db_manager.execute_query(req.query, req.database)
    # Log to SQLite
    db = SessionLocal()
    log = QueryLog(
        query=req.query,
        execution_time=result["execution_time"],
        status=result["status"]
    )
    db.add(log)
    db.commit()
    db.close()
    return result

@app.get("/api/logs")
async def get_logs():
    db = SessionLocal()
    logs = db.query(QueryLog).order_by(QueryLog.timestamp.desc()).limit(50).all()
    db.close()
    return logs

@app.post("/api/ai/generate")
async def ai_generate_sql(req: AIRequest):
    # This is a simple "Free AI" integration using a public API or a mock
    # For a real production app, you would use Groq, OpenAI, or Gemini here.
    # We'll use a simple prompt-based logic for demonstration.
    prompt = req.prompt.lower()

    # Simple heuristic-based "AI" for common SQL tasks
    if "list" in prompt and "table" in prompt:
        sql = "SELECT table_name FROM information_schema.tables WHERE table_schema = 'public';"
    elif "create" in prompt and "table" in prompt:
        sql = "CREATE TABLE example (id SERIAL PRIMARY KEY, name TEXT, created_at TIMESTAMP DEFAULT NOW());"
    elif "select" in prompt or "show" in prompt:
        sql = "SELECT * FROM your_table_name LIMIT 10;"
    elif "count" in prompt:
        sql = "SELECT count(*) FROM your_table_name;"
    else:
        # Fallback to a generic select
        sql = f"-- AI Generated SQL for: {req.prompt}\nSELECT * FROM information_schema.tables LIMIT 5;"

    return {"sql": sql}

# Mount static files
app.mount("/static", StaticFiles(directory=os.path.join(os.path.dirname(__file__), "static")), name="static")
