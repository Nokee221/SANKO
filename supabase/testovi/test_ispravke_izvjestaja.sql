-- Test serverskih popravki iz izvještaja 07.12.2026. (bugovi 1, 2, 4, 7, 8, 9, 11, 14).
--
-- Pokreće se u SQL Editoru DEV baze (NE na produkciji). Napravi probni lokal sa dva
-- radnika i artiklom, prođe kroz bugove i na kraju javi rezultat kao grešku:
-- greška poništava sve, pa u bazi ne ostaje ništa od testa. Poruka „TEST ZAVRŠEN”
-- znači da je test prošao do kraja; u njoj je red za svaki bug (OK / NIJE OK).
--
-- Treba: sve migracije do 20261208020000_ispravke_izvjestaja_3.sql.

do $test$
declare
  v_org uuid;
  v_venue uuid;
  v_amra uuid;
  v_dino uuid;
  v_kola uuid;
  v_shift uuid := gen_random_uuid();
  v_order jsonb;
  v_served uuid;
  v_vendor uuid;
  v_n integer;
  v_date date;
  v_ok boolean;
  v_msg text;
  v_report text := '';
  v_failed integer := 0;
  v_json jsonb;
begin
  -- ---------------------------------------------------------------- priprema
  insert into public.organizations (name) values ('TEST izvještaj') returning id into v_org;
  insert into public.venues (org_id, name, code, paid_until, work_mode, kasa_mode)
  values (v_org, 'TEST lokal', 'T' || upper(substr(md5(random()::text), 1, 5)),
    current_date + 30, 'kasa', true)
  returning id into v_venue;
  insert into public.workers (venue_id, name, can_lead) values (v_venue, 'Amra', true)
  returning id into v_amra;
  insert into public.workers (venue_id, name) values (v_venue, 'Dino')
  returning id into v_dino;
  insert into public.items (venue_id, name, price, initial_qty)
  values (v_venue, 'KOLA', 350, 50) returning id into v_kola;
  insert into private.worker_sessions (token_hash, device_id, worker_id, venue_id) values
    (private.token_hash('test-tok-amra'), 'test-uredjaj-amra-0001', v_amra, v_venue),
    (private.token_hash('test-tok-dino'), 'test-uredjaj-dino-0001', v_dino, v_venue);

  -- ---------------------------------------------------------------- bug 1
  -- Kasa, nema otvorene smjene: narudžba se ne prima (SK021).
  v_ok := false;
  begin
    perform public.place_order('test-tok-amra', jsonb_build_object(
      'id', gen_random_uuid(), 'lines', jsonb_build_array(
        jsonb_build_object('item_id', v_kola, 'qty', 1))));
  exception when sqlstate 'SK021' then v_ok := true;
  end;
  v_report := v_report || format(E'\nBug 1  (narudžba bez smjene, kasa → SK021): %s',
    case when v_ok then 'OK' else 'NIJE OK' end);
  if not v_ok then v_failed := v_failed + 1; end if;

  perform public.start_shift('test-tok-amra', v_shift);

  -- ---------------------------------------------------------------- bug 14
  -- Smjena je počela „juče” (prije ponoći): narudžba dobija dan smjene i broj ide dalje.
  update public.shifts set business_date = current_date - 1 where id = v_shift;
  insert into public.orders (id, venue_id, business_date, number, worker_id, worker_name,
    created_at)
  values (gen_random_uuid(), v_venue, current_date - 1, 7, v_amra, 'Amra', now());
  v_order := public.place_order('test-tok-amra', jsonb_build_object(
    'id', gen_random_uuid(), 'lines', jsonb_build_array(
      jsonb_build_object('item_id', v_kola, 'qty', 1))));
  select o.business_date, o.number into v_date, v_n
  from public.orders o where o.id = (v_order ->> 'id')::uuid;
  v_ok := v_date = current_date - 1 and v_n = 8;
  v_report := v_report || format(E'\nBug 14 (broj narudžbe po danu smjene, 7 → 8): %s (dan %s, broj %s)',
    case when v_ok then 'OK' else 'NIJE OK' end, v_date, v_n);
  if not v_ok then v_failed := v_failed + 1; end if;

  -- ---------------------------------------------------------------- bug 9
  -- „Moje narudžbe” (waiter_orders, mine): od početka smjene, ne od ponoći. Narudžba
  -- od danas, ali prije početka smjene, ne smije biti tu.
  insert into public.orders (id, venue_id, business_date, number, worker_id, worker_name,
    created_at)
  values (gen_random_uuid(), v_venue, current_date, 1, v_amra, 'Amra', now() - interval '1 hour');
  v_json := public.waiter_orders('test-tok-amra', true);
  v_ok := jsonb_array_length(v_json) = 2
    and not exists (select 1 from jsonb_array_elements(v_json) e
                    where (e ->> 'created_at')::timestamptz < now());
  v_report := v_report || format(E'\nBug 9  (Moje narudžbe po smjeni): %s (%s narudžbe)',
    case when v_ok then 'OK' else 'NIJE OK' end, jsonb_array_length(v_json));
  if not v_ok then v_failed := v_failed + 1; end if;

  -- ---------------------------------------------------------------- bug 2
  -- Konobar ne stornira posluženu narudžbu; šef smjene može.
  perform public.join_shift('test-tok-dino');
  v_order := public.place_order('test-tok-dino', jsonb_build_object(
    'id', gen_random_uuid(), 'lines', jsonb_build_array(
      jsonb_build_object('item_id', v_kola, 'qty', 1))));
  v_served := (v_order ->> 'id')::uuid;
  perform public.set_order_done('test-tok-dino', v_served, true);
  v_ok := false;
  begin
    perform public.cancel_order('test-tok-dino', v_served, 'Gost odustao');
  exception when others then
    v_ok := sqlerrm like '%već poslužena%';
  end;
  begin
    perform public.cancel_order('test-tok-amra', v_served, 'Gost vratio piće');
  exception when others then
    v_ok := false;
  end;
  v_ok := v_ok and exists (select 1 from public.orders o
    where o.id = v_served and o.cancelled_at is not null and o.done_at is not null);
  v_report := v_report || format(E'\nBug 2  (storno poslužene: konobar ne, šef da): %s',
    case when v_ok then 'OK' else 'NIJE OK' end);
  if not v_ok then v_failed := v_failed + 1; end if;

  -- ---------------------------------------------------------------- bug 11
  -- Šank saznaje za storno sa razlogom.
  v_json := public.bar_cancelled('test-tok-dino', now() - interval '1 hour');
  v_ok := exists (select 1 from jsonb_array_elements(v_json) e
    where (e ->> 'id')::uuid = v_served and e ->> 'cancel_reason' = 'Gost vratio piće');
  v_report := v_report || format(E'\nBug 11 (šank vidi storno i razlog): %s',
    case when v_ok then 'OK' else 'NIJE OK' end);
  if not v_ok then v_failed := v_failed + 1; end if;

  -- ---------------------------------------------------------------- bug 7
  -- „Završi moju smjenu”, pa ponovni ulazak: opet može kucati.
  perform public.member_finish('test-tok-dino', v_shift);
  v_json := public.join_shift('test-tok-dino');
  v_ok := (v_json -> 'member' ->> 'finished_at') is null;
  begin
    perform public.place_order('test-tok-dino', jsonb_build_object(
      'id', gen_random_uuid(), 'lines', jsonb_build_array(
        jsonb_build_object('item_id', v_kola, 'qty', 1))));
  exception when others then
    v_ok := false;
  end;
  v_report := v_report || format(E'\nBug 7  (povratak u smjenu poslije završetka): %s',
    case when v_ok then 'OK' else 'NIJE OK' end);
  if not v_ok then v_failed := v_failed + 1; end if;

  -- ---------------------------------------------------------------- bug 4
  -- Smjena prelazi na drugi uređaj istog radnika: stari uređaj to sazna.
  v_ok := public.shift_on_this_device('test-tok-amra', v_shift);
  update public.shifts set device_id = 'test-drugi-uredjaj-0001' where id = v_shift;
  v_ok := v_ok and not public.shift_on_this_device('test-tok-amra', v_shift);
  v_report := v_report || format(E'\nBug 4  (uređaj zna da je smjena nastavljena drugdje): %s',
    case when v_ok then 'OK' else 'NIJE OK' end);
  if not v_ok then v_failed := v_failed + 1; end if;

  -- ---------------------------------------------------------------- bug 8
  -- „Više konobara” se ne mijenja dok je smjena otvorena (treba superadmin na DEV-u).
  select v.user_id into v_vendor from private.vendor_admins v limit 1;
  if v_vendor is null then
    v_report := v_report || E'\nBug 8  (prekidač usred smjene): PRESKOČENO (nema superadmina)';
  else
    perform set_config('request.jwt.claim.sub', v_vendor::text, true);
    perform set_config('request.jwt.claims',
      jsonb_build_object('sub', v_vendor, 'role', 'authenticated')::text, true);
    v_ok := false;
    begin
      perform public.vendor_set_kasa_mode(v_venue, false);
    exception when others then
      v_ok := sqlerrm like '%otvorenu smjenu%';
      v_msg := sqlerrm;
    end;
    v_ok := v_ok and (select kasa_mode from public.venues where id = v_venue);
    v_report := v_report || format(E'\nBug 8  (prekidač usred smjene odbijen): %s%s',
      case when v_ok then 'OK' else 'NIJE OK' end,
      case when v_ok then '' else ' (' || coalesce(v_msg, 'promjena je prošla') || ')' end);
    if not v_ok then v_failed := v_failed + 1; end if;
  end if;

  -- ---------------------------------------------------------------- bug 1, nastavak
  -- Poslije zaključenja: kasa odbija, obračun prima kao prije.
  update public.shifts set closed_at = now() where id = v_shift;
  v_ok := false;
  begin
    perform public.place_order('test-tok-amra', jsonb_build_object(
      'id', gen_random_uuid(), 'lines', jsonb_build_array(
        jsonb_build_object('item_id', v_kola, 'qty', 1))));
  exception when sqlstate 'SK021' then v_ok := true;
  end;
  update public.venues set work_mode = 'obracun' where id = v_venue;
  begin
    perform public.place_order('test-tok-amra', jsonb_build_object(
      'id', gen_random_uuid(), 'lines', jsonb_build_array(
        jsonb_build_object('item_id', v_kola, 'qty', 1))));
  exception when others then
    v_ok := false;
  end;
  v_report := v_report || format(E'\nBug 1  (poslije zaključenja: kasa odbija, obračun prima): %s',
    case when v_ok then 'OK' else 'NIJE OK' end);
  if not v_ok then v_failed := v_failed + 1; end if;

  -- ---------------------------------------------------------------- rezultat
  raise exception E'TEST ZAVRŠEN: %\n(sve iz testa je poništeno, u bazi nije ostalo ništa)%',
    case when v_failed = 0 then 'SVE OK' else v_failed || ' NIJE OK' end, v_report
    using errcode = 'P0001';
end;
$test$;
