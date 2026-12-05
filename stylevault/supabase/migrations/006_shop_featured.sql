-- StyleVault 006: "Popular / Featured" pieces chosen by the owner (no fake sales counts). Safe to run more than once. Run after 002.
alter table public.shop_jewellery add column if not exists is_featured boolean not null default false;
create index if not exists shop_jewellery_created_idx on public.shop_jewellery (created_at desc);
