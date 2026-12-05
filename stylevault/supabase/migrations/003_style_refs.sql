-- StyleVault 003: reference photos for the stylist's shopping ideas. Safe to run more than once. Run after 001 + 002.
-- The owner uploads good photos (kept in the public "shop" bucket under ref/); the app shows the photo whose keyword
-- appears in a suggested item's name, e.g. keyword "block heels" -> every "Golden Block Heels" idea.
create table if not exists public.style_refs (
  id         uuid primary key default gen_random_uuid(),
  keyword    text not null check (length(btrim(keyword)) > 0),
  category   text not null default 'other',   -- top, bottom, footwear, jewellery, bag, other
  image_path text not null,
  created_at timestamptz not null default now()
);
alter table public.style_refs enable row level security;
drop policy if exists style_refs_read on public.style_refs;
drop policy if exists style_refs_owner_write on public.style_refs;
create policy style_refs_read on public.style_refs for select to anon, authenticated using (true);
create policy style_refs_owner_write on public.style_refs for all to authenticated using (public.is_owner()) with check (public.is_owner());
revoke all on public.style_refs from anon, authenticated;
grant select on public.style_refs to anon, authenticated;
grant insert, update, delete on public.style_refs to authenticated;
grant all on public.style_refs to service_role;
