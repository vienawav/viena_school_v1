# Viena School

App de guitarra para seguir el aprendizaje del alumno: repertorio con progreso, tabs sincronizadas con el MP3, pistas separadas, feedback del profe, fichas de temas y bandas, presets para la Zoom G3n y zona de práctica.

Se publica gratis con **GitHub Pages** (la app) y **Supabase** (usuarios, datos, MP3 y videos).

## Puesta en marcha (una sola vez, desde la compu)

### 1. Supabase: proyecto y usuarios
1. Entrá a supabase.com → **New project** (o usá uno que ya tengas). Esperá a que termine de crearse.
2. **Authentication → Users → Add user → Create new user**:
   - `daniel@vienaschool.app` con tu contraseña. Marcá **Auto Confirm User**.
   - `leon@vienaschool.app` con la contraseña de León. Marcá **Auto Confirm User**.
   En la app entran escribiendo solo `daniel` o `leon`.

### 2. Supabase: base de datos y permisos
1. **SQL Editor → New query**.
2. Abrí `supabase/setup.sql`, copiá todo, pegalo y tocá **Run**. Tiene que decir *Success*.
   (Si creaste los usuarios con otros emails, cambialos al final del archivo antes de correrlo.)

### 3. Claves públicas en la app
1. Supabase → **Project Settings → API** (o **Data API**): copiá **Project URL** y la clave **anon / publishable**.
2. Pegalas en `config.js` en lugar de `PEGAR_PROJECT_URL` y `PEGAR_ANON_KEY`. Estas dos son públicas; la seguridad la ponen los permisos del paso 2.
   ⚠️ La clave **service_role / secret** NUNCA va en `config.js`.

### 4. GitHub: subir la app y publicarla
1. En github.com/vienawav/viena_school_v1 → **Add file → Upload files**.
2. Arrastrá TODO el contenido de esta carpeta (incluida la carpeta `.github`) y tocá **Commit changes**.
3. **Settings → Pages** → Source: **Deploy from a branch** → Branch: **main** y carpeta **/ (root)** → **Save**.
4. En 1 o 2 minutos queda en: **https://vienawav.github.io/viena_school_v1/**

### 5. Instalarla en el celular (vos y León)
Abrí el link en Chrome → menú ⋮ → **Agregar a la pantalla principal** (en iPhone: Safari → Compartir → **Agregar a inicio**). Entrás con tu usuario.

## Separación automática de pistas (Demucs en GitHub Actions)
1. **GitHub → Settings → Secrets and variables → Actions → New repository secret**:
   - `SUPABASE_URL` = tu Project URL
   - `SUPABASE_SERVICE_KEY` = la clave **secret** (`sb_secret_…`) o **service_role** de Supabase (solo acá, nunca en la app).
2. Token para que Supabase avise a GitHub: GitHub → tu foto → **Settings → Developer settings → Personal access tokens → Fine-grained tokens → Generate new token**. Repository access: solo `viena_school_v1`. Permissions → **Contents: Read and write**. Copiá el token.
3. Supabase → SQL Editor → corré (con tu token):
   `select vault.create_secret('PEGAR_TOKEN', 'github_token');`
4. Listo: cada MP3 nuevo dispara la separación (tarda unos minutos). Se ve en GitHub → **Actions**.

## Investigación automática (fichas, bandas y presets de la Zoom) — opcional, con costo
1. Sacá una clave en console.anthropic.com (se paga por uso).
2. Supabase → **Edge Functions → Secrets** → agregá `ANTHROPIC_API_KEY` con esa clave.
3. **Edge Functions → Deploy a new function → Via Editor**, nombre `investigar`, pegá el contenido de `supabase/functions/investigar/index.ts` → **Deploy**.
Solo el profe puede usarla. Sin esto la app funciona igual; las fichas se completan a mano.

## Probar la separación a mano
GitHub → **Actions → Separar pistas → Run workflow** (vacío = todas las pendientes).
