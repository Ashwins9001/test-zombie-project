"""Record the README's gameplay GIFs.

Each clip is a hands-off run of the game in Godot's Movie Maker mode (fixed
30 fps, so the footage is smooth however slowly the PC renders it), driven by
the dev test robots (--demo gunner, --autodrive, --eva_test, --climbtest...).
Then one segment of it is cut into a GIF in docs/media/.

    python tools/capture_gifs.py                  # record and convert every clip
    python tools/capture_gifs.py --only the_run   # one clip (comma-separated list)
    python tools/capture_gifs.py --convert-only   # re-cut GIFs from recorded AVIs
    python tools/capture_gifs.py --sheet          # contact sheets, to pick segments

Needs a windowed Godot (it opens a window while recording) and ffmpeg:
`pip install imageio-ffmpeg` provides one. Recordings run with --nosave and
--nosteam, so your settings, loadout and name are never touched.
Env: GODOT (path to the Godot exe), CAPTURE_DIR (where the AVIs go).
"""
import argparse
import os
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GODOT = os.environ.get("GODOT", "C:/Users/ashwi/Downloads/Godot_v4.8-stable_win64.exe/Godot_v4.8-stable_win64_console.exe")
CAPTURE = os.environ.get("CAPTURE_DIR", os.path.join(tempfile.gettempdir(), "dark_matter_capture"))
OUT = os.path.join(ROOT, "docs", "media")

COMMON = ["--nosteam", "--nosave", "--god", "--skipcutscene"]

# name: (game args, frames to record at 30 fps, GIF start s, GIF length s, speed-up)
CLIPS = {
    "lights_out": (["--solo", "--chapter=0", "--demo", "--weapon=rifle"], 900, 6.0, 7.0, 1.0),
    "ascent_climb": (["--solo", "--chapter=1", "--climbtest"], 1500, 5.0, 8.0, 1.5),
    "mercy_gunship": (["--solo", "--chapter=2", "--heliplay", "--autoheli"], 1200, 24.0, 8.0, 1.0),
    "the_run": (["--solo", "--chapter=3", "--autobrief", "--autodrive"], 1500, 15.0, 8.0, 1.0),
    "kestrel_airlock": (["--solo", "--chapter=4", "--start_at=200", "--eva_test=" + os.path.join(CAPTURE, "eva")], 2400, 9.0, 12.0, 2.0),
    "red_silence": (["--solo", "--chapter=5", "--start_at=150", "--eruptiontest", "--eruptioncine", "--demo", "--demo_delay=30"], 1200, 7.0, 10.0, 1.25),
    "abilities": (["--solo", "--chapter=0", "--abilitytest", "--demo"], 750, 5.5, 12.0, 1.5),
    "melee": (["--solo", "--chapter=0", "--meleetest"], 1200, 5.0, 9.0, 1.5),
    "wonder_weapon": (["--solo", "--chapter=0", "--wonderfire=blackhole"], 600, 8.5, 6.0, 1.0),
    "loadout": (["--demo_loadout"], 720, 2.5, 10.0, 1.0),
}


def ffmpeg() -> str:
    try:
        import imageio_ffmpeg
        return imageio_ffmpeg.get_ffmpeg_exe()
    except ImportError:
        return "ffmpeg"


def record(name: str) -> None:
    args, frames, *_ = CLIPS[name]
    os.makedirs(CAPTURE, exist_ok=True)
    os.makedirs(os.path.join(CAPTURE, "eva"), exist_ok=True)
    avi = os.path.join(CAPTURE, name + ".avi")
    cmd = [GODOT, "--path", ROOT, "--write-movie", avi, "--fixed-fps", "30",
           "--quit-after", str(frames), "--"] + COMMON + args
    print("[capture] recording", name, flush=True)
    with open(os.path.join(CAPTURE, name + ".log"), "w", encoding="utf-8") as log:
        subprocess.run(cmd, stdout=log, stderr=subprocess.STDOUT, timeout=1800)


def convert(name: str) -> None:
    _, _, start, length, speed = CLIPS[name]
    avi = os.path.join(CAPTURE, name + ".avi")
    os.makedirs(OUT, exist_ok=True)
    gif = os.path.join(OUT, name + ".gif")
    vf = (f"setpts=PTS/{speed},fps=10,scale=560:-1:flags=lanczos,split[a][b];"
          "[a]palettegen=max_colors=128:stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle")
    subprocess.run([ffmpeg(), "-loglevel", "error", "-y", "-ss", str(start), "-t", str(length * speed),
                    "-i", avi, "-vf", vf, "-loop", "0", gif], check=True)
    print("[capture] %s.gif %.1f MB" % (name, os.path.getsize(gif) / 1e6), flush=True)


def sheet(name: str) -> None:
    avi = os.path.join(CAPTURE, name + ".avi")
    frames = CLIPS[name][1]
    step = max(1.0, frames / 30.0 / 20.0)
    subprocess.run([ffmpeg(), "-loglevel", "error", "-y", "-i", avi, "-vf",
                    f"fps=1/{step},scale=320:-1,drawtext=text='%{{pts\\:hms}}':x=4:y=4:fontcolor=yellow:fontsize=18,tile=5x4",
                    "-frames:v", "1", os.path.join(CAPTURE, name + "_sheet.png")], check=True)
    print("[capture] sheet", name, "every %.1f s" % step, flush=True)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", default="")
    ap.add_argument("--convert-only", action="store_true")
    ap.add_argument("--sheet", action="store_true")
    a = ap.parse_args()
    names = [n for n in a.only.split(",") if n] or list(CLIPS)
    for n in names:
        if n not in CLIPS:
            print("unknown clip", n)
            return 1
        if not a.convert_only and not a.sheet:
            record(n)
        if a.sheet:
            sheet(n)
        else:
            convert(n)
    return 0


if __name__ == "__main__":
    sys.exit(main())
