"""Check workflow invariants without executing workflow steps."""
from pathlib import Path
import re
import sys
import yaml

errors = []
root = Path(__file__).resolve().parents[1] / ".github" / "workflows"
for path in sorted(root.glob("*.y*ml")):
    workflow = yaml.load(path.read_text(), Loader=yaml.BaseLoader)
    if "pull_request_target" in workflow["on"]:
        errors.append(f"{path.name}: privileged PR trigger requires review")
    for name, job in workflow["jobs"].items():
        label = f"{path.name}/{name}"
        for step in [job, *job.get("steps", [])]:
            action = step.get("uses", "")
            if not action or action.startswith("./"):
                continue
            if not re.fullmatch(r"[^@]+@[0-9a-f]{40}", action):
                errors.append(f"{label}: unpinned dependency")
            if action.lower().startswith("actions/checkout@"):
                if step.get("with", {}).get("persist-credentials") != "false":
                    errors.append(f"{label}: checkout retains credentials")
        perms = job.get("permissions", workflow.get("permissions", {}))
        if not isinstance(perms, dict) or not perms:
            errors.append(f"{label}: declare job or workflow permissions")
        elif "write" in perms.values():
            if (path.name, name) != ("build.yml", "bluebuild") or job.get("if") != (
                "github.event_name == 'workflow_dispatch' && github.ref == 'refs/heads/main'"
            ) or perms != {"contents": "read", "packages": "write", "id-token": "write"}:
                errors.append(f"{label}: unexpected write permissions")
if errors:
    sys.exit("\n".join(errors))
print("Workflow security checks passed")
