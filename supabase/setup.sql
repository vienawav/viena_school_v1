-- =====================================================================
--  VIENA SCHOOL · configuración de Supabase
--  Pegá TODO esto en Supabase → SQL Editor → New query → Run.
--  Se puede correr más de una vez sin romper nada.
-- =====================================================================

create extension if not exists pg_net;

-- ---------- TABLAS ----------
create table if not exists public.songs (
  id           uuid primary key default gen_random_uuid(),
  title        text not null,
  artist       text not null,
  tuning       text,
  bpm          int,
  tab_url      text,
  sort         int  not null default 0,
  unlocked     boolean not null default false,
  audio_path   text,                       -- MP3 subido por el profe (bucket audio)
  stems        jsonb not null default '{}', -- {guitarra: "stems/<id>/guitar.mp3", ...}
  stem_status  text not null default 'sin-mp3', -- sin-mp3 | pendiente | procesando | listo | error
  stem_error   text,
  info         jsonb,                       -- tonalidad/tempo detectados del audio
  analysis     text,
  lessons      jsonb not null default '[]',
  created_at   timestamptz not null default now()
);

alter table public.songs add column if not exists tab_file text;  -- archivo Guitar Pro / MusicXML
alter table public.songs add column if not exists tab_name text;
alter table public.songs add column if not exists tab_offset real not null default 0;  -- arranque de la tab respecto del MP3 (segundos)
alter table public.songs add column if not exists tab_sync jsonb;
alter table public.songs add column if not exists tab_sync_v int;  -- puntos de sincronía tab↔MP3 por compás
alter table public.songs add column if not exists meta jsonb;  -- álbum, año, guitarristas, equipo (lo corrige el profe)
alter table public.songs add column if not exists techniques jsonb not null default '[]';  -- qué aprendemos
alter table public.songs add column if not exists goal text;

create table if not exists public.progress (
  song_id    uuid primary key references public.songs(id) on delete cascade,
  pct        int not null default 0 check (pct between 0 and 100),
  liked      boolean,
  updated_at timestamptz not null default now()
);

create table if not exists public.feedback (
  song_id    uuid primary key references public.songs(id) on delete cascade,
  text       text,
  updated_at timestamptz not null default now()
);

create table if not exists public.videos (
  id         uuid primary key default gen_random_uuid(),
  song_id    uuid references public.songs(id) on delete set null,
  path       text not null,
  note       text,
  comment    text,
  created_at timestamptz not null default now()
);

create table if not exists public.suggestions (
  id         uuid primary key default gen_random_uuid(),
  text       text not null check (char_length(text) <= 1000),
  reply      text,
  done       boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists public.bands (
  id         text primary key,   -- slug, ej. "linkin-park"
  name       text not null,
  sections   jsonb not null default '{}',
  updated_at timestamptz not null default now()
);

create table if not exists public.alumno (
  id         text primary key check (id = 'alumno'),   -- una sola fila: el nombre que eligió el alumno
  name       text not null check (char_length(name) between 1 and 30),
  updated_at timestamptz not null default now()
);

-- Quién es quién: cada usuario de Supabase Auth tiene un rol.
create table if not exists public.perfiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  rol     text not null check (rol in ('profe','alumno'))
);
alter table public.perfiles enable row level security;
drop policy if exists "ver mi perfil" on public.perfiles;
create policy "ver mi perfil" on public.perfiles for select to authenticated using (user_id = auth.uid());

create or replace function public.es_profe() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.perfiles where user_id = auth.uid() and rol = 'profe')
$$;

-- ---------- PERMISOS (RLS) ----------
-- Todos entran con usuario y contraseña. El profe puede todo; el alumno, lo suyo. Sin usuario no se ve nada.
alter table public.songs       enable row level security;
alter table public.progress    enable row level security;
alter table public.feedback    enable row level security;
alter table public.videos      enable row level security;
alter table public.suggestions enable row level security;
alter table public.bands       enable row level security;
alter table public.alumno      enable row level security;

do $$
declare t text;
begin
  foreach t in array array['songs','progress','feedback','videos','suggestions','bands','alumno'] loop
    execute format('drop policy if exists "leer todos" on public.%I', t);
    execute format('create policy "leer todos" on public.%I for select to authenticated using (true)', t);
    execute format('drop policy if exists "profe todo" on public.%I', t);
    execute format('create policy "profe todo" on public.%I for all to authenticated using (public.es_profe()) with check (public.es_profe())', t);
  end loop;
end $$;

-- El alumno puede: marcar progreso y "me gusta", subir videos y dejar sugerencias.
drop policy if exists "alumno progreso ins" on public.progress;
create policy "alumno progreso ins" on public.progress for insert to authenticated with check (true);
drop policy if exists "alumno progreso upd" on public.progress;
create policy "alumno progreso upd" on public.progress for update to authenticated using (true) with check (true);
drop policy if exists "alumno videos ins" on public.videos;
create policy "alumno videos ins" on public.videos for insert to authenticated with check (comment is null);
drop policy if exists "alumno sugerencias ins" on public.suggestions;
create policy "alumno sugerencias ins" on public.suggestions for insert to authenticated with check (reply is null and done = false);

-- El alumno puede cambiar el nombre que muestra la app.
drop policy if exists "alumno nombre ins" on public.alumno;
create policy "alumno nombre ins" on public.alumno for insert to authenticated with check (true);
drop policy if exists "alumno nombre upd" on public.alumno;
create policy "alumno nombre upd" on public.alumno for update to authenticated using (true) with check (true);

