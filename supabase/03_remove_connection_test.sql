-- Run after the test. Deletes only the synthetic connectivity-test objects.
begin;
drop function if exists public.integrity_bump_probe(text);
drop table if exists public.integrity_connection_probe;
notify pgrst, 'reload schema';
commit;
-- Removing the table automatically removes its publication membership.
