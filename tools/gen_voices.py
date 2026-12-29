"""Generate the voiceover WAVs for every spoken line in the game.

Collects (speaker, text) pairs from:
  * data/campaign.gd - cutscene/outro/boat_cutscene lines ["SPEAKER", "text"]
    and event lines {"speaker": "X", "text": "Y"}
  * data/catalog.gd  - boss intro lines (boss name in capitals + its "desc")
  * scripts/**/*.gd  - hud.show_line("X", ...) / _radio("X", ...) /
    _radio.rpc("X", ...) calls whose text is a literal string or an array of
    literal strings (format strings with % are skipped)

Each line is spoken by a Windows OneCore voice through tools/tts.ps1 (offline,
nothing is sent anywhere) and written to assets/voice/<id>.wav, where <id> is
the first 12 hex digits of md5("SPEAKER|text"). That is the same name
autoload/sfx.gd's voice_path() looks up, so editing a line's text simply makes
the game fall back to subtitles until this script is re-run.

Usage:  python tools/gen_voices.py [--force] [--dry]
  --force  re-record lines that already have a file
  --dry    only list what would be recorded
WAVs no longer referenced by any line are deleted.
"""
import glob
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
from xml.sax.saxutils import escape

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "voice")

# speaker -> (voice, language, pitch, rate). Voices that ship with Windows:
# David, Mark, Zira (en-US), Linda, Richard (en-CA).
VOICES = {
    "NARRATOR": ("Richard", "en-CA", "-8%", "0.92"),
    "COMMAND": ("David", "en-US", "-4%", "1.0"),
    "RADIO": ("David", "en-US", "+0%", "1.05"),
    "MARIGOLD": ("Linda", "en-CA", "+0%", "1.0"),
    "ROOK": ("Mark", "en-US", "-6%", "1.05"),
    "VESPER": ("Zira", "en-US", "+0%", "1.02"),
    "MAREN LOG": ("Zira", "en-US", "-18%", "0.9"),
    "SURVIVOR": ("Mark", "en-US", "+12%", "1.12"),
    "SURVIVOR M": ("Mark", "en-US", "-4%", "1.08"),
    "SURVIVOR F": ("Zira", "en-US", "+2%", "1.08"),
    "PILOT": ("David", "en-US", "-8%", "1.2"),
    "SURVEY LOG": ("David", "en-US", "-25%", "0.95"),
}
BOSS_VOICE = ("Richard", "en-CA", "-20%", "0.85")
SKIP = {"GRAFFITI"}

STR = r'"((?:[^"\\]|\\.)*)"'


def unescape(s):
    return json.loads('"' + s + '"')


def voice_id(speaker, text):
    return hashlib.md5(("%s|%s" % (speaker, text)).encode("utf-8")).hexdigest()[:12]


def read(path):
    with open(os.path.join(ROOT, path), encoding="utf-8") as f:
        return f.read()


def from_campaign():
    src = read("data/campaign.gd")
    lines = []
    for m in re.finditer(r'\[\s*' + STR + r'\s*,\s*' + STR + r'\s*\]', src):
        lines.append((unescape(m.group(1)), unescape(m.group(2))))
    for m in re.finditer(r'"speaker":\s*' + STR + r'\s*,\s*"text":\s*' + STR, src):
        lines.append((unescape(m.group(1)), unescape(m.group(2))))
    return lines


def from_barks():
    src = read("data/barks.gd")
    return [(unescape(m.group(1)), unescape(m.group(2))) for m in re.finditer(r'\[\s*' + STR + r'\s*,\s*' + STR + r'\s*\]', src)]


def from_catalog():
    src = read("data/catalog.gd")
    lines = []
    for m in re.finditer(r'"name":\s*' + STR + r'(.*?)(?="name":|\n}\n)', src, re.S):
        body = m.group(2)
        if '"boss": true' in body:
            d = re.search(r'"desc":\s*' + STR, body)
            if d:
                lines.append((unescape(m.group(1)).upper(), unescape(d.group(1))))
    return lines


def from_scripts():
    lines = []
    call = re.compile(r'(?:show_line|_radio(?:\.rpc)?)\(\s*' + STR + r'\s*,')
    for path in glob.glob(os.path.join(ROOT, "scripts", "**", "*.gd"), recursive=True):
        with open(path, encoding="utf-8") as f:
            src = f.read()
        for m in call.finditer(src):
            speaker = unescape(m.group(1))
            # Take the rest of the call up to its matching ")" (may span lines).
            depth, i = 1, m.end()
            while i < len(src) and depth:
                c = src[i]
                if c == '"':
                    j = i + 1
                    while src[j] != '"':
                        j += 2 if src[j] == "\\" else 1
                    i = j
                elif c in "([":
                    depth += 1
                elif c in ")]":
                    depth -= 1
                i += 1
            arg = src[m.end():i - 1]
            if "%" in arg.split('"')[-1]:
                continue  # a format string: the text isn't known until run time
            for s in re.finditer(STR, arg):
                lines.append((speaker, unescape(s.group(1))))
    return lines


def ssml(text, voice):
    name, lang, pitch, rate = voice
    text = escape(text.replace('\u201c', '"').replace('\u201d', '"').strip('"'))
    return ("<speak version='1.0' xmlns='http://www.w3.org/2001/10/synthesis' xml:lang='%s'>"
            "<prosody pitch='%s' rate='%s'>%s</prosody></speak>" % (lang, pitch, rate, text))


def main():
    force = "--force" in sys.argv
    dry = "--dry" in sys.argv
    bosses = {s for s, _ in from_catalog()}
    seen, jobs, keep = set(), [], set()
    for speaker, text in from_campaign() + from_catalog() + from_scripts() + from_barks():
        if speaker in SKIP or speaker != speaker.upper() or (speaker, text) in seen or not text.strip():
            continue
        seen.add((speaker, text))
        voice = BOSS_VOICE if speaker in bosses else VOICES.get(speaker)
        if voice is None:
            print("no voice for speaker %r - skipped: %s" % (speaker, text[:50]))
            continue
        vid = voice_id(speaker, text)
        keep.add(vid + ".wav")
        out = os.path.join(OUT, vid + ".wav")
        if force or not os.path.exists(out):
            jobs.append({"voice": voice[0], "ssml": ssml(text, voice), "out": out.replace("\\", "/")})
    print("%d lines, %d to record" % (len(seen), len(jobs)))
    if dry:
        for j in jobs:
            print(j["voice"], j["out"][-16:], j["ssml"][:120])
        return
    os.makedirs(OUT, exist_ok=True)
    if jobs:
        fd, tmp = tempfile.mkstemp(suffix=".json")
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(jobs, f)
        try:
            subprocess.run(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
                            os.path.join(ROOT, "tools", "tts.ps1"), "-Jobs", tmp], check=True)
        finally:
            os.remove(tmp)
    for f in os.listdir(OUT):
        if f.endswith(".wav") and f not in keep:
            os.remove(os.path.join(OUT, f))
            if os.path.exists(os.path.join(OUT, f + ".import")):
                os.remove(os.path.join(OUT, f + ".import"))
            print("removed stale", f)


if __name__ == "__main__":
    main()
