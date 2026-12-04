"""Build the single-file CraftDesk Storage package from the checked-in sources."""
from pathlib import Path

root = Path(__file__).resolve().parent
names = ("storage_server.lua", "storage_client.lua", "storage_security.lua", "storage_recipes.lua")
parts = []
for name in names:
    source = (root / name).read_bytes().decode("utf-8")
    if "]====]" in source or not source.endswith("\n") or "\r" in source:
        raise ValueError("Unexpected Lua source format: " + name)
    parts.append('    ["' + name + '"] = [====[\n' + source + ']====],')
template = (root / "launcher.lua").read_text()
assert template.count("-- @PAYLOADS@") == 1
out = template.replace("-- @PAYLOADS@", "\n".join(parts))
(root.parent / "packages" / "storage.lua").write_bytes(out.encode("utf-8"))
