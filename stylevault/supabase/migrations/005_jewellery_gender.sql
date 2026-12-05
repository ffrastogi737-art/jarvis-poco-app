-- StyleVault 005: who a showroom piece is made for, so the stylist can show a chain or ring to a man and a necklace to a woman.
-- Safe to run more than once. Run after 002.
alter table public.shop_jewellery add column if not exists for_gender text not null default 'all';
alter table public.shop_jewellery drop constraint if exists shop_jewellery_for_gender_check;
alter table public.shop_jewellery add constraint shop_jewellery_for_gender_check check (for_gender in ('all', 'men', 'women'));
