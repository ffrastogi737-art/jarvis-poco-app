-- Regression test for 001_init.sql. Run after 00_supabase_stubs.sql + migrations/001_init.sql.
-- Any failed ASSERT stops the run with an error (psql -v ON_ERROR_STOP=1).
\set ON_ERROR_STOP on

create function public.t_fails(q text, pat text) returns void language plpgsql as $$
begin
  begin
    execute q;
  exception when others then
    if sqlerrm !~* pat then raise exception 'expected an error like "%" but got "%" for: %', pat, sqlerrm, q; end if;
    return;
  end;
  raise exception 'expected an error for: %', q;
end $$;
create function public.t_as(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', coalesce(uid::text, ''), false);
  execute 'set role authenticated';
end $$;
grant execute on function public.t_fails(text, text), public.t_as(uuid) to public;

insert into auth.users (id, email) values
  ('11111111-1111-1111-1111-111111111111', 'a@x.com'), ('22222222-2222-2222-2222-222222222222', 'b@x.com');

do $$ begin
  -- every signup gets a 30-day trial automatically
  assert (select count(*) from public.entitlements) = 2, 'trigger must create an entitlement per user';
  assert (select count(*) from public.entitlements where plan = 'trial' and trial_ends_at between now() + interval '29 days 23 hours' and now() + interval '30 days 1 hour') = 2, '30-day trial';
end $$;

-- ───── user A: can write own rows
select public.t_as('11111111-1111-1111-1111-111111111111');
insert into public.profiles (id, display_name, gender, city, lat, lon, timezone) values ('11111111-1111-1111-1111-111111111111', 'Asha', 'women', 'Pune', 18.52, 73.85, 'Asia/Kolkata');
insert into public.items (id, user_id, name, category) values ('aaaaaaaa-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111', 'Red dress', 'dress');
insert into public.looks (user_id, item_ids, occasion) values ('11111111-1111-1111-1111-111111111111', array['aaaaaaaa-0000-0000-0000-000000000001'], 'Party');
insert into public.plans (user_id, plan_date, activity) values ('11111111-1111-1111-1111-111111111111', '2026-12-07', 'Office');
do $$ begin
  assert (select count(*) from public.items) = 1 and (select count(*) from public.looks) = 1 and (select count(*) from public.plans) = 1, 'A sees own rows';
  assert (select synced_at from public.items) is not null, 'synced_at set by trigger';
end $$;
select public.t_fails($q$insert into public.items (user_id, name, category) values ('22222222-2222-2222-2222-222222222222', 'evil', 'top')$q$, 'row-level security');
select public.t_fails($q$insert into public.looks (user_id) values ('22222222-2222-2222-2222-222222222222')$q$, 'row-level security');
select public.t_fails($q$insert into public.profiles (id) values ('22222222-2222-2222-2222-222222222222')$q$, 'row-level security');
select public.t_fails($q$update public.entitlements set plan = 'pro'$q$, 'permission denied');
select public.t_fails($q$insert into public.entitlements (user_id, plan) values (gen_random_uuid(), 'pro')$q$, 'permission denied');
select public.t_fails($q$delete from public.entitlements$q$, 'permission denied');
select public.t_fails($q$insert into public.plans (user_id, plan_date) values ('11111111-1111-1111-1111-111111111111', '2026-12-07')$q$, 'duplicate key');
select public.t_fails($q$insert into public.items (user_id, name, category) values ('11111111-1111-1111-1111-111111111111', 'x', 'hat')$q$, 'check constraint');
select public.t_fails($q$insert into public.items (user_id, name, category, formality) values ('11111111-1111-1111-1111-111111111111', 'x', 'top', 9)$q$, 'check constraint');
select public.t_fails($q$insert into public.profiles (id, gender) values (gen_random_uuid(), 'robot')$q$, 'row-level security|check constraint');
select public.t_fails($q$select public.consume_ai_call('11111111-1111-1111-1111-111111111111')$q$, 'permission denied');
select public.t_fails($q$select public.refund_ai_call('11111111-1111-1111-1111-111111111111')$q$, 'permission denied');
do $$ begin
  assert (select count(*) from public.entitlements) = 1, 'A can read only own entitlement';
  assert (select plan from public.entitlements) = 'trial', 'self-upgrade attempt had no effect';
end $$;
-- storage: own folder yes; other user's folder / bucket root no
insert into storage.objects (bucket_id, name) values ('wardrobe', '11111111-1111-1111-1111-111111111111/a.jpg');
select public.t_fails($q$insert into storage.objects (bucket_id, name) values ('wardrobe', '22222222-2222-2222-2222-222222222222/a.jpg')$q$, 'row-level security');
select public.t_fails($q$insert into storage.objects (bucket_id, name) values ('wardrobe', 'a.jpg')$q$, 'row-level security');
select public.t_fails($q$insert into storage.objects (bucket_id, name) values ('other', '11111111-1111-1111-1111-111111111111/a.jpg')$q$, 'row-level security|foreign key');
reset role;
insert into storage.objects (bucket_id, name) values ('wardrobe', '22222222-2222-2222-2222-222222222222/b.jpg');
do $$ begin
  assert (select public from storage.buckets where id = 'wardrobe') = false, 'bucket must be private';
end $$;

-- ───── user B sees and changes nothing of A's
select public.t_as('22222222-2222-2222-2222-222222222222');
do $$ begin
  assert (select count(*) from public.items) = 0 and (select count(*) from public.looks) = 0 and (select count(*) from public.plans) = 0
     and (select count(*) from public.profiles) = 0, 'B must not see A rows';
  assert (select count(*) from storage.objects) = 1, 'B sees only B files';
  update public.items set name = 'hacked';
  delete from public.items;
  delete from public.looks;
  delete from storage.objects where name like '1111%';
end $$;
reset role;
do $$ begin
  assert (select name from public.items) = 'Red dress', 'A item untouched by B';
  assert (select count(*) from public.looks) = 1, 'A look untouched by B';
  assert (select count(*) from storage.objects where name like '1111%') = 1, 'A file untouched by B';
end $$;

-- ───── AI quota (service role only)
create function public.t_q(uid uuid) returns jsonb language plpgsql as $$
declare r jsonb;
begin execute 'set role service_role'; r := public.consume_ai_call(uid); execute 'reset role'; return r; end $$;
do $$
declare u uuid := '11111111-1111-1111-1111-111111111111'; r jsonb;
begin
  r := public.t_q(u);
  assert (r->>'allowed')::boolean and (r->>'unlimited')::boolean and r->>'plan' = 'trial' and (r->>'calls_today')::int = 1, 'trial: unlimited';

  -- trial over → free plan: exactly 3 calls a day, then TRIAL_EXPIRED
  update public.entitlements set trial_ends_at = now() - interval '1 day', ai_calls_today = 0 where user_id = u;
  r := public.t_q(u); assert r->>'plan' = 'free' and (r->>'allowed')::boolean and (r->>'calls_today')::int = 1, 'free #1';
  r := public.t_q(u); assert (r->>'allowed')::boolean and (r->>'calls_today')::int = 2, 'free #2';
  r := public.t_q(u); assert (r->>'allowed')::boolean and (r->>'calls_today')::int = 3, 'free #3';
  r := public.t_q(u); assert not (r->>'allowed')::boolean and r->>'reason' = 'TRIAL_EXPIRED' and (r->>'calls_today')::int = 3, 'free #4 blocked';
  assert (select plan from public.entitlements where user_id = u) = 'free', 'plan is flipped to free once the trial has ended';

  -- a Gemini failure gives the call back
  set role service_role; perform public.refund_ai_call(u); reset role;
  r := public.t_q(u); assert (r->>'allowed')::boolean and (r->>'calls_today')::int = 3, 'refund restores one call';

  -- next day: counter resets
  update public.entitlements set last_ai_call_date = current_date - 1 where user_id = u;
  r := public.t_q(u); assert (r->>'allowed')::boolean and (r->>'calls_today')::int = 1, 'new day resets';

  -- pro: unlimited (well past 3), then expired pro falls back to free
  update public.entitlements set plan = 'pro', pro_expires_at = now() + interval '30 days', ai_calls_today = 50 where user_id = u;
  r := public.t_q(u); assert (r->>'allowed')::boolean and (r->>'unlimited')::boolean and (r->>'calls_today')::int = 51, 'pro unlimited';
  update public.entitlements set pro_expires_at = now() - interval '1 day', ai_calls_today = 0 where user_id = u;
  r := public.t_q(u); assert r->>'plan' = 'free' and (r->>'calls_today')::int = 1, 'expired pro is free';

  -- fair-use cap protects the Gemini bill even for trial/pro
  update public.entitlements set plan = 'trial', trial_ends_at = now() + interval '5 days', ai_calls_today = 300 where user_id = u;
  r := public.t_q(u); assert not (r->>'allowed')::boolean and r->>'reason' = 'FAIR_USE', 'fair use cap';

  -- a user with no entitlement row (e.g. created before the trigger) is healed with a fresh trial
  delete from public.entitlements where user_id = '22222222-2222-2222-2222-222222222222';
  r := public.t_q('22222222-2222-2222-2222-222222222222');
  assert (r->>'allowed')::boolean and r->>'plan' = 'trial', 'missing row is recreated as a trial';
end $$;

-- ───── deleting a login removes everything of theirs (what delete-account relies on)
do $$ begin
  delete from auth.users where id = '11111111-1111-1111-1111-111111111111';
  assert (select count(*) from public.items) = 0 and (select count(*) from public.looks) = 0 and (select count(*) from public.plans) = 0
     and (select count(*) from public.profiles) = 0, 'cascade removes the user data';
  assert (select count(*) from public.entitlements where user_id = '11111111-1111-1111-1111-111111111111') = 0, 'cascade removes entitlement';
end $$;

select 'SQL regression test: ALL PASSED' as result;
