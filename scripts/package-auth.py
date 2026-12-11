#!/usr/bin/env python3
"""Add the installed-app OAuth client value only to the app being packaged, before signing."""
import json
import os
import sys
from pathlib import Path

destination = Path(sys.argv[1])
config = json.loads(destination.read_text())
if config.get("enabled"):
    value = os.environ.get("GOOGLE_DESKTOP_CLIENT_SECRET", "")
    downloaded = Path("config/google-desktop-client.json")
    if downloaded.is_file():
        client = json.loads(downloaded.read_text())["installed"]
        if client["client_id"] != config.get("desktopClientId"):
            raise SystemExit("Desktop client does not match the configured app.")
        value = client.get("client_secret", "")
    if not value:
        raise SystemExit("Provide GOOGLE_DESKTOP_CLIENT_SECRET or config/google-desktop-client.json before packaging enabled sign-in.")
    config["desktopClientSecret"] = value
    destination.write_text(json.dumps(config, indent=2) + "\n")
