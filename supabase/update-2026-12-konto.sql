-- Drop – Update: Anfragen bearbeiten, Konto löschen, eigene Fotos verwalten (Dezember 2026)
-- Einmal im SQL Editor ausführen. Kann gefahrlos erneut ausgeführt werden.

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
