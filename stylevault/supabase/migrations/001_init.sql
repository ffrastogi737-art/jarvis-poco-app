-- StyleVault — 001_init.sql
-- Run once in: Supabase Dashboard → SQL Editor → New query → paste → Run.
-- Safe to re-run (idempotent): tables use IF NOT EXISTS, policies are dropped and recreated.
--
-- Design notes
--  * Every row belongs to one user (user_id / id = auth.users.id) and is protected by Row-Level Security.
--  * `updated_at` is set by the app (last-write-wins between devices); `synced_at` is set by the server on every
--    write and is what devices use as their "give me everything new since…" cursor (immune to phone clock skew).
--  * `entitlements` can only be READ by the user. Only the server (service role / Edge Functions) can change it.

-- ───────────────────────────── profiles ─────────────────────────────
create table if not exists public.profiles (
  id             uuid primary key references auth.users (id) on delete cascade,
  display_name   text,
  gender         text check (gender in ('men', 'women', 'other')),
  city           text,
  lat            double precision check (lat between -90 and 90),
  lon            double precision check (lon between -180 and 180),
  timezone       text,
  style_identity text,
  fit_preference text,
  created_at     timestamptz not null default now()
);

-- ───────────────────────────── entitlements ─────────────────────────────
create table if not exists public.entitlements (
  user_id           uuid primary key references auth.users (id) on delete cascade,
  plan              text not null default 'trial' check (plan in ('trial', 'free', 'pro')),
  trial_ends_at     timestamptz not null default (now() + interval '30 days'),
  pro_expires_at    timestamptz,
  ai_calls_today    int not null default 0,
  last_ai_call_date date not null default current_date,
  updated_at        timestamptz not null default now()
);

-- ───────────────────────────── items ─────────────────────────────
create table if not exists public.items (
  id             uuid primary key default gen_random_uuid(),
  user_id        uuid not null references auth.users (id) on delete cascade,
  name           text not null default '',
  image_path     text not null default '',            -- relative storage path: "{user_id}/{item_id}.jpg"
  category       text not null check (category in ('top', 'bottom', 'outer', 'shoes', 'accessory', 'dress', 'ethnic')),
  sub_type       text not null default '',
  color_hex      bigint not null default 4286578816,  -- 0xFF808080 (ARGB)
  color_name     text not null default '',
  pattern        text not null default 'solid',
  formality      int  not null default 3 check (formality between 1 and 5),
  styles         text[] not null default '{}',
  occasions      text[] not null default '{}',
  seasons        text[] not null default '{}',
  sleeve         text not null default '',
  is_favourite   boolean not null default false,
  times_worn     int not null default 0,
  last_worn      timestamptz,
  is_hidden      boolean not null default false,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  synced_at      timestamptz not null default now()
);
create index if not exists items_user_synced_idx on public.items (user_id, synced_at);

-- ───────────────────────────── looks ─────────────────────────────
create table if not exists public.looks (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null references auth.users (id) on delete cascade,
  item_ids     text[] not null default '{}',          -- items.id values (as text)
  occasion     text,
  style        text,
  score        double precision,
  explanation  text,
  is_saved     boolean not null default false,
  worn_on      timestamptz,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  synced_at    timestamptz not null default now()
);
create index if not exists looks_user_synced_idx on public.looks (user_id, synced_at);

-- ───────────────────────────── plans ─────────────────────────────
create table if not exists public.plans (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null references auth.users (id) on delete cascade,
  plan_date    date not null,
  activity     text,
  item_ids     text[] not null default '{}',
  score        double precision,
  explanation  text,
  is_locked    boolean not null default false,
  updated_at   timestamptz not null default now(),
  synced_at    timestamptz not null default now(),
  unique (user_id, plan_date)
);
create index if not exists plans_user_synced_idx on public.plans (user_id, synced_at);

-- ───────────────────────────── triggers ─────────────────────────────
-- Server-side change cursor for sync.
create or replace function public.touch_synced_at() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.synced_at := now();
  return new;
end $$;

drop trigger if exists items_touch_synced on public.items;
create trigger items_touch_synced before insert or update on public.items
  for each row execute function public.touch_synced_at();
drop trigger if exists looks_touch_synced on public.looks;
create trigger looks_touch_synced before insert or update on public.looks
  for each row execute function public.touch_synced_at();
drop trigger if exists plans_touch_synced on public.plans;
create trigger plans_touch_synced before insert or update on public.plans
  for each row execute function public.touch_synced_at();

-- Every new signup automatically gets a 30-day trial.
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.entitlements (user_id) values (new.id) on conflict (user_id) do nothing;
  return new;
end $$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- Give users who signed up before this migration a trial too.
insert into public.entitlements (user_id) select id from auth.users on conflict (user_id) do nothing;

-- ───────────────────────────── AI quota (called only by the gemini-proxy Edge Function) ─────────────────────────────
-- Atomically decides whether the user may make one more AI call and counts it.
--   trial (not expired) / pro (not expired): unlimited, with a fair-use cap per day
--   everything else ("free"):                p_free_limit calls per day
create or replace function public.consume_ai_call(p_user uuid, p_free_limit int default 3, p_fair_use int default 300)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  e         public.entitlements;
  unlimited boolean;
  allowed   boolean := true;
  reason    text := 'OK';
