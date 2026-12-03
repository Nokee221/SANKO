-- Više šankera: svi vide sve narudžbe, a ko klikne „Preuzimam”, ostali vide da je
-- sprema on, pa dvojica ne spremaju istu narudžbu. Gotovu narudžbu i dalje može
-- označiti bilo ko na šanku (npr. kad onaj ko je preuzeo ode sa smjene).
--
-- Samo dodaje: nove kolone (prazne), nova polja u narudžbi koju telefon čita i novu
-- funkciju claim_order. Stara aplikacija ne zna za njih i radi kao i prije.

alter table public.orders
  add column claimed_by uuid references public.workers (id) on delete set null,
  add column claimed_by_name text,
  add column claimed_at timestamptz;

-- Narudžba za telefon nosi i ko je sprema.
create or replace function private.order_json(p_order public.orders)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'id', p_order.id,
    'number', p_order.number,
    'worker_id', p_order.worker_id,
    'worker_name', p_order.worker_name,
    'table_name', p_order.table_name,
    'note', p_order.note,
    'created_at', p_order.created_at,
    'done_at', p_order.done_at,
    'claimed_by', p_order.claimed_by,
    'claimed_by_name', p_order.claimed_by_name,
    'claimed_at', p_order.claimed_at,
    'lines', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'item_id', l.item_id, 'name', l.item_name, 'variant', l.variant,
          'price', l.price, 'qty', l.qty)
        order by l.sort_order, l.item_name, l.variant)
      from public.order_lines l
      where l.order_id = p_order.id
    ), '[]'::jsonb)
  );
$$;

-- Šanker preuzima narudžbu (p_claim = true) ili je pušta (false). Preuzeta narudžba
-- se ne može preuzeti od drugoga; pustiti je može samo onaj ko ju je preuzeo.
create function public.claim_order(p_token text, p_order_id uuid, p_claim boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_session private.worker_sessions := private.require_session(p_token);
  v_order public.orders;
  v_name text;
begin
  -- Zaključan red: dva šankera u istom trenutku ne mogu oba preuzeti istu narudžbu.
  select * into v_order from public.orders o
  where o.id = p_order_id and o.venue_id = v_session.venue_id
  for update;
  if not found then
    raise exception 'Narudžba ne postoji.' using errcode = 'P0002';
  end if;

  if p_claim then
    if v_order.done_at is not null then
      raise exception 'Narudžba je već gotova.' using errcode = 'P0001';
    end if;
    if v_order.claimed_by is not null and v_order.claimed_by <> v_session.worker_id then
      raise exception 'Narudžbu već sprema %.', v_order.claimed_by_name using errcode = 'P0001';
    end if;
    select w.name into v_name from public.workers w where w.id = v_session.worker_id;
    update public.orders o
    set claimed_by = v_session.worker_id,
        claimed_by_name = v_name,
        claimed_at = coalesce(o.claimed_at, now())
    where o.id = v_order.id
    returning * into v_order;
  elsif v_order.claimed_by = v_session.worker_id then
    update public.orders o
    set claimed_by = null, claimed_by_name = null, claimed_at = null
    where o.id = v_order.id
    returning * into v_order;
  end if;

  return private.order_json(v_order);
end;
$$;

revoke execute on function public.claim_order(text, uuid, boolean) from public;
grant execute on function public.claim_order(text, uuid, boolean) to anon, authenticated;
