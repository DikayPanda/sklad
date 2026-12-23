-- Shared stock table and access policy.
create table if not exists public.items (
  id uuid primary key default gen_random_uuid(),
  category text not null,
  subcategory text not null default '',
  name text not null,
  color text not null default '',
  location text not null default '',
  qty numeric not null default 0 check (qty >= 0),
  unit text not null default 'шт.',
  comment text not null default ''
);

alter table public.items enable row level security;
grant select, insert, update, delete on public.items to authenticated;
drop trigger if exists items_capture_change on public.items;
alter table public.items drop constraint if exists items_qty_integer;
update public.items set qty = round(qty) where qty <> round(qty);
alter table public.items add constraint items_qty_integer check (qty = trunc(qty));
drop policy if exists "Authenticated users manage shared stock" on public.items;
create policy "Authenticated users manage shared stock"
on public.items for all to authenticated
using (true) with check (true);

-- Change history. The trigger captures the authenticated actor from the JWT.
create table if not exists public.item_changes (
  id bigint generated always as identity primary key,
  actor_id uuid,
  actor_email text not null default '',
  action text not null,
  item_id uuid,
  item_category text not null default '',
  item_name text not null default '',
  old_qty numeric,
  new_qty numeric,
  created_at timestamptz not null default now()
);

alter table public.item_changes enable row level security;
revoke all on public.item_changes from anon;
grant select on public.item_changes to authenticated;
drop policy if exists "Authenticated users read stock history" on public.item_changes;
create policy "Authenticated users read stock history"
on public.item_changes for select to authenticated using (true);

create or replace function public.capture_item_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    insert into public.item_changes(actor_id, actor_email, action, item_id, item_category, item_name, old_qty, new_qty)
    values (auth.uid(), coalesce(auth.jwt() ->> 'email', 'Система'), 'Добавлено', new.id, new.category, new.name, null, new.qty);
    return new;
  elsif tg_op = 'UPDATE' then
    insert into public.item_changes(actor_id, actor_email, action, item_id, item_category, item_name, old_qty, new_qty)
    values (auth.uid(), coalesce(auth.jwt() ->> 'email', 'Система'), case when new.qty < old.qty then 'Взял' when new.qty > old.qty then 'Добавил' else 'Изменено' end, new.id, new.category, new.name, old.qty, new.qty);
    return new;
  else
    insert into public.item_changes(actor_id, actor_email, action, item_id, item_category, item_name, old_qty, new_qty)
    values (auth.uid(), coalesce(auth.jwt() ->> 'email', 'Система'), 'Удалено', old.id, old.category, old.name, old.qty, null);
    return old;
  end if;
end;
$$;

create or replace function public.apply_item_movement(p_item_id uuid, p_take integer, p_add integer)
returns numeric
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_qty numeric;
begin
  if p_take < 0 or p_add < 0 then
    raise exception 'Movement values cannot be negative';
  end if;
  update public.items
  set qty = qty - p_take + p_add
  where id = p_item_id and qty >= p_take
  returning qty into v_qty;
  if not found then
    raise exception 'Insufficient stock or item not found';
  end if;
  return v_qty;
end;
$$;
revoke all on function public.apply_item_movement(uuid, integer, integer) from public, anon;
grant execute on function public.apply_item_movement(uuid, integer, integer) to authenticated;

create trigger items_capture_change
after insert or update or delete on public.items
for each row execute function public.capture_item_change();
