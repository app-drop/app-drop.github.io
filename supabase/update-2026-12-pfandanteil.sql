-- Drop – Update: Pfand frei aufteilen (0, 25, 50, 75 oder 100 % zurück an den Abgeber)
-- Einmal im SQL Editor ausführen. Kann gefahrlos erneut ausgeführt werden.

alter table public.listings add column if not exists deposit_share int not null default 0;
alter table public.listings drop constraint if exists listings_deposit_share_check;
alter table public.listings add constraint listings_deposit_share_check check (deposit_share between 0 and 100);

-- Bestehende Anfragen mit "Ich will es zurück" übernehmen
update public.listings set deposit_share = 100 where deposit_mode = 'return' and deposit_share = 0;

-- Darf beim Bearbeiten offener Anfragen geändert werden
grant update (deposit_share) on public.listings to authenticated;