begin
  insert into public.entitlements (user_id) values (p_user) on conflict (user_id) do nothing;
  select * into e from public.entitlements where user_id = p_user for update;

  if e.last_ai_call_date is distinct from current_date then
    e.ai_calls_today := 0;
    e.last_ai_call_date := current_date;
  end if;
  if e.plan = 'trial' and e.trial_ends_at <= now() then e.plan := 'free'; end if;
  if e.plan = 'pro' and e.pro_expires_at is not null and e.pro_expires_at <= now() then e.plan := 'free'; end if;

  unlimited := e.plan in ('trial', 'pro');
  if unlimited and e.ai_calls_today >= p_fair_use then
    allowed := false; reason := 'FAIR_USE';
  elsif not unlimited and e.ai_calls_today >= p_free_limit then
    allowed := false; reason := 'TRIAL_EXPIRED';
  end if;
  if allowed then e.ai_calls_today := e.ai_calls_today + 1; end if;

  update public.entitlements
     set plan = e.plan, ai_calls_today = e.ai_calls_today, last_ai_call_date = e.last_ai_call_date, updated_at = now()
   where user_id = p_user;

  return jsonb_build_object(
    'allowed', allowed, 'reason', reason, 'plan', e.plan, 'unlimited', unlimited,
    'calls_today', e.ai_calls_today, 'limit', case when unlimited then p_fair_use else p_free_limit end);
end $$;

-- Gives back one call when Gemini itself failed (so errors don't eat the free quota).
create or replace function public.refund_ai_call(p_user uuid) returns void
language sql security definer set search_path = '' as $$
  update public.entitlements
     set ai_calls_today = greatest(ai_calls_today - 1, 0), updated_at = now()
   where user_id = p_user and last_ai_call_date = current_date;
$$;

revoke all on function public.consume_ai_call(uuid, int, int) from public, anon, authenticated;
revoke all on function public.refund_ai_call(uuid) from public, anon, authenticated;
grant execute on function public.consume_ai_call(uuid, int, int) to service_role;
grant execute on function public.refund_ai_call(uuid) to service_role;

-- ───────────────────────────── Row-Level Security ─────────────────────────────
alter table public.profiles     enable row level security;
alter table public.entitlements enable row level security;
alter table public.items        enable row level security;
alter table public.looks        enable row level security;
alter table public.plans        enable row level security;

-- profiles: owner = row id
drop policy if exists profiles_select_own on public.profiles;
drop policy if exists profiles_insert_own on public.profiles;
drop policy if exists profiles_update_own on public.profiles;
drop policy if exists profiles_delete_own on public.profiles;
create policy profiles_select_own on public.profiles for select to authenticated using ((select auth.uid()) = id);
create policy profiles_insert_own on public.profiles for insert to authenticated with check ((select auth.uid()) = id);
create policy profiles_update_own on public.profiles for update to authenticated
  using ((select auth.uid()) = id) with check ((select auth.uid()) = id);
create policy profiles_delete_own on public.profiles for delete to authenticated using ((select auth.uid()) = id);

-- entitlements: read-only for the owner. No insert/update/delete policy exists, so every write from the app is refused.
drop policy if exists entitlements_select_own on public.entitlements;
create policy entitlements_select_own on public.entitlements for select to authenticated using ((select auth.uid()) = user_id);

-- items / looks / plans: owner can do everything with their own rows, nothing with anyone else's
drop policy if exists items_own on public.items;
create policy items_own on public.items for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
drop policy if exists looks_own on public.looks;
create policy looks_own on public.looks for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
drop policy if exists plans_own on public.plans;
create policy plans_own on public.plans for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

-- Table privileges (defence in depth on top of RLS)
revoke all on public.profiles, public.entitlements, public.items, public.looks, public.plans from anon, authenticated;
grant select, insert, update, delete on public.profiles, public.items, public.looks, public.plans to authenticated;
grant select on public.entitlements to authenticated;
grant all on public.profiles, public.entitlements, public.items, public.looks, public.plans to service_role;

-- ───────────────────────────── Storage: private "wardrobe" bucket ─────────────────────────────
-- Files live at  wardrobe/{user_id}/{item_id}.jpg  and only that user can touch them.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('wardrobe', 'wardrobe', false, 5242880, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update
  set public = false, file_size_limit = 5242880, allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp'];

drop policy if exists wardrobe_select_own on storage.objects;
drop policy if exists wardrobe_insert_own on storage.objects;
drop policy if exists wardrobe_update_own on storage.objects;
drop policy if exists wardrobe_delete_own on storage.objects;
create policy wardrobe_select_own on storage.objects for select to authenticated
  using (bucket_id = 'wardrobe' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy wardrobe_insert_own on storage.objects for insert to authenticated
  with check (bucket_id = 'wardrobe' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy wardrobe_update_own on storage.objects for update to authenticated   -- needed for "upsert" uploads
  using (bucket_id = 'wardrobe' and (storage.foldername(name))[1] = (select auth.uid())::text)
  with check (bucket_id = 'wardrobe' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy wardrobe_delete_own on storage.objects for delete to authenticated
  using (bucket_id = 'wardrobe' and (storage.foldername(name))[1] = (select auth.uid())::text);
