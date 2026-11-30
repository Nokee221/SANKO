-- Prodano iz narudžbi: koliko je čega naručeno u lokalu od početka smjene, sa svih
-- telefona. Telefon to upisuje kao prodano, pa konobar na kraju smjene ne broji
-- artikle; artikal bez narudžbi ostaje na istom stanju.

create or replace function public.shift_ordered(p_token text, p_shift_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_session private.worker_sessions := private.require_session(p_token);
  v_shift public.shifts;
begin
  select * into v_shift from public.shifts s
  where s.id = p_shift_id and s.venue_id = v_session.venue_id;
  if not found then
    raise exception 'Smjena ne postoji.' using errcode = 'P0002';
  end if;
  -- {item_id: količina}; kafa sa izborom (duža, sa mlijekom) je isti artikal.
  return coalesce((
    select jsonb_object_agg(t.item_id, t.qty)
    from (
      select l.item_id, sum(l.qty)::integer as qty
      from public.orders o
      join public.order_lines l on l.order_id = o.id
      where o.venue_id = v_shift.venue_id
        and o.created_at >= v_shift.opened_at
        and (v_shift.closed_at is null or o.created_at <= v_shift.closed_at)
      group by l.item_id
    ) t
  ), '{}'::jsonb);
end;
$$;

revoke execute on function public.shift_ordered(text, uuid) from public;
grant execute on function public.shift_ordered(text, uuid) to anon, authenticated;
