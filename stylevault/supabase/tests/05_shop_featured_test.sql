-- Regression test for 006_shop_featured.sql. Run after 001 + 002 + 005 + 006.
\set ON_ERROR_STOP on
insert into public.shop_jewellery (title, brand) values ('Plain chain', 'Neeraj Jewellers');
insert into public.shop_jewellery (title, brand, is_featured, for_gender) values ('Kundan set', 'Shri Radha Krishna Jewellers', true, 'women');
do $$ begin
  assert (select not is_featured from public.shop_jewellery where title = 'Plain chain'), 'pieces are not featured by default';
  assert (select count(*) from public.shop_jewellery where is_featured) = 1, 'the owner can feature a piece';
end $$;
select 'SQL shop featured test: ALL PASSED' as result;
