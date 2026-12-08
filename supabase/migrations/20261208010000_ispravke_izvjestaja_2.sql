-- Ispravke iz izvještaja ručnog testiranja grane nacin-rada (07.12.2026.), drugi dio.
--
-- Bug 4: isti radnik nastavi smjenu na drugom uređaju, a stari uređaj to ne zna dok ne
--        pošalje unos (koji se tada izgubi). Nova funkcija shift_on_this_device: telefon
--        pri svakom osvježavanju (⟳, svakih 30 s, otvaranje Ulaza, Rashoda i STANJA) pita
--        vodi li on još svoju smjenu, pa je pusti prije nego što se unese nešto novo.
--        Samo čita; stara aplikacija (a963945) je ne zove.
--
-- Bug 7: konobar koji je greškom kliknuo „Završi moju smjenu” ponovo ulazi u istu smjenu
--        (join_shift briše finished_at). Važi samo za lokal sa više konobara u smjeni.
--
-- Bug 8: „Više konobara u smjeni” se ne mijenja dok lokal ima otvorenu smjenu, isto kao
--        način rada (vendor_set_work_mode).
--
-- Mire (više konobara isključeno) radi kao prije: join_shift i prekidač se tamo ne
-- koriste, a nova funkcija samo čita. Funkcije se zamjenjuju (create or replace) ili su
-- nove, pa se skripta može pokrenuti ponovo.

-- ---------------------------------------------------------------------------
-- Bug 4: vodi li ovaj uređaj još smjenu
-- ---------------------------------------------------------------------------

-- false kad je smjenu isti radnik u međuvremenu nastavio na drugom uređaju; true i kad
-- smjene nema ili nije radnikova (to telefon saznaje preko fetch_shift i shift_status).
create or replace function public.shift_on_this_device(p_token text, p_shift_id uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_session private.worker_sessions := private.require_session(p_token);
begin
  return not exists (
    select 1 from public.shifts s
    where s.id = p_shift_id
      and s.venue_id = v_session.venue_id
      and s.worker_id = v_session.worker_id
      and s.closed_at is null
      and s.device_id is not null
      and s.device_id <> v_session.device_id);
end;
$$;
revoke execute on function public.shift_on_this_device(text, uuid) from public;
grant execute on function public.shift_on_this_device(text, uuid) to anon, authenticated;

-- ---------------------------------------------------------------------------
-- Bug 7: ponovni ulazak u smjenu poslije „Završi moju smjenu”
-- ---------------------------------------------------------------------------

-- Konobar se pridružuje smjeni koju vodi šef. Ako je svoju smjenu već završio, ponovni
-- ulazak je vraća (npr. završio je greškom), pa opet kuca narudžbe.
create or replace function public.join_shift(p_token text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_session private.worker_sessions := private.require_session(p_token);
  v_venue public.venues;
  v_shift public.shifts;
  v_worker public.workers;
begin
  select * into v_venue from public.venues v where v.id = v_session.venue_id;
  if not v_venue.kasa_mode then
    raise exception 'Ovaj lokal radi sa jednim konobarom u smjeni.' using errcode = 'P0001';
  end if;
  if not private.venue_is_paid(v_venue) then
    raise exception 'Pretplata za ovaj lokal je istekla.' using errcode = 'P0001';
  end if;
  select * into v_shift from public.shifts s
  where s.venue_id = v_venue.id and s.closed_at is null;
  if not found then
    raise exception 'Nema otvorene smjene. Šef smjene je prvo otvara.' using errcode = 'P0002';
  end if;
  if v_shift.worker_id = v_session.worker_id then
    return public.venue_shift(p_token);
  end if;
  select * into v_worker from public.workers w where w.id = v_session.worker_id;
  insert into public.shift_members (shift_id, worker_id, venue_id, worker_name)
  values (v_shift.id, v_worker.id, v_venue.id, v_worker.name)
  on conflict (shift_id, worker_id) do update set finished_at = null;
  return public.venue_shift(p_token);
end;
$$;

-- ---------------------------------------------------------------------------
-- Bug 8: „Više konobara u smjeni” samo kad lokal nema otvorene smjene
-- ---------------------------------------------------------------------------

create or replace function public.vendor_set_kasa_mode(p_venue_id uuid, p_on boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.require_vendor();
  if not exists (select 1 from public.venues v where v.id = p_venue_id) then
    raise exception 'Lokal ne postoji' using errcode = 'P0002';
  end if;
  if exists (
    select 1 from public.venues v
    where v.id = p_venue_id and v.kasa_mode <> coalesce(p_on, false)
      and exists (select 1 from public.shifts s where s.venue_id = v.id and s.closed_at is null)
  ) then
    raise exception 'Lokal ima otvorenu smjenu. „Više konobara u smjeni” se mijenja kad se '
      'smjena zaključi.' using errcode = 'P0001';
  end if;
  update public.venues v set kasa_mode = coalesce(p_on, false) where v.id = p_venue_id;
end;
$$;
