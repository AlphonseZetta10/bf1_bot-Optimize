"""Build the stock-relative install data from the tested, applied two-mod profile."""
import ctypes as c
import json
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile

from gui import engine
from release.scripts.elite_profile import Input, MODS, delta, digest, resource


def build(profile, mods_dir, dest, version):
    profile = profile.resolve()
    if profile.parent.name.lower() != "moddata":
        raise ValueError("--elite-profile must be an applied game/ModData/profile")
    game = profile.parent.parent
    items = engine._read_profile_mods(profile)
    if [r["name"] for r in items] != [engine.ELITE_AI_MOD, engine.ELITE_PLAYER_MOD]:
        raise ValueError("精英兵一键安装只接受人机、玩家两份资源，不得混入第三方模组")
    engine._check_profile(game, profile, [r["name"] for r in items], items)
    pair = []
    for row, name in zip(items, MODS):
        data = (mods_dir / name).read_bytes()
        if row["category"] != engine.RELEASE_CATEGORY or row["version"] != version or Path(row["file_name"]).read_bytes() != data:
            raise ValueError("已应用方案与待打包的精英兵资源不一致")
        pair.append(data)
    mods = b"".join(pair)
    plan = dict(layout=digest((game / "Patch/layout.toc").read_bytes()), mods=digest(mods),
                items=[{k: r[k] for k in ("name", "category", "version")} | {"file_name": name}
                       for r, name in zip(items, MODS)], files=[])
    with ZipFile(dest, "w", ZIP_DEFLATED) as z:
        for path in sorted((profile / "Patch").rglob("*")):
            if not path.is_file() or path.name == "mods.json":
                continue
            rel = path.relative_to(profile).as_posix()
            resource(rel, ("Patch",))
            base = path.resolve() if path.is_symlink() else game / rel
            source = base.relative_to(game).as_posix() if base.is_file() else ""
            if source:
                resource(source, ("Data", "Patch"))
            elif path.suffix.lower() != ".cas":
                raise ValueError(f"未找到原版资源：{rel}")
            size, checksum = base.stat().st_size if source else 0, ""
            if not path.is_symlink():
                old = base.read_bytes() if source else mods
                new = path.read_bytes()
                if not source or old != new:
                    checksum = digest(new)
                    patch = delta("CreateDeltaB", c.c_int64(1), c.c_int64(0), c.c_int64(0),
                                  Input.from_bytes(old), Input.from_bytes(new), Input(), Input(), Input(),
                                  None, 32)
                    z.writestr(str(len(plan["files"])), patch)
            plan["files"].append((rel, source, size, checksum))
        z.writestr("profile.json", json.dumps(plan, separators=(",", ":")))
