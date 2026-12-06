-- Drop – Datenbank-Schema für Supabase
-- Einmal komplett im SQL Editor ausführen (Run). Kann gefahrlos erneut ausgeführt werden.

-- ============ Tabellen ============

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  name text not null default 'Neu bei Drop',
  district text not null default 'Mitte',
  role text not null default 'giver' check (role in ('giver','collector')),
  paypal text not null default '',
  bio text not null default '',
  color text not null default '#1E9E4A',
  avatar_url text,
  created_at timestamptz not null default now()
);

create table if not exists public.listings (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  einweg int not null default 0 check (einweg between 0 and 2000),
  mehrweg int not null default 0 check (mehrweg between 0 and 2000),
  kisten int not null default 0 check (kisten between 0 and 200),
  glas int not null default 0 check (glas between 0 and 200),
  glas_fee numeric(5,2) not null default 1 check (glas_fee between 0 and 20),
  photo_url text,
  district text not null,
  lat double precision not null,   -- ungefähre Position (für alle sichtbar)
  lng double precision not null,
  when_label text not null,
  handover text not null default 'persönlich' check (handover in ('persönlich','kontaktlos')),
  payment text not null default 'bar' check (payment in ('bar','paypal')),
  note text not null default '',
  status text not null default 'offen' check (status in ('offen','angenommen','abgeholt','abgeschlossen')),
  collector_id uuid references public.profiles(id) on delete set null,
  owner_rated boolean not null default false,
  collector_rated boolean not null default false,
  paid boolean not null default false
);

-- Genaue Adresse: nur für Abgeber und angenommenen Sammler sichtbar
create table if not exists public.listing_private (
  listing_id uuid primary key references public.listings(id) on delete cascade,
  street text not null,
  lat double precision,
  lng double precision
);

create table if not exists public.messages (
  id bigint generated always as identity primary key,
  listing_id uuid not null references public.listings(id) on delete cascade,
  sender_id uuid references public.profiles(id) on delete set null, -- null = Systemnachricht
  text text not null check (char_length(text) between 1 and 1000),
  created_at timestamptz not null default now()
);

create table if not exists public.ratings (
  id bigint generated always as identity primary key,
  listing_id uuid not null references public.listings(id) on delete cascade,
  from_id uuid not null references public.profiles(id) on delete cascade,
  to_id uuid not null references public.profiles(id) on delete cascade,
  stars int not null check (stars between 1 and 5),
  text text not null default '',
  created_at timestamptz not null default now(),
  unique (listing_id, from_id)
);

-- Nachträglich ergänzte Spalten (für bestehende Datenbanken)
alter table public.profiles add column if not exists avatar_url text;
alter table public.profiles drop constraint if exists avatar_url_storage;
alter table public.profiles add constraint avatar_url_storage
  check (avatar_url is null or avatar_url like 'https://%.supabase.co/storage/v1/object/public/photos/%');

create index if not exists listings_status_idx on public.listings(status);
create index if not exists messages_listing_idx on public.messages(listing_id, created_at);
create index if not exists ratings_to_idx on public.ratings(to_id);

-- ============ Profil automatisch bei Registrierung anlegen ============

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  palette text[] := array['#1E9E4A','#0A6CD6','#8E4CC2','#C2571A','#1F8A70','#B23A62','#5B6B12','#3D5A80'];
begin
  insert into public.profiles (id, name, district, role, color)
  values (
    new.id,
    coalesce(nullif(trim(new.raw_user_meta_data->>'name'), ''), 'Neu bei Drop'),
    coalesce(nullif(new.raw_user_meta_data->>'district', ''), 'Mitte'),
    case when new.raw_user_meta_data->>'role' = 'collector' then 'collector' else 'giver' end,
    palette[1 + floor(random() * 8)::int]
  )
  on conflict (id) do nothing;
  return new;
end $$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ============ Sicherheitsregeln (Row Level Security) ============

