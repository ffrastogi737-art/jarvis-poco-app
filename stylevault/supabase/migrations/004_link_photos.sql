-- StyleVault 004: an optional product photo on each hand-added affiliate link. Safe to run more than once. Run after 002.
alter table public.curated_affiliate_links add column if not exists image_path text not null default '';  -- path in the public "shop" bucket
