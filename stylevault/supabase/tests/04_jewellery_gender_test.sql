-- Regression test for 005_jewellery_gender.sql. Run after 001 + 002 + 005.
\set ON_ERROR_STOP on
insert into public.shop_jewellery (title, brand) values ('Plain chain', 'Neeraj Jewellers');
insert into public.shop_jewellery (title, brand, for_gender) values ('Gold kada', 'Neeraj Jewellers', 'men');
do $$ begin
  assert (select for_gender from public.shop_jewellery where title = 'Plain chain') = 'all', 'existing and new pieces default to everyone';
  assert (select count(*) from public.shop_jewellery where for_gender = 'men') = 1, 'a piece can be for men';
  begin
    insert into public.shop_jewellery (title, brand, for_gender) values ('x', 'Neeraj Jewellers', 'kids');
    assert false, 'kids must be refused';
  exception when check_violation then null; end;
end $$;
select 'SQL jewellery gender test: ALL PASSED' as result;