alter table public.profiles enable row level security;
alter table public.listings enable row level security;
alter table public.listing_private enable row level security;
alter table public.messages enable row level security;
alter table public.ratings enable row level security;

drop policy if exists "profiles lesen" on public.profiles;
create policy "profiles lesen" on public.profiles for select to authenticated using (true);
drop policy if exists "eigenes profil anlegen" on public.profiles;
create policy "eigenes profil anlegen" on public.profiles for insert to authenticated
  with check (id = auth.uid());
drop policy if exists "eigenes profil ändern" on public.profiles;
create policy "eigenes profil ändern" on public.profiles for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

drop policy if exists "anfragen lesen" on public.listings;
create policy "anfragen lesen" on public.listings for select to authenticated using (true);
drop policy if exists "anfrage erstellen" on public.listings;
create policy "anfrage erstellen" on public.listings for insert to authenticated
  with check (owner_id = auth.uid() and status = 'offen' and collector_id is null);
drop policy if exists "offene anfrage löschen" on public.listings;
create policy "offene anfrage löschen" on public.listings for delete to authenticated
  using (owner_id = auth.uid() and status = 'offen');
-- Statuswechsel laufen nur über die Funktionen unten (kein direktes UPDATE).

drop policy if exists "adresse lesen" on public.listing_private;
create policy "adresse lesen" on public.listing_private for select to authenticated
  using (exists (select 1 from public.listings l where l.id = listing_id
                 and (l.owner_id = auth.uid() or l.collector_id = auth.uid())));
drop policy if exists "adresse speichern" on public.listing_private;
create policy "adresse speichern" on public.listing_private for insert to authenticated
  with check (exists (select 1 from public.listings l where l.id = listing_id and l.owner_id = auth.uid()));

drop policy if exists "nachrichten lesen" on public.messages;
create policy "nachrichten lesen" on public.messages for select to authenticated
  using (exists (select 1 from public.listings l where l.id = listing_id
                 and (l.owner_id = auth.uid() or l.collector_id = auth.uid())));
drop policy if exists "nachricht schreiben" on public.messages;
create policy "nachricht schreiben" on public.messages for insert to authenticated
  with check (sender_id = auth.uid() and exists (select 1 from public.listings l where l.id = listing_id
              and l.collector_id is not null and (l.owner_id = auth.uid() or l.collector_id = auth.uid())));

drop policy if exists "bewertungen lesen" on public.ratings;
create policy "bewertungen lesen" on public.ratings for select to authenticated using (true);
-- Bewertungen werden nur über rate_listing() geschrieben.


-- ============ Zugriffsrechte für eingeloggte Nutzer ============
-- (Neuere Supabase-Projekte geben neue Tabellen nicht automatisch frei.)
grant usage on schema public to anon, authenticated;
grant select, insert, update on public.profiles to authenticated;
grant select, insert, delete on public.listings to authenticated;
grant select, insert on public.listing_private to authenticated;
grant select, insert on public.messages to authenticated;
grant select on public.ratings to authenticated;

-- ============ Funktionen für den Ablauf ============

create or replace function public.sys_msg(p_listing uuid, p_text text)
returns void language sql security definer set search_path = public as $$
  insert into public.messages (listing_id, sender_id, text) values (p_listing, null, p_text);
$$;
revoke execute on function public.sys_msg(uuid, text) from public, anon, authenticated;

