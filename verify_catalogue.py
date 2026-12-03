"""Verify catalogue integrity and compile every Lua package (requires luac 5.4)."""
import json
import shutil
import subprocess
import zlib
from pathlib import Path

root = Path(__file__).resolve().parent
manifest = json.loads((root / "repository.json").read_text())
assert manifest["schema"] == 1
seen = set()
compiler = shutil.which("luac5.4") or shutil.which("luac")
if not compiler:
    raise SystemExit("Install Lua 5.4 (luac) before running this check.")
for package in manifest["packages"]:
    ident = package["id"]
    assert ident not in seen, ident
    seen.add(ident)
    path = root / {"craftdesk": "core/craftdesk.lua",
                   "craftdesk-repo": "craftdesk-repo.lua"}.get(ident, f"packages/{ident}.lua")
    raw = path.read_bytes()
    assert len(raw) == package["bytes"], f"{ident}: size mismatch"
    assert f"{zlib.adler32(raw):08x}" == package["adler32"], f"{ident}: checksum mismatch"
    subprocess.run([compiler, "-p", str(path)], check=True)
    print(f"{ident}: OK")
print(f"{len(seen)} packages checked.")
