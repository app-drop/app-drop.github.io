-- Drop – Update nach den Feedback-Gesprächen (Dezember 2026)
-- Pfand-Modell, Beutelgrößen, Ablage- und Abholfoto, Ankunftszeit, Kurznamen
-- Einmal im SQL Editor ausführen. Kann gefahrlos erneut ausgeführt werden.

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