create or replace function public.accept_listing(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare n text;
begin
  update public.listings set status = 'angenommen', collector_id = auth.uid()
   where id = p_id and status = 'offen' and owner_id <> auth.uid();
  if not found then raise exception 'Diese Anfrage ist nicht mehr offen.'; end if;
  select name into n from public.profiles where id = auth.uid();
  perform public.sys_msg(p_id, n || ' hat die Abholung übernommen.');
end $$;

create or replace function public.release_listing(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare n text;
begin
  update public.listings set status = 'offen', collector_id = null
   where id = p_id and status = 'angenommen' and collector_id = auth.uid();
  if not found then raise exception 'Abholung kann nicht freigegeben werden.'; end if;
  select name into n from public.profiles where id = auth.uid();
  perform public.sys_msg(p_id, n || ' hat die Abholung wieder freigegeben.');
end $$;

create or replace function public.mark_picked(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  update public.listings set status = 'abgeholt'
   where id = p_id and status = 'angenommen' and collector_id = auth.uid();
  if not found then raise exception 'Status kann nicht geändert werden.'; end if;
  perform public.sys_msg(p_id, 'Als abgeholt markiert.');
end $$;

create or replace function public.confirm_done(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  update public.listings set status = 'abgeschlossen', paid = true
   where id = p_id and status = 'abgeholt' and owner_id = auth.uid();
  if not found then raise exception 'Abholung kann nicht bestätigt werden.'; end if;
  perform public.sys_msg(p_id, 'Abholung abgeschlossen.');
end $$;

create or replace function public.rate_listing(p_id uuid, p_stars int, p_text text)
returns void language plpgsql security definer set search_path = public as $$
declare l public.listings;
begin
  select * into l from public.listings where id = p_id;
  if l.id is null or l.status <> 'abgeschlossen' then raise exception 'Noch nicht abgeschlossen.'; end if;
  if auth.uid() = l.owner_id and not l.owner_rated then
    insert into public.ratings (listing_id, from_id, to_id, stars, text)
      values (p_id, auth.uid(), l.collector_id, p_stars, left(coalesce(p_text,''), 500));
    update public.listings set owner_rated = true where id = p_id;
  elsif auth.uid() = l.collector_id and not l.collector_rated then
    insert into public.ratings (listing_id, from_id, to_id, stars, text)
      values (p_id, auth.uid(), l.owner_id, p_stars, left(coalesce(p_text,''), 500));
    update public.listings set collector_rated = true where id = p_id;
  else
    raise exception 'Du hast hier schon bewertet.';
  end if;
end $$;

revoke execute on function public.accept_listing(uuid), public.release_listing(uuid), public.mark_picked(uuid),
  public.confirm_done(uuid), public.rate_listing(uuid, int, text) from public, anon;
grant execute on function public.accept_listing(uuid), public.release_listing(uuid), public.mark_picked(uuid),
  public.confirm_done(uuid), public.rate_listing(uuid, int, text) to authenticated;

-- ============ Foto-Speicher ============

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('photos', 'photos', true, 3145728, array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;

drop policy if exists "fotos hochladen" on storage.objects;
create policy "fotos hochladen" on storage.objects for insert to authenticated
  with check (bucket_id = 'photos' and (storage.foldername(name))[1] = auth.uid()::text);

-- ============ Live-Updates (Realtime) ============

do $$
declare t text;
begin
  foreach t in array array['profiles','listings','listing_private','messages','ratings'] loop
    if not exists (select 1 from pg_publication_tables
                   where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;

-- ============================================================
-- Update Dezember 2026 (identisch mit update-2026-12-feedback.sql)
-- ============================================================

-- ===== Neue Spalten =====
alter table public.listings add column if not exists deposit_mode text not null default 'collector';
alter table public.listings drop constraint if exists listings_deposit_mode_check;
alter table public.listings add constraint listings_deposit_mode_check check (deposit_mode in ('collector','return'));

alter table public.listings add column if not exists bag_size text;
alter table public.listings drop constraint if exists listings_bag_size_check;
alter table public.listings add constraint listings_bag_size_check check (bag_size is null or bag_size in ('klein','mittel','gross'));

alter table public.listings add column if not exists eta text;
alter table public.listings drop constraint if exists listings_eta_check;
alter table public.listings add constraint listings_eta_check check (eta is null or eta ~ '^[0-2][0-9]:[0-5][0-9]$');

alter table public.listing_private add column if not exists spot_photo_url text;
alter table public.listing_private add column if not exists pickup_photo_url text;
alter table public.listing_private drop constraint if exists private_photos_storage;
alter table public.listing_private add constraint private_photos_storage check (
  (spot_photo_url is null or spot_photo_url like 'https://%.supabase.co/storage/v1/object/public/photos/%') and
  (pickup_photo_url is null or pickup_photo_url like 'https://%.supabase.co/storage/v1/object/public/photos/%'));

-- ===== Kurznamen: andere sehen nur "Anna K." =====
create or replace function public.short_name(n text)
returns text language sql immutable as $$
  select case when position(' ' in trim(n)) > 0
    then split_part(trim(n), ' ', 1) || ' ' || upper(left(split_part(trim(n), ' ', 2), 1)) || '.'
    else trim(n) end;
$$;

create or replace view public.public_profiles as
  select id, public.short_name(name) as name, district, role, paypal, bio, color, avatar_url, created_at
  from public.profiles;
revoke all on public.public_profiles from anon, public;
grant select on public.public_profiles to authenticated;

-- Vollständige Profile (mit ganzem Namen) sieht jeder nur von sich selbst
drop policy if exists "profiles lesen" on public.profiles;
drop policy if exists "eigenes profil lesen" on public.profiles;
create policy "eigenes profil lesen" on public.profiles for select to authenticated using (id = auth.uid());

-- ===== Abläufe mit Ankunftszeit und Abholfoto =====
drop function if exists public.accept_listing(uuid);
create or replace function public.accept_listing(p_id uuid, p_eta text default null)
returns void language plpgsql security definer set search_path = public as $$
declare n text;
begin
  if p_eta is not null and p_eta !~ '^[0-2][0-9]:[0-5][0-9]$' then raise exception 'Ungültige Uhrzeit.'; end if;
  update public.listings set status = 'angenommen', collector_id = auth.uid(), eta = p_eta
   where id = p_id and status = 'offen' and owner_id <> auth.uid();
  if not found then raise exception 'Diese Anfrage ist nicht mehr offen.'; end if;
  select public.short_name(name) into n from public.profiles where id = auth.uid();
  perform public.sys_msg(p_id, n || ' hat die Abholung übernommen' ||
    case when p_eta is null then '.' else ' und kommt ca. um ' || p_eta || ' Uhr.' end);
end $$;

create or replace function public.release_listing(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare n text;
begin
  update public.listings set status = 'offen', collector_id = null, eta = null
   where id = p_id and status = 'angenommen' and collector_id = auth.uid();
  if not found then raise exception 'Abholung kann nicht freigegeben werden.'; end if;
  select public.short_name(name) into n from public.profiles where id = auth.uid();
  perform public.sys_msg(p_id, n || ' hat die Abholung wieder freigegeben.');
end $$;

create or replace function public.set_eta(p_id uuid, p_eta text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_eta is null or p_eta !~ '^[0-2][0-9]:[0-5][0-9]$' then raise exception 'Ungültige Uhrzeit.'; end if;
  update public.listings set eta = p_eta
   where id = p_id and status = 'angenommen' and collector_id = auth.uid();
  if not found then raise exception 'Ankunftszeit kann nicht geändert werden.'; end if;
  perform public.sys_msg(p_id, 'Neue Ankunftszeit: ca. ' || p_eta || ' Uhr.');
end $$;

drop function if exists public.mark_picked(uuid);
create or replace function public.mark_picked(p_id uuid, p_photo text default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_photo is not null and p_photo not like 'https://%.supabase.co/storage/v1/object/public/photos/%' then
    raise exception 'Ungültiges Foto.'; end if;
  update public.listings set status = 'abgeholt'
   where id = p_id and status = 'angenommen' and collector_id = auth.uid();
  if not found then raise exception 'Status kann nicht geändert werden.'; end if;
  if p_photo is not null then
    update public.listing_private set pickup_photo_url = p_photo where listing_id = p_id;
  end if;
  perform public.sys_msg(p_id, 'Als abgeholt markiert' || case when p_photo is null then '.' else ' (mit Foto).' end);
end $$;

revoke execute on function public.accept_listing(uuid, text), public.release_listing(uuid), public.set_eta(uuid, text),
  public.mark_picked(uuid, text) from public, anon;
grant execute on function public.accept_listing(uuid, text), public.release_listing(uuid), public.set_eta(uuid, text),
  public.mark_picked(uuid, text) to authenticated;

-- ============================================================
-- Update Dezember 2026, Teil 2 (identisch mit update-2026-12-konto.sql)
-- ============================================================

-- ===== Offene Anfragen bearbeiten (nur bestimmte Felder, nur solange offen) =====
revoke update on public.listings from authenticated;
grant update (einweg, mehrweg, kisten, glas, glas_fee, bag_size, deposit_mode, photo_url, district, lat, lng,
  when_label, handover, payment, note) on public.listings to authenticated;
drop policy if exists "offene anfrage ändern" on public.listings;
create policy "offene anfrage ändern" on public.listings for update to authenticated
  using (owner_id = auth.uid() and status = 'offen')
  with check (owner_id = auth.uid() and status = 'offen' and collector_id is null);

revoke update on public.listing_private from authenticated;
grant update (street, lat, lng, spot_photo_url) on public.listing_private to authenticated;
drop policy if exists "adresse ändern" on public.listing_private;
create policy "adresse ändern" on public.listing_private for update to authenticated
  using (exists (select 1 from public.listings l where l.id = listing_id and l.owner_id = auth.uid() and l.status = 'offen'))
  with check (exists (select 1 from public.listings l where l.id = listing_id and l.owner_id = auth.uid() and l.status = 'offen'));

-- ===== Eigene Fotos auflisten und löschen (für "Konto löschen") =====
drop policy if exists "eigene fotos sehen" on storage.objects;
create policy "eigene fotos sehen" on storage.objects for select to authenticated
  using (bucket_id = 'photos' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "eigene fotos löschen" on storage.objects;
create policy "eigene fotos löschen" on storage.objects for delete to authenticated
  using (bucket_id = 'photos' and (storage.foldername(name))[1] = auth.uid()::text);

-- ===== Konto löschen =====
create or replace function public.delete_my_account()
returns void language plpgsql security definer set search_path = public as $$
declare
  me uuid := auth.uid();
  r record;
begin
  if me is null then raise exception 'Nicht angemeldet.'; end if;
  -- Übernommene, noch nicht abgeholte Abholungen wieder freigeben
  for r in select id from public.listings where collector_id = me and status = 'angenommen' loop
    update public.listings set status = 'offen', collector_id = null, eta = null where id = r.id;
    perform public.sys_msg(r.id, 'Der Sammler hat sein Konto gelöscht. Die Anfrage ist wieder offen.');
  end loop;
  -- Löscht Konto, Profil, eigene Anfragen, Nachrichten und Bewertungen (über "on delete cascade")
  delete from auth.users where id = me;
end $$;
revoke execute on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;

-- ============================================================
-- Update Dezember 2026, Teil 3 (identisch mit update-2026-12-pfandanteil.sql)
-- ============================================================

alter table public.listings add column if not exists deposit_share int not null default 0;
alter table public.listings drop constraint if exists listings_deposit_share_check;
alter table public.listings add constraint listings_deposit_share_check check (deposit_share between 0 and 100);

-- Bestehende Anfragen mit "Ich will es zurück" übernehmen
update public.listings set deposit_share = 100 where deposit_mode = 'return' and deposit_share = 0;

-- Darf beim Bearbeiten offener Anfragen geändert werden
grant update (deposit_share) on public.listings to authenticated;
