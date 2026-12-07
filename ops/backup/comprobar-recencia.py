#!/usr/bin/env python3
import os
import re
import subprocess
from datetime import datetime, timedelta, timezone


def newest_backup() -> datetime:
    remote = os.environ["BACKUP_REMOTE"].rstrip("/")
    dates = []
    for kind in ("daily", "weekly"):
        result = subprocess.run(
            ["rclone", "lsf", "--files-only", f"{remote}/{kind}/"],
            text=True, capture_output=True, check=False,
        )
        if result.returncode and "directory not found" not in result.stderr.lower():
            raise SystemExit(f"No pudo comprobarse la ruta de respaldo {kind}.")
        names = set(result.stdout.splitlines())
        for marker in names:
            match = re.fullmatch(r"(\d{8}T\d{6}Z)-[A-Za-z0-9]{6}\.tar\.age\.verified\.json", marker)
            if match and marker.removesuffix(".verified.json") in names:
                dates.append(datetime.strptime(match[1], "%Y%m%dT%H%M%SZ").replace(tzinfo=timezone.utc))
    if not dates:
        raise SystemExit("No hay un respaldo verificado.")
    return max(dates)


if __name__ == "__main__":
    latest = newest_backup()
    limit = timedelta(hours=int(os.getenv("RPO_HOURS", "24")))
    age = datetime.now(timezone.utc) - latest
    if age < timedelta(0) or age > limit:
        raise SystemExit("El respaldo más reciente queda fuera del RPO configurado.")
    print(f"Respaldo verificado más reciente: {latest.isoformat()}")
