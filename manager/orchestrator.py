import subprocess
import os
import docker

client = docker.from_env()

class Orchestrator:
    def __init__(self, base_path):
        self.base_path = base_path
        self.manage_script = os.path.join(base_path, "manage.sh")

    def up(self, replicas=2):
        try:
            # Run manage.sh which handles everything
            result = subprocess.run(
                [self.manage_script, str(replicas)],
                cwd=self.base_path,
                capture_output=True,
                text=True,
                check=True
            )
            return {"status": "success", "output": result.stdout}
        except subprocess.CalledProcessError as e:
            return {"status": "error", "message": e.stderr}

    def get_containers(self):
        containers = client.containers.list(all=True, filters={"label": "com.docker.compose.project=rds"})
        return [
            {
                "name": c.name,
                "status": c.status,
                "image": c.image.tags[0] if c.image.tags else "unknown",
                "id": c.short_id
            } for c in containers
        ]

    def scale(self, count):
        return self.up(replicas=count)
