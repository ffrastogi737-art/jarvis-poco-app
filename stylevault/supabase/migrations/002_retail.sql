-- StyleVault — 002_retail.sql   (run AFTER 001_init.sql; safe to re-run)
-- Shri Radha Krishna Jewellers + Neeraj Jewellers: phone+PIN accounts, ₹100 shop-to-unlock 30-day pass, referrals,
-- owner panel (unlock codes, jewellery catalogue, 24h holds), affiliate links, app config, daily AI limit.
--
-- Security model
--  * Pass/owner/phone columns on `profiles` can NEVER be changed by the app itself (a trigger keeps the old values);
--    they only change through the SECURITY DEFINER functions below or the server (service role).
--  * `unlock_codes`, `pin_credentials` are invisible to customers. `shop_reservations` rows are private to the customer
--    (the owner sees all). `shop_jewellery`, `curated_affiliate_links`, `app_config` are public to read, owner-only to write.

-- ───────────────────────────── app_config (public read) ─────────────────────────────
create table if not exists public.app_config (
  key        text primary key,
  value      jsonb not null,
  updated_at timestamptz not null default now()
);
insert into public.app_config (key, value) values
  ('latest_version',      '0'),                    -- build number of the newest APK (CI uses the GitHub run number)
  ('apk_download_url',    '""'),
  ('force_update',        'false'),
  ('review_url',          '""'),                   -- your Google Maps "write a review" link
  ('daily_ai_limit',      '8'),                    -- AI requests per user per day
  ('pass_days',           '30'),                   -- days one unlock code adds
  ('welcome_days',        '0'),                    -- free days for a brand-new account (0 = must visit the shop first)
  ('referral_bonus_days', '7'),                    -- bonus days for BOTH people when a friend's code is used
  ('affiliate_tags', '{"amazon": "https://www.amazon.in/s?k={q}", "myntra": "https://www.myntra.com/{q}", "meesho": "https://www.meesho.com/search?q={q}"}'),
  ('shops', '[
     {"brand": "Shri Radha Krishna Jewellers", "address": "6 Netaji Street, Tilak Road, Dehradun", "whatsapp": "", "maps_url": ""},
     {"brand": "Neeraj Jewellers", "address": "11 Ajit Prasad Marg, Akhara Bazaar, Dehradun", "whatsapp": "", "maps_url": ""}
   ]'),
  ('festivals', '[
     {"name": "Christmas", "date": "2026-12-25"}, {"name": "New Year", "date": "2027-01-01"},
     {"name": "Lohri", "date": "2027-01-13"}, {"name": "Makar Sankranti", "date": "2027-01-14"}
   ]')
on conflict (key) do nothing;

-- ───────────────────────────── profiles: pass, referral, owner, phone ─────────────────────────────
alter table public.profiles add column if not exists phone               text;
alter table public.profiles add column if not exists active_until        timestamptz not null default now();
alter table public.profiles add column if not exists referral_code       text;
alter table public.profiles add column if not exists referred_by         uuid references auth.users (id) on delete set null;
alter table public.profiles add column if not exists activated_once      boolean not null default false;
alter table public.profiles add column if not exists is_owner            boolean not null default false;
alter table public.profiles add column if not exists ai_calls_today      int not null default 0;
alter table public.profiles add column if not exists last_ai_call_date   date not null default current_date;
alter table public.profiles add column if not exists redeem_fails        int not null default 0;
alter table public.profiles add column if not exists redeem_locked_until timestamptz;
create unique index if not exists profiles_phone_key on public.profiles (phone) where phone is not null;
create unique index if not exists profiles_referral_code_key on public.profiles (referral_code) where referral_code is not null;

