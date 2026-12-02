-- Private schema v3 must already be applied. Safe to run again.
begin;

do $$
begin
  if to_regclass('gommanna.schema_versions') is null then
    raise exception 'Apply the GomManna private schema and v3 trip history migration first';
  end if;
  if not exists (select 1 from gommanna.schema_versions where version = 3) then
    raise exception 'Apply 202611220001_gommanna_trip_history.sql first';
  end if;
end $$;

alter table gommanna.photo_cleanup
  drop constraint if exists photo_cleanup_storage_key_check;
alter table gommanna.photo_cleanup
  add constraint photo_cleanup_storage_key_check
  check (storage_key ~ '^v1/[a-f0-9]{64}[.](jpg|png|heic|heif|mp4|mov)$');

insert into gommanna.schema_versions (version)
values (4)
on conflict (version) do nothing;

commit;
