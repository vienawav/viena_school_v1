"""Viena School: separa una canción en 6 pistas con Demucs y detecta tempo y tonalidad.

Corre en GitHub Actions. Lee y escribe en Supabase con la service key (secreto del repo).
"""
import os
import subprocess
import sys
import tempfile
from pathlib import Path

import requests

URL = os.environ["SUPABASE_URL"].rstrip("/")
KEY = os.environ["SUPABASE_SERVICE_KEY"]
H = {"apikey": KEY, "Authorization": f"Bearer {KEY}"}
MODEL = "htdemucs_6s"
# nombre de Demucs -> nombre en la app
STEMS = {"guitar": "guitarra", "bass": "bajo", "drums": "bateria", "vocals": "voz", "piano": "piano", "other": "otros"}
NOTES = ["Do", "Do#", "Re", "Re#", "Mi", "Fa", "Fa#", "Sol", "Sol#", "La", "La#", "Si"]
FLAT_NOTES = ["Do", "Reb", "Re", "Mib", "Mi", "Fa", "Solb", "Sol", "Lab", "La", "Sib", "Si"]


def db_get(path):
    r = requests.get(f"{URL}/rest/v1/{path}", headers=H, timeout=30)
    r.raise_for_status()
    return r.json()


def db_patch(song_id, data):
    r = requests.patch(
        f"{URL}/rest/v1/songs?id=eq.{song_id}",
        headers={**H, "Content-Type": "application/json", "Prefer": "return=minimal"},
        json=data,
        timeout=30,
    )
    r.raise_for_status()


def download(bucket, path, dest):
    r = requests.get(f"{URL}/storage/v1/object/{bucket}/{path}", headers=H, timeout=300)
    r.raise_for_status()
    Path(dest).write_bytes(r.content)


def upload(bucket, path, file):
    with open(file, "rb") as f:
        r = requests.post(
            f"{URL}/storage/v1/object/{bucket}/{path}",
            headers={**H, "Content-Type": "audio/mpeg", "x-upsert": "true"},
            data=f,
            timeout=300,
        )
    r.raise_for_status()


def detect(mix_path, guitar_path=None):
    """Tempo (BPM) y tonalidad con perfiles de Krumhansl sobre el cromagrama.
    La tonalidad se mide sobre guitarra+bajo si existen, que es lo que toca León."""
    import librosa
    import numpy as np

    y, sr = librosa.load(mix_path, sr=22050, mono=True, duration=600)
    tempo, beat_frames = librosa.beat.beat_track(y=y, sr=sr)
    bpm = float(np.atleast_1d(tempo)[0])
    beats = [round(float(t), 3) for t in librosa.frames_to_time(beat_frames, sr=sr)]
    onsets = librosa.onset.onset_detect(y=y, sr=sr, units="time")
    first_onset = round(float(onsets[0]), 3) if len(onsets) else 0.0
    # el detector suele saltear los primeros y últimos pulsos: se completan hacia atrás y hacia adelante
    if len(beats) >= 4:
        step = float(np.median(np.diff(beats)))
        dur = len(y) / sr
        while beats[0] - step >= max(0.0, first_onset - step * 0.6) - 0.02:
            beats.insert(0, max(0.0, round(beats[0] - step, 3)))
        while beats[-1] + step < dur:
            beats.append(round(beats[-1] + step, 3))
    # el nu metal suele quedar en 70-160; corrige el doble/mitad
    while bpm > 165:
        bpm /= 2
    while bpm < 65:
        bpm *= 2

    yk = y
    if guitar_path:
        yk, _ = librosa.load(guitar_path, sr=22050, mono=True, duration=240)
    chroma = librosa.feature.chroma_cqt(y=yk, sr=sr).mean(axis=1)
    major = np.array([6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88])
    minor = np.array([6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17])
    best = (-2, 0, "menor")
    scores = []
    for i in range(12):
        for prof, name in ((major, "mayor"), (minor, "menor")):
            c = float(np.corrcoef(np.roll(prof, i), chroma)[0, 1])
            scores.append(c)
            if c > best[0]:
                best = (c, i, name)
    conf, root, kind = best
    scores.sort(reverse=True)
    margin = scores[0] - scores[1]

    steps = [0, 2, 4, 5, 7, 9, 11] if kind == "mayor" else [0, 2, 3, 5, 7, 8, 10]
    flat_keys = {5, 10, 3, 8, 1, 6} if kind == "mayor" else {2, 7, 0, 5, 10, 3}
    spell = FLAT_NOTES if root in flat_keys else NOTES
    names = [spell[(root + s) % 12] for s in steps]
    return {
        "bpm": round(bpm),
        "key": f"{names[0]} {kind}",
        "mode": "Jónico (mayor)" if kind == "mayor" else "Eólico (menor natural)",
        "scale": "Mayor" if kind == "mayor" else "Menor natural",
        "scaleNotes": " ".join(names),
        "keyConfidence": "alta" if margin > 0.08 else "media" if margin > 0.03 else "baja",
        "source": "audio",
        "beats": beats,  # tiempos de cada pulso, para sincronizar la tab compás por compás
        "firstOnset": first_onset,
    }


def process(song):
    sid = song["id"]
    print(f"== {song['artist']} - {song['title']} ({sid})", flush=True)
    db_patch(sid, {"stem_status": "procesando", "stem_error": None})
    with tempfile.TemporaryDirectory() as tmp:
        mp3 = Path(tmp) / "mix.mp3"
        download("audio", song["audio_path"], mp3)
        subprocess.run(
            [sys.executable, "-m", "demucs", "-n", MODEL, "--mp3", "--mp3-bitrate", "192", "-o", tmp, str(mp3)],
            check=True,
        )
        out = Path(tmp) / MODEL / "mix"
        stems = {}
        for src, name in STEMS.items():
            f = out / f"{src}.mp3"
            if f.exists():
                dest = f"stems/{sid}/{src}.mp3"
                upload("audio", dest, f)
                stems[name] = dest
        info = song.get("info") or {}
        try:
            info.update(detect(str(mp3), str(out / "guitar.mp3") if (out / "guitar.mp3").exists() else None))
        except Exception as e:  # el análisis no debe frenar las pistas
            print("Análisis falló:", e, flush=True)
        db_patch(sid, {"stems": stems, "stem_status": "listo", "info": info})
    print("   listo:", ", ".join(stems), flush=True)


def main():
    sid = (os.environ.get("SONG_ID") or "").strip()
    if sid:
        rows = db_get(f"songs?id=eq.{sid}&select=*")
    else:
        rows = db_get("songs?stem_status=in.(pendiente,error)&audio_path=not.is.null&select=*")
    if not rows:
        print("No hay canciones pendientes.")
        return
    failed = 0
    for song in rows:
        try:
            process(song)
        except Exception as e:
            failed += 1
            print("ERROR:", e, flush=True)
            try:
                db_patch(song["id"], {"stem_status": "error", "stem_error": str(e)[:300]})
            except Exception:
                pass
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
