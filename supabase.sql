-- Run in Supabase SQL Editor after reviewing the access policy below.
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

-- Access rule: every authenticated user can read and manage all stock rows.
create policy "Authenticated users manage shared stock"
on public.items for all to authenticated
using (true) with check (true);
