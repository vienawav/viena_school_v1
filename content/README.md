# Contenido preparado por Claude

`songs/<slug>.json` — slug = banda + tema en minúsculas con guiones (ej. `korn-freak-on-a-leash.json`):

```json
{
  "verified": true,
  "key": "…", "scale": "…", "mode": "…", "scaleNotes": "…",
  "bpm": 0, "timeSig": "4/4", "tuning": "…", "guitarists": "…",
  "note": "",
  "structure": [{ "name": "Intro", "start": 0, "desc": "…" }],
  "analysis": "## La historia del tema\n…",
  "otros": "## Bajo\n- …"
}
```

`bands/<slug>.json` — slug de la banda (ej. `korn.json`):

```json
{ "sections": { "sonido": "", "miembros": "", "instrumentos": "", "pedales": "", "equipos": "", "produccion": "", "albumes": "", "envivo": "" } }
```

Lo que el profe corrige desde la app (Supabase) tiene prioridad sobre estos archivos.
