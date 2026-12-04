-- Regression test for 002_retail.sql (pass, referral, owner panel, holds, daily AI limit). Run after 001 + 002.
\set ON_ERROR_STOP on
create function public.t_fails(q text, pat text) returns void language plpgsql as $$
begin
  begin execute q;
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
create function public.t_q(uid uuid) returns jsonb language plpgsql as $$
declare r jsonb;
begin execute 'set role service_role'; r := public.consume_ai_call_v2(uid); execute 'reset role'; return r; end $$;
grant execute on function public.t_fails(text, text), public.t_as(uuid) to public;

-- A = customer (phone signup), B = friend, O = shop owner
insert into auth.users (id, email) values ('22222222-2222-2222-2222-222222222222', 'b@x.com'), ('99999999-9999-9999-9999-999999999999', 'o@x.com');
insert into auth.users (id, email, raw_user_meta_data) values ('11111111-1111-1111-1111-111111111111', 'a@x.com', '{"phone": "919800000001"}');
update public.profiles set is_owner = true where id = '99999999-9999-9999-9999-999999999999';

do $$ begin
  assert (select count(*) from public.profiles) = 3, 'signup creates a profile row';
  assert (select phone from public.profiles where id = '11111111-1111-1111-1111-111111111111') = '919800000001', 'phone from signup metadata';
  assert (select count(distinct referral_code) from public.profiles where referral_code ~ '^[A-Z2-9]{6}$') = 3, 'unique referral codes';
  assert (select bool_and(active_until <= now()) from public.profiles), 'no free days by default (welcome_days = 0)';
end $$;

-- ───── customer A cannot give themselves a pass, owner rights or another phone
select public.t_as('11111111-1111-1111-1111-111111111111');
update public.profiles set display_name = 'Asha', active_until = now() + interval '1 year', is_owner = true, phone = '1', ai_calls_today = -50
 where id = '11111111-1111-1111-1111-111111111111';
do $$ begin
  assert (select display_name from public.profiles) = 'Asha', 'normal fields are editable';
  assert (select active_until <= now() and not is_owner and phone = '919800000001' and ai_calls_today = 0 from public.profiles), 'protected fields unchanged';
  assert (select count(*) from public.profiles) = 1, 'customer sees only own profile';
  assert (select count(*) from public.unlock_codes) = 0, 'customer cannot list codes';
end $$;
select public.t_fails($q$select public.owner_create_unlock_code()$q$, 'owner only');
select public.t_fails($q$select public.owner_reset_pin('919800000001')$q$, 'owner only');
select public.t_fails($q$insert into public.unlock_codes (code) values ('123456')$q$, 'permission denied');
select public.t_fails($q$select * from public.pin_credentials$q$, 'permission denied');
select public.t_fails($q$select public.consume_ai_call_v2('11111111-1111-1111-1111-111111111111')$q$, 'permission denied');
select public.t_fails($q$insert into public.shop_jewellery (title, brand) values ('x', 'Neeraj Jewellers')$q$, 'row-level security');
do $$ begin
  update public.app_config set value = '999' where key = 'daily_ai_limit';
  assert public.cfg_int('daily_ai_limit', 0) = 8, 'customer cannot change config';
  assert (select count(*) from public.app_config) >= 9, 'config is readable';
end $$;
select public.t_fails($q$insert into storage.objects (bucket_id, name) values ('shop', 'x.jpg')$q$, 'row-level security');
reset role;

-- ───── expired pass blocks AI with PASS_EXPIRED
do $$ declare r jsonb; begin
  r := public.t_q('11111111-1111-1111-1111-111111111111');
  assert not (r->>'allowed')::boolean and r->>'reason' = 'PASS_EXPIRED', 'expired pass blocks AI';
  r := public.t_q('99999999-9999-9999-9999-999999999999');
  assert (r->>'allowed')::boolean, 'owner always allowed';
end $$;

-- ───── owner generates codes, adds jewellery, sees leads
select public.t_as('99999999-9999-9999-9999-999999999999');
create temp table codes as select public.owner_create_unlock_code() c union all select public.owner_create_unlock_code() union all select public.owner_create_unlock_code();
insert into public.shop_jewellery (id, title, brand, exchange_badge) values ('aaaaaaaa-0000-0000-0000-00000000000a', 'Kundan set', 'Shri Radha Krishna Jewellers', true);
insert into public.shop_jewellery (id, title, brand, is_active) values ('aaaaaaaa-0000-0000-0000-00000000000b', 'Old jhumka', 'Neeraj Jewellers', false);
insert into storage.objects (bucket_id, name) values ('shop', 'kundan.jpg');
update public.app_config set value = '"https://g.page/r/x/review"' where key = 'review_url';
do $$ begin
  assert (select count(*) from codes where c ~ '^[0-9]{6}$') = 3 and (select count(distinct c) from codes) = 3, '3 unique 6-digit codes';
  assert (select count(*) from public.unlock_codes) = 3, 'owner reads codes';
  assert (select count(*) from public.profiles) = 3, 'owner reads customers (leads)';
  assert (select count(*) from public.shop_jewellery) = 2, 'owner sees inactive items too';
end $$;
select public.t_fails($q$insert into public.shop_jewellery (title, brand) values ('x', 'Some Other Shop')$q$, 'check constraint');
reset role;
do $$ begin assert (select public from storage.buckets where id = 'shop') and not (select public from storage.buckets where id = 'wardrobe'), 'shop bucket public, wardrobe private'; end $$;