-- ---------- ACCESO A LAS TABLAS ----------
-- Los proyectos nuevos de Supabase no dan acceso automático a las tablas nuevas: se da acá.
-- (Qué filas puede tocar cada uno lo siguen decidiendo los permisos RLS de arriba.)
grant usage on schema public to authenticated, service_role;
grant select, insert, update, delete on all tables in schema public to authenticated;
grant all on all tables in schema public to service_role;
grant execute on function public.es_profe() to authenticated;
alter default privileges in schema public grant select, insert, update, delete on tables to authenticated;
alter default privileges in schema public grant all on tables to service_role;

-- ---------- TIEMPO REAL ----------
do $$
declare t text;
begin
  foreach t in array array['songs','progress','feedback','videos','suggestions','bands','alumno'] loop
    begin
      execute format('alter publication supabase_realtime add table public.%I', t);
    exception when duplicate_object then null;
    end;
  end loop;
end $$;

-- ---------- ALMACENAMIENTO ----------
-- audio: MP3, pistas separadas y lecciones (solo el profe sube).
-- videos: prácticas de León (hasta 50 MB cada uno).
insert into storage.buckets (id, name, public, file_size_limit)
values ('audio','audio', true, 52428800),
       ('videos','videos', true, 52428800)
on conflict (id) do update set public = excluded.public, file_size_limit = excluded.file_size_limit;

drop policy if exists "profe sube audio" on storage.objects;
create policy "profe sube audio" on storage.objects for all to authenticated
  using (bucket_id in ('audio','videos') and public.es_profe()) with check (bucket_id in ('audio','videos') and public.es_profe());
drop policy if exists "alumno sube videos" on storage.objects;
create policy "alumno sube videos" on storage.objects for insert to authenticated
  with check (bucket_id = 'videos');
-- Los archivos se ven solo con su link exacto (no se pueden listar).

-- ---------- AVISO A GITHUB PARA SEPARAR PISTAS ----------
-- Cuando una canción queda "pendiente", Supabase le pide a GitHub que corra la separación.
-- El token de GitHub se guarda aparte, en el Vault (paso 4 de la guía).
create or replace function public.pedir_separacion() returns trigger
language plpgsql security definer set search_path = public, extensions as $$
declare tok text;
begin
  if new.stem_status = 'pendiente' and new.audio_path is not null
     and (tg_op = 'INSERT' or old.stem_status is distinct from 'pendiente' or old.audio_path is distinct from new.audio_path) then
    select decrypted_secret into tok from vault.decrypted_secrets where name = 'github_token' limit 1;
    if tok is null then return new; end if;
    perform net.http_post(
      url     := 'https://api.github.com/repos/vienawav/viena_school_v1/dispatches',
      headers := jsonb_build_object(
                   'Authorization','Bearer ' || tok,
                   'Accept','application/vnd.github+json',
                   'User-Agent','viena-school',
                   'Content-Type','application/json'),
      body    := jsonb_build_object('event_type','separar','client_payload', jsonb_build_object('song_id', new.id))
    );
  end if;
  return new;
end $$;

drop trigger if exists songs_separar on public.songs;
create trigger songs_separar after insert or update of stem_status, audio_path on public.songs
  for each row execute function public.pedir_separacion();

-- ---------- ROLES (correr DESPUÉS de crear los dos usuarios en Authentication → Users) ----------
-- Cambiá los emails si elegiste otros usuarios. "daniel" en la app = daniel@vienaschool.app
insert into public.perfiles (user_id, rol)
  select id, 'profe'  from auth.users where email = 'daniel@vienaschool.app'
on conflict (user_id) do update set rol = excluded.rol;
insert into public.perfiles (user_id, rol)
  select id, 'alumno' from auth.users where email = 'leon@vienaschool.app'
on conflict (user_id) do update set rol = excluded.rol;

-- ---------- RUTINA DE 30 MINUTOS ----------
create table if not exists public.rutina (
  id         text primary key,
  blocks     jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);
create table if not exists public.sesiones (
  id         uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  minutos    int,
  bpm_mastil int,
  bpm_ritmo  int,
  nota       text
);
alter table public.rutina   enable row level security;
alter table public.sesiones enable row level security;
drop policy if exists "leer todos" on public.rutina;
create policy "leer todos" on public.rutina for select to authenticated using (true);
drop policy if exists "profe todo" on public.rutina;
create policy "profe todo" on public.rutina for all to authenticated using (public.es_profe()) with check (public.es_profe());
drop policy if exists "leer todos" on public.sesiones;
create policy "leer todos" on public.sesiones for select to authenticated using (true);
drop policy if exists "profe todo" on public.sesiones;
create policy "profe todo" on public.sesiones for all to authenticated using (public.es_profe()) with check (public.es_profe());
drop policy if exists "alumno guarda sesion" on public.sesiones;
create policy "alumno guarda sesion" on public.sesiones for insert to authenticated with check (true);
grant select, insert, update, delete on public.rutina, public.sesiones to authenticated;
grant all on public.rutina, public.sesiones to service_role;

-- ---------- PROGRESO DEL ALUMNO (rutina por bloques y tiempo en la app) ----------
alter table public.sesiones add column if not exists bloques jsonb;
alter table public.sesiones add column if not exists tanda int;
alter table public.sesiones add column if not exists ejercicios jsonb;
create table if not exists public.actividad (
  dia        date primary key,
  minutos    int not null default 0,
  updated_at timestamptz not null default now()
);
alter table public.actividad enable row level security;
drop policy if exists "leer todos" on public.actividad;
create policy "leer todos" on public.actividad for select to authenticated using (true);
drop policy if exists "anotar uso" on public.actividad;
create policy "anotar uso" on public.actividad for insert to authenticated with check (true);
drop policy if exists "actualizar uso" on public.actividad;
create policy "actualizar uso" on public.actividad for update to authenticated using (true) with check (true);
grant select, insert, update on public.actividad to authenticated;
grant all on public.actividad to service_role;