-- helpers
create or replace function public.cfg_int(p_key text, p_default int) returns int
language sql stable security definer set search_path = '' as $$
  select coalesce((select (value #>> '{}')::int from public.app_config where key = p_key), p_default);
$$;

create or replace function public.is_owner() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select is_owner from public.profiles where id = (select auth.uid())), false);
$$;

create or replace function public.gen_referral_code() returns text
language plpgsql volatile security definer set search_path = '' as $$
declare c text;
begin
  loop
    -- 6 characters, no look-alikes (0/O, 1/I)
    c := (select string_agg(substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', 1 + floor(random() * 32)::int, 1), '') from generate_series(1, 6));
    exit when not exists (select 1 from public.profiles where referral_code = c);
  end loop;
  return c;
end $$;

-- The app may edit name/city/style etc., never the pass, owner flag, phone or counters.
create or replace function public.protect_profile_fields() returns trigger
language plpgsql set search_path = '' as $$
begin
  if current_user in ('authenticated', 'anon') then
    if tg_op = 'INSERT' then
      new.phone := null; new.is_owner := false; new.referred_by := null; new.activated_once := false;
      new.ai_calls_today := 0; new.last_ai_call_date := current_date; new.redeem_fails := 0; new.redeem_locked_until := null;
      new.active_until := now() + make_interval(days => public.cfg_int('welcome_days', 0));
      new.referral_code := null;
    else
      new.phone := old.phone; new.is_owner := old.is_owner; new.referred_by := old.referred_by;
      new.activated_once := old.activated_once; new.active_until := old.active_until; new.referral_code := old.referral_code;
      new.ai_calls_today := old.ai_calls_today; new.last_ai_call_date := old.last_ai_call_date;
      new.redeem_fails := old.redeem_fails; new.redeem_locked_until := old.redeem_locked_until;
    end if;
  end if;
  if new.referral_code is null then new.referral_code := public.gen_referral_code(); end if;
  return new;
end $$;
drop trigger if exists profiles_protect on public.profiles;
create trigger profiles_protect before insert or update on public.profiles
  for each row execute function public.protect_profile_fields();

-- Every new login (Google or phone+PIN) gets a profile row straight away (empty name = onboarding still to do).
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.entitlements (user_id) values (new.id) on conflict (user_id) do nothing;
  insert into public.profiles (id, phone, display_name, active_until)
  values (new.id, nullif(new.raw_user_meta_data ->> 'phone', ''),
          coalesce(nullif(new.raw_user_meta_data ->> 'display_name', ''), nullif(new.raw_user_meta_data ->> 'full_name', '')),
          now() + make_interval(days => public.cfg_int('welcome_days', 0)))
  on conflict (id) do nothing;
  return new;
end $$;

-- existing profiles get a referral code
update public.profiles set referral_code = public.gen_referral_code() where referral_code is null;

-- owner can see customers (for leads); customers still see only themselves (001 policy)
drop policy if exists profiles_select_owner on public.profiles;
create policy profiles_select_owner on public.profiles for select to authenticated using (public.is_owner());

-- wardrobe gets a jewellery category
alter table public.items drop constraint if exists items_category_check;
alter table public.items add constraint items_category_check
  check (category in ('top', 'bottom', 'outer', 'shoes', 'accessory', 'dress', 'ethnic', 'jewellery'));

-- ───────────────────────────── phone + PIN credentials (server only) ─────────────────────────────
create table if not exists public.pin_credentials (
  phone        text primary key,
  user_id      uuid not null references auth.users (id) on delete cascade,
  pin_hash     text not null,          -- PBKDF2-SHA256, base64
  salt         text not null,
  failed       int not null default 0,
  locked_until timestamptz,
  updated_at   timestamptz not null default now()
);
alter table public.pin_credentials enable row level security;  -- no policies: only the pin-auth function (service role)
revoke all on public.pin_credentials from anon, authenticated;
grant all on public.pin_credentials to service_role;

-- ───────────────────────────── unlock codes ─────────────────────────────
create table if not exists public.unlock_codes (
  id         uuid primary key default gen_random_uuid(),
  code       text not null unique check (code ~ '^[0-9]{6}$'),
  days       int not null default 30 check (days between 1 and 366),
  created_by uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  used_by    uuid references auth.users (id) on delete set null,
  used_at    timestamptz
);
alter table public.unlock_codes enable row level security;
drop policy if exists unlock_codes_owner_read on public.unlock_codes;
create policy unlock_codes_owner_read on public.unlock_codes for select to authenticated using (public.is_owner());
revoke all on public.unlock_codes from anon, authenticated;
grant select on public.unlock_codes to authenticated;
grant all on public.unlock_codes to service_role;

create or replace function public.owner_create_unlock_code(p_days int default null) returns text
language plpgsql security definer set search_path = '' as $$
declare c text;
begin
  if not public.is_owner() then raise exception 'owner only'; end if;
  loop
    c := lpad(floor(random() * 1000000)::int::text, 6, '0');
    exit when not exists (select 1 from public.unlock_codes where code = c);
  end loop;
  insert into public.unlock_codes (code, days, created_by)
  values (c, coalesce(p_days, public.cfg_int('pass_days', 30)), (select auth.uid()));
  return c;
end $$;

-- Customer redeems a 6-digit code (+ optionally a friend's referral code on their first activation).
-- 5 wrong codes lock redeeming for 1 hour (stops guessing). Returns {ok, error?, active_until, referral_applied}.
create or replace function public.redeem_unlock_code(p_code text, p_referral text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := (select auth.uid());
  p public.profiles;
  c public.unlock_codes;
  ref public.profiles;
  bonus int := public.cfg_int('referral_bonus_days', 7);
  applied boolean := false;
begin
  if uid is null then return jsonb_build_object('ok', false, 'error', 'NOT_SIGNED_IN'); end if;
  insert into public.profiles (id) values (uid) on conflict (id) do nothing;
  select * into p from public.profiles where id = uid for update;
  if p.redeem_locked_until is not null and p.redeem_locked_until > now() then
    return jsonb_build_object('ok', false, 'error', 'LOCKED', 'locked_until', p.redeem_locked_until);
  end if;

  select * into c from public.unlock_codes where code = trim(coalesce(p_code, '')) and used_by is null for update;
  if not found then
    update public.profiles
       set redeem_fails = p.redeem_fails + 1,
           redeem_locked_until = case when p.redeem_fails + 1 >= 5 then now() + interval '1 hour' end
     where id = uid;
    return jsonb_build_object('ok', false, 'error', 'INVALID_CODE');
  end if;

  update public.unlock_codes set used_by = uid, used_at = now() where id = c.id;
  p.active_until := greatest(p.active_until, now()) + make_interval(days => c.days);

  if not p.activated_once and p.referred_by is null and coalesce(trim(p_referral), '') <> '' then
    select * into ref from public.profiles where referral_code = upper(trim(p_referral)) and id <> uid for update;
    if found then
      p.active_until := p.active_until + make_interval(days => bonus);
      p.referred_by := ref.id;
      update public.profiles set active_until = greatest(active_until, now()) + make_interval(days => bonus) where id = ref.id;
      applied := true;
    end if;
  end if;

  update public.profiles
     set active_until = p.active_until, referred_by = p.referred_by, activated_once = true,
         redeem_fails = 0, redeem_locked_until = null
   where id = uid;
  return jsonb_build_object('ok', true, 'active_until', p.active_until, 'referral_applied', applied, 'days', c.days);
end $$;

-- Owner helper for "I forgot my PIN": removes the PIN so the customer can set a new one (do it with the customer present).
create or replace function public.owner_reset_pin(p_phone text) returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_owner() then raise exception 'owner only'; end if;
  delete from public.pin_credentials where phone = p_phone;
  return found;
end $$;

-- ───────────────────────────── AI quota v2 (pass + daily limit; called only by gemini-proxy) ─────────────────────────────
create or replace function public.consume_ai_call_v2(p_user uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  p public.profiles;
  lim int := public.cfg_int('daily_ai_limit', 8);
begin
  insert into public.profiles (id) values (p_user) on conflict (id) do nothing;
  select * into p from public.profiles where id = p_user for update;
  if p.last_ai_call_date is distinct from current_date then
    p.ai_calls_today := 0; p.last_ai_call_date := current_date;
  end if;
  if p.active_until <= now() and not p.is_owner then
    return jsonb_build_object('allowed', false, 'reason', 'PASS_EXPIRED', 'active_until', p.active_until);
  end if;
  if p.ai_calls_today >= lim then
    update public.profiles set ai_calls_today = p.ai_calls_today, last_ai_call_date = p.last_ai_call_date where id = p_user;
    return jsonb_build_object('allowed', false, 'reason', 'DAILY_LIMIT', 'limit', lim, 'calls_today', p.ai_calls_today);
  end if;
  update public.profiles set ai_calls_today = p.ai_calls_today + 1, last_ai_call_date = p.last_ai_call_date where id = p_user;
  return jsonb_build_object('allowed', true, 'reason', 'OK', 'limit', lim, 'calls_today', p.ai_calls_today + 1, 'active_until', p.active_until);
end $$;

create or replace function public.refund_ai_call_v2(p_user uuid) returns void
language sql security definer set search_path = '' as $$
  update public.profiles set ai_calls_today = greatest(ai_calls_today - 1, 0)
   where id = p_user and last_ai_call_date = current_date;
$$;

revoke all on function public.consume_ai_call_v2(uuid), public.refund_ai_call_v2(uuid), public.owner_reset_pin(text)
  from public, anon;
revoke all on function public.consume_ai_call_v2(uuid), public.refund_ai_call_v2(uuid) from authenticated;
grant execute on function public.consume_ai_call_v2(uuid), public.refund_ai_call_v2(uuid) to service_role;
revoke all on function public.owner_create_unlock_code(int), public.redeem_unlock_code(text, text), public.owner_reset_pin(text) from public, anon;
grant execute on function public.owner_create_unlock_code(int), public.redeem_unlock_code(text, text), public.owner_reset_pin(text) to authenticated;

-- ───────────────────────────── jewellery catalogue (public read) ─────────────────────────────
create table if not exists public.shop_jewellery (
  id             uuid primary key default gen_random_uuid(),
  title          text not null,
  category       text not null default 'set',      -- necklace, earrings, bangles, ring, maang tikka, set, other
  price_min      int check (price_min >= 0),
  price_max      int check (price_max >= 0),
  brand          text not null check (brand in ('Shri Radha Krishna Jewellers', 'Neeraj Jewellers')),
  tone           text not null default 'yellow' check (tone in ('yellow', 'rose', 'antique')),
  occasions      text[] not null default '{}',
  exchange_badge boolean not null default false,  -- "50% Retail Exchange"
  is_active      boolean not null default true,
  image_path     text not null default '',        -- path inside the public "shop" bucket
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);
alter table public.shop_jewellery enable row level security;
drop policy if exists shop_jewellery_read on public.shop_jewellery;
drop policy if exists shop_jewellery_owner_write on public.shop_jewellery;
create policy shop_jewellery_read on public.shop_jewellery for select to anon, authenticated using (is_active or public.is_owner());
create policy shop_jewellery_owner_write on public.shop_jewellery for all to authenticated using (public.is_owner()) with check (public.is_owner());

-- ───────────────────────────── 24-hour holds / leads ─────────────────────────────
create table if not exists public.shop_reservations (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null default auth.uid() references auth.users (id) on delete cascade,
  jewellery_id uuid not null references public.shop_jewellery (id) on delete cascade,
  status       text not null default 'held' check (status in ('held', 'visited', 'cancelled')),
  created_at   timestamptz not null default now(),
  expires_at   timestamptz not null default (now() + interval '24 hours')
);
create index if not exists shop_reservations_created_idx on public.shop_reservations (created_at desc);
alter table public.shop_reservations enable row level security;
drop policy if exists shop_reservations_own_insert on public.shop_reservations;
drop policy if exists shop_reservations_own_read on public.shop_reservations;
drop policy if exists shop_reservations_owner_read on public.shop_reservations;
drop policy if exists shop_reservations_owner_update on public.shop_reservations;
create policy shop_reservations_own_insert on public.shop_reservations for insert to authenticated
  with check ((select auth.uid()) = user_id and status = 'held');
create policy shop_reservations_own_read on public.shop_reservations for select to authenticated using ((select auth.uid()) = user_id);
create policy shop_reservations_owner_read on public.shop_reservations for select to authenticated using (public.is_owner());
create policy shop_reservations_owner_update on public.shop_reservations for update to authenticated using (public.is_owner()) with check (public.is_owner());

-- ───────────────────────────── curated affiliate links (public read) ─────────────────────────────
create table if not exists public.curated_affiliate_links (
  id         uuid primary key default gen_random_uuid(),
  category   text not null default '',   -- wardrobe category, e.g. ethnic, shoes, jewellery
  keyword    text not null default '',   -- optional extra match, e.g. "saree", "mojari"
  store      text not null default '',   -- Amazon / Myntra / Meesho / …
  title      text not null,
  url        text not null check (url ~* '^https://'),
  is_active  boolean not null default true,
  sort       int not null default 0
);
alter table public.curated_affiliate_links enable row level security;
drop policy if exists affiliate_read on public.curated_affiliate_links;
drop policy if exists affiliate_owner_write on public.curated_affiliate_links;
create policy affiliate_read on public.curated_affiliate_links for select to anon, authenticated using (is_active or public.is_owner());
create policy affiliate_owner_write on public.curated_affiliate_links for all to authenticated using (public.is_owner()) with check (public.is_owner());

-- app_config: everyone reads, owner writes
alter table public.app_config enable row level security;
drop policy if exists app_config_read on public.app_config;
drop policy if exists app_config_owner_write on public.app_config;
create policy app_config_read on public.app_config for select to anon, authenticated using (true);
create policy app_config_owner_write on public.app_config for all to authenticated using (public.is_owner()) with check (public.is_owner());

-- table privileges
revoke all on public.app_config, public.shop_jewellery, public.curated_affiliate_links, public.shop_reservations from anon, authenticated;
grant select on public.app_config, public.shop_jewellery, public.curated_affiliate_links to anon, authenticated;
grant insert, update, delete on public.app_config, public.shop_jewellery, public.curated_affiliate_links to authenticated;
grant select, insert, update on public.shop_reservations to authenticated;
grant all on public.app_config, public.shop_jewellery, public.curated_affiliate_links, public.shop_reservations to service_role;

-- ───────────────────────────── Storage: public "shop" bucket (catalogue photos) ─────────────────────────────
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('shop', 'shop', true, 3145728, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update set public = true, file_size_limit = 3145728, allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp'];
drop policy if exists shop_owner_insert on storage.objects;
drop policy if exists shop_owner_update on storage.objects;
drop policy if exists shop_owner_delete on storage.objects;
create policy shop_owner_insert on storage.objects for insert to authenticated with check (bucket_id = 'shop' and public.is_owner());
create policy shop_owner_update on storage.objects for update to authenticated
  using (bucket_id = 'shop' and public.is_owner()) with check (bucket_id = 'shop' and public.is_owner());
create policy shop_owner_delete on storage.objects for delete to authenticated using (bucket_id = 'shop' and public.is_owner());

-- ───────────────────────────── make YOURSELF the owner (run once, with your phone number) ─────────────────────────────
-- update public.profiles set is_owner = true where phone = '91XXXXXXXXXX';