-- ───── anonymous visitors see only active jewellery + config
select set_config('request.jwt.claim.sub', '', false);
set role anon;
do $$ begin
  assert (select count(*) from public.shop_jewellery) = 1, 'anon sees active jewellery only';
  assert (select count(*) from public.app_config) >= 9, 'anon reads config';
end $$;
select public.t_fails($q$select * from public.shop_reservations$q$, 'permission denied');
select public.t_fails($q$select * from public.unlock_codes$q$, 'permission denied');
reset role;

-- ───── A redeems a code with B's referral code: 30 + 7 days for A, 7 days for B
create temp table t_ref as select referral_code rc from public.profiles where id = '22222222-2222-2222-2222-222222222222';
create temp table t_code as select c from codes order by c limit 1;
create temp table t_code2 as select c from codes order by c offset 1 limit 1;
grant select on t_ref, t_code, t_code2 to authenticated;
select public.t_as('11111111-1111-1111-1111-111111111111');
do $$ declare r jsonb; begin
  r := public.redeem_unlock_code('000000x', null);
  assert not (r->>'ok')::boolean and r->>'error' = 'INVALID_CODE', 'bad code rejected';
  r := public.redeem_unlock_code((select c from t_code), lower((select rc from t_ref)));
  assert (r->>'ok')::boolean and (r->>'referral_applied')::boolean, 'code + referral accepted: ' || r::text;
  assert (select active_until between now() + interval '36 days 23 hours' and now() + interval '37 days 1 hour' from public.profiles), '30 + 7 days';
  r := public.redeem_unlock_code((select c from t_code), null);
  assert not (r->>'ok')::boolean, 'a code works only once';
  r := public.redeem_unlock_code((select c from t_code2), (select rc from t_ref));
  assert (r->>'ok')::boolean and not (r->>'referral_applied')::boolean, 'referral bonus only on first activation';
  assert (select active_until between now() + interval '66 days 23 hours' and now() + interval '67 days 1 hour' from public.profiles), 'second code stacks 30 days';
end $$;
-- A holds a jewellery piece for 24h
insert into public.shop_reservations (jewellery_id) values ('aaaaaaaa-0000-0000-0000-00000000000a');
select public.t_fails($q$insert into public.shop_reservations (user_id, jewellery_id) values ('22222222-2222-2222-2222-222222222222', 'aaaaaaaa-0000-0000-0000-00000000000a')$q$, 'row-level security');
select public.t_fails($q$insert into public.shop_reservations (jewellery_id, status) values ('aaaaaaaa-0000-0000-0000-00000000000a', 'visited')$q$, 'row-level security');
do $$ begin
  update public.shop_reservations set status = 'visited';
  assert (select status from public.shop_reservations) = 'held', 'customer cannot mark visited';
  assert (select expires_at between now() + interval '23 hours' and now() + interval '25 hours' from public.shop_reservations), '24h hold';
end $$;
reset role;
do $$ begin
  assert (select active_until between now() + interval '6 days 23 hours' and now() + interval '7 days 1 hour' from public.profiles where id = '22222222-2222-2222-2222-222222222222'), 'friend got 7 days';
end $$;

-- ───── B: cannot see A's hold; guessing codes locks after 5 tries
select public.t_as('22222222-2222-2222-2222-222222222222');
do $$ declare r jsonb; i int; begin
  assert (select count(*) from public.shop_reservations) = 0, 'B cannot see A holds';
  for i in 1..5 loop r := public.redeem_unlock_code('99999' || i, null); end loop;
  r := public.redeem_unlock_code((select c from codes order by c offset 2 limit 1), null);
  assert r->>'error' = 'LOCKED', 'locked after 5 wrong codes';
end $$;
reset role;

-- ───── owner sees the lead, daily AI limit
select public.t_as('99999999-9999-9999-9999-999999999999');
do $$ begin
  assert (select count(*) from public.shop_reservations) = 1, 'owner sees leads';
  update public.shop_reservations set status = 'visited';
  assert (select status from public.shop_reservations) = 'visited', 'owner marks visited';
end $$;
reset role;
do $$ declare u uuid := '11111111-1111-1111-1111-111111111111'; r jsonb; i int; begin
  for i in 1..8 loop r := public.t_q(u); assert (r->>'allowed')::boolean, 'call ' || i; end loop;
  r := public.t_q(u); assert not (r->>'allowed')::boolean and r->>'reason' = 'DAILY_LIMIT', 'daily limit 8';
  set role service_role; perform public.refund_ai_call_v2(u); reset role;
  r := public.t_q(u); assert (r->>'allowed')::boolean, 'refund gives one back';
  update public.profiles set last_ai_call_date = current_date - 1 where id = u;
  r := public.t_q(u); assert (r->>'allowed')::boolean and (r->>'calls_today')::int = 1, 'new day resets';
end $$;

-- ───── wardrobe accepts jewellery; deleting a login cleans up
insert into public.items (user_id, name, category) values ('11111111-1111-1111-1111-111111111111', 'Jhumka', 'jewellery');
do $$ begin
  delete from auth.users where id = '11111111-1111-1111-1111-111111111111';
  assert (select count(*) from public.shop_reservations) = 0 and (select count(*) from public.profiles where id = '11111111-1111-1111-1111-111111111111') = 0, 'cascade';
  assert (select count(*) from public.unlock_codes where used_by is not null) = 0, 'used codes keep history without the user';
end $$;

select 'SQL retail test: ALL PASSED' as result;
