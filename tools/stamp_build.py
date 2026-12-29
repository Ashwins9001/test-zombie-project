"""Stamp a build: bump the build number in version.json, record the git
commit, date and channel, and (optionally) drop BUILD_INFO.txt into an
exported build folder.

    python tools/stamp_build.py                    # bump build, channel=release
    python tools/stamp_build.py --version 2.3.0    # new version, build keeps counting
    python tools/stamp_build.py --out build/DarkMatter-v2.2   # also write BUILD_INFO.txt there
    python tools/stamp_build.py --dev              # reset channel to dev after exporting
"""
import argparse, datetime, json, os, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PATH = os.path.join(ROOT, "version.json")


def git(*args):
    try:
        return subprocess.check_output(["git", *args], cwd=ROOT, text=True).strip()
    except Exception:
        return ""


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--version")
    ap.add_argument("--out")
    ap.add_argument("--dev", action="store_true")
    a = ap.parse_args()
    with open(PATH, encoding="utf-8") as f:
        v = json.load(f)
    if a.dev:
        v["channel"] = "dev"
    else:
        if a.version:
            parts = a.version.split(".")
            if len(parts) != 3 or not all(p.isdigit() for p in parts):
                sys.exit("version must be MAJOR.MINOR.PATCH")
            v["version"] = a.version
        v["build"] = int(v.get("build", 0)) + 1
        v["channel"] = "release"
        v["commit"] = git("rev-parse", "--short", "HEAD")
        dirty = git("status", "--porcelain", "--untracked-files=no")
        if dirty:
            v["commit"] += "+"  # built from uncommitted changes
        v["date"] = datetime.datetime.now().strftime("%Y-%m-%d %H:%M")
    with open(PATH, "w", encoding="utf-8") as f:
        json.dump(v, f, indent="\t")
        f.write("\n")
    if a.out:
        os.makedirs(a.out, exist_ok=True)
        with open(os.path.join(a.out, "BUILD_INFO.txt"), "w", encoding="utf-8") as f:
            f.write("Dark Matter v%s build %d\n" % (v["version"], v["build"]))
            for k in ("channel", "commit", "date", "engine", "save_format"):
                f.write("%s: %s\n" % (k, v.get(k, "")))
    print("v%s build %d %s %s" % (v["version"], v["build"], v.get("channel"), v.get("commit", "")))


if __name__ == "__main__":
    main()
