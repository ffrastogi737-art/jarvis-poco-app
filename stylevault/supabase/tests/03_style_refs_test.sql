-- Regression test for 003_style_refs.sql. Run after 001 + 002 + 003.
\set ON_ERROR_STOP on
create function public.t_as(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', coalesce(uid::text, ''), false);
  execute 'set role authenticated';
end $$;
grant execute on function public.t_as(uuid) to public;
insert into auth.users (id, email) values ('11111111-1111-1111-1111-111111111111', 'a@x.com'), ('99999999-9999-9999-9999-999999999999', 'o@x.com');
update public.profiles set is_owner = true where id = '99999999-9999-9999-9999-999999999999';

select public.t_as('99999999-9999-9999-9999-999999999999');
insert into public.style_refs (keyword, category, image_path) values ('block heels', 'footwear', 'ref/a.jpg');
reset role;

select public.t_as('11111111-1111-1111-1111-111111111111');
do $$ begin
  assert (select count(*) from public.style_refs) = 1, 'customers can read reference photos';
  begin
    insert into public.style_refs (keyword, image_path) values ('x', 'ref/b.jpg');
    assert false, 'customer must not add';
  exception when insufficient_privilege then null; end;
  delete from public.style_refs;
  assert (select count(*) from public.style_refs) = 1, 'customer cannot delete';
end $$;
reset role;
set role anon;
do $$ begin assert (select count(*) from public.style_refs) = 1, 'signed-out visitors can read too'; end $$;
reset role;
select 'SQL style_refs test: ALL PASSED' as result;
