"""Install a portable, two-mod BF1 profile using the local stock game files."""
import ctypes as c
import hashlib
import json
import os
from pathlib import Path
import re
import sys
from tempfile import TemporaryDirectory
from zipfile import ZipFile

NAME = "BF1Bot-Elite-Both-OneClick"
MARK = ".bf1bot-oneclick"
RECIPE = "Frosty/EliteProfile.zip"
MODS = ("BF1-Bot-Elite-Deploy.fbmod", "BF1-Player-Elite-Menu.fbmod")


class Input(c.Structure):
    _fields_ = [("data", c.c_void_p), ("size", c.c_size_t), ("editable", c.c_int)]

    @classmethod
    def from_bytes(cls, b):
        return cls(c.cast(c.c_char_p(b), c.c_void_p), len(b), 0)


class Output(c.Structure):
    _fields_ = [("data", c.c_void_p), ("size", c.c_size_t)]


def delta(fn, *args):
    dll = c.WinDLL("msdelta.dll", use_last_error=True, winmode=0x800)
    out = Output()
    if not getattr(dll, fn)(*args, c.byref(out)):
        raise c.WinError(c.get_last_error())
    try:
        return c.string_at(out.data, out.size)
    finally:
        dll.DeltaFree(c.c_void_p(out.data))


def digest(data):
    return hashlib.sha256(data).hexdigest()


def resource(name, roots):
    parts = name.split("/")
    if (len(parts) < 2 or parts[0] not in roots or
            any(not re.fullmatch(r"[a-zA-Z0-9_-][a-zA-Z0-9_.-]*", p) or p.endswith(".") or
                os.path.isreserved(p) for p in parts)):
        raise ValueError(f"资源路径无效：{name}")
    return Path(*parts)


def install(game, package, backup):
    import _winapi
    from gui import engine

    game = game.resolve()
    engine.check_oneclick_runtime(game)
    scheme = game / "ModData" / NAME
    if scheme.parent.resolve() != scheme.parent or scheme.resolve() != scheme:
        raise ValueError("安装方案目录指向其他位置，未修改。")
    if scheme.exists() and not engine.managed_elite_profile(scheme):
        raise ValueError(f"已有同名的自建方案，未覆盖：{scheme}")
    if (game / engine.PROXY_FILE).exists() and not engine.resolve_compatibility(game)["capabilities"]["oneclick"]["available"]:
        raise ValueError("此上游或宿主不支持内置双 Mod 安装。")
    recipe = package / RECIPE
    with ZipFile(recipe) as z:
        plan = json.loads(z.read("profile.json"))
        if digest((game / "Patch/layout.toc").read_bytes()) != plan["layout"]:
            raise ValueError("游戏数据版本与精英兵资源不匹配；可不勾选精英兵安装普通补丁。")
        mods = b"".join((package / "Frosty/Mods" / name).read_bytes() for name in MODS)
        if digest(mods) != plan["mods"]:
            raise ValueError("精英兵资源与安装方案不配套。")
        scheme.parent.mkdir(exist_ok=True)
        with TemporaryDirectory(prefix=".elite-", dir=scheme.parent) as work:
            stage = Path(work) / "profile"
            stage.mkdir()
            if (game / "user.cfg").is_file():
                (stage / "user.cfg").write_bytes((game / "user.cfg").read_bytes())
            for folder in ("Data", "Update"):
                if (game / folder).is_dir():
                    _winapi.CreateJunction(str(game / folder), str(stage / folder))
            for i, (name, base, size, checksum) in enumerate(plan["files"]):
                dst = stage / resource(name, ("Patch",))
                dst.parent.mkdir(parents=True, exist_ok=True)
                src = game / resource(base, ("Patch", "Data")) if base else None
                if src and src.stat().st_size != size:
                    raise ValueError(f"游戏文件版本不匹配：{base}")
                if not checksum:
                    os.link(src, dst)
                else:
                    result = delta("ApplyDeltaB", c.c_int64(0), Input.from_bytes(src.read_bytes() if src else mods),
                                   Input.from_bytes(z.read(str(i))))
                    if digest(result) != checksum:
                        raise ValueError(f"重建资源校验失败：{name}")
                    dst.write_bytes(result)
            (stage / "Patch/mods.json").write_text(json.dumps(plan["items"]), encoding="utf-8")
            engine._check_profile(game, stage, [engine.ELITE_AI_MOD, engine.ELITE_PLAYER_MOD], engine._profile_mods(stage))
            (stage / MARK).write_text(NAME, encoding="ascii")
            ini = game / engine.TWEAK_FILE
            data = ini.read_bytes()
            codec = "utf-16" if data.startswith(b"\xff\xfe") else "utf-16-be" if data.startswith(b"\xfe\xff") else "utf-8"
            raw = data.decode(codec, errors="surrogateescape")
            values = {k: (k, "1") for k in ("enabled", "player_enabled")}
            current = {m[2].lower(): engine._unquote(m[3]) for section, m, _ in engine._ini_lines(raw)
                       if section == "elite_kits" and m}
            if not 0 < engine._win32_uint(current.get("max_per_team", ""), 1) <= 256:
                values["max_per_team"] = ("max_per_team", "1")
            classes = engine.ELITE_PARAMETERS["classes"]["default"]
            if not engine._elite_classes(current.get("classes", classes)):
                values["classes"] = ("classes", classes)
            raw = engine._update_ini_section(raw, {}, "elite_kits", values)
            ini.write_bytes(raw.encode(codec, errors="surrogateescape"))
            prior = backup / NAME
            if scheme.exists():
                scheme.rename(prior)
            try:
                stage.rename(scheme)
            except OSError:
                if prior.exists():
                    prior.rename(scheme)
                raise


if __name__ == "__main__":
    package = Path(__file__).resolve().parents[1]
    sys.path.insert(0, str(package))
    try:
        if sys.argv[1] == "--check-runtime":
            from gui import engine
            engine.check_oneclick_runtime(Path(sys.argv[2]))
        else:
            install(Path(sys.argv[1]), package, Path(sys.argv[2]))
    except (OSError, ValueError) as exc:
        sys.exit(f"精英兵安装失败：{exc}")
