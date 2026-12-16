-- DRAFT ONLY: Customer Addresses
-- Do not execute against Supabase before DBA review and staging tests.
-- Preflight, Migration, and Post-install Verification are separate sections.

-- ============================================================================
-- PREFLIGHT (read-only; review separately before migration)
-- ============================================================================

-- Report existing routines with a target name, including their exact signature.
select
  n.nspname as schema_name,
  p.proname as function_name,
  pg_catalog.pg_get_function_identity_arguments(p.oid) as identity_arguments
from pg_catalog.pg_proc p
join pg_catalog.pg_namespace n on n.oid = p.pronamespace
where
  (n.nspname = 'public' and p.proname in (
    'create_customer_address',
    'set_default_address',
    'delete_customer_address',
    'addresses_set_updated_at'
  ))
  or (n.nspname = 'address_private'
      and p.proname = 'current_auth_uid')
order by n.nspname, p.proname;

do $$
declare
  v_profile_id_attnum smallint;
  v_auth_id_attnum smallint;
  v_profile_id_type text;
  v_auth_id_type text;
begin
  if pg_catalog.current_setting('server_version_num')::integer < 150000 then
    raise exception 'Preflight failed: this draft requires PostgreSQL 15 or later';
  end if;

  if current_user <> 'postgres' then
    raise exception
      'Preflight failed: expected migration current_user postgres; found %',
      current_user;
  end if;

  if not exists (
    select 1
    from pg_catalog.pg_roles r
    where r.rolname = current_user
      and (r.rolsuper or r.rolcreaterole)
  ) then
    raise exception
      'Preflight failed: current_user % must be superuser or have CREATEROLE for the temporary owner handoff',
      current_user;
  end if;

  if not pg_catalog.has_schema_privilege('postgres', 'auth', 'USAGE')
     or not pg_catalog.has_function_privilege(
       'postgres', 'auth.uid()', 'EXECUTE'
     ) then
    raise exception
      'Preflight failed: postgres cannot access auth.uid() for the private UID helper';
  end if;

  if pg_catalog.to_regclass('public.profiles') is null
     or pg_catalog.to_regclass('auth.users') is null then
    raise exception 'Preflight failed: public.profiles or auth.users is missing';
  end if;

  select a.attnum, pg_catalog.format_type(a.atttypid, a.atttypmod)
    into v_profile_id_attnum, v_profile_id_type
  from pg_catalog.pg_attribute a
  where a.attrelid = pg_catalog.to_regclass('public.profiles')
    and a.attname = 'id'
    and a.attnum > 0
    and not a.attisdropped;

  if v_profile_id_type is distinct from 'uuid' then
    raise exception
      'Preflight failed: profiles.id must be uuid; found %',
      v_profile_id_type;
  end if;

  if not exists (
    select 1
    from pg_catalog.pg_attribute a
    where a.attrelid = pg_catalog.to_regclass('public.profiles')
      and a.attname = 'id'
      and a.attnum = v_profile_id_attnum
      and a.attnotnull
      and not a.attisdropped
  ) then
    raise exception 'Preflight failed: profiles.id must be NOT NULL';
  end if;

  -- Exactly one key column, id. indnkeyatts excludes INCLUDE columns.
  -- indpred IS NULL excludes partial indexes.
  if not exists (
    select 1
    from pg_catalog.pg_index i
    where i.indrelid = pg_catalog.to_regclass('public.profiles')
      and i.indisunique
      and i.indisvalid
      and i.indislive
      and i.indpred is null
      and i.indnkeyatts = 1
      and i.indkey[0] = v_profile_id_attnum
  ) then
    raise exception
      'Preflight failed: profiles.id must be the only key column of a valid, non-partial UNIQUE/PRIMARY KEY index';
  end if;

  select a.attnum, pg_catalog.format_type(a.atttypid, a.atttypmod)
    into v_auth_id_attnum, v_auth_id_type
  from pg_catalog.pg_attribute a
  where a.attrelid = pg_catalog.to_regclass('auth.users')
    and a.attname = 'id'
    and a.attnum > 0
    and not a.attisdropped;

  if v_auth_id_type is distinct from 'uuid' then
    raise exception
      'Preflight failed: auth.users.id must be uuid; found %',
      v_auth_id_type;
  end if;

  if not exists (
    select 1
    from pg_catalog.pg_constraint c
    where c.contype = 'f'
      and c.conrelid = pg_catalog.to_regclass('public.profiles')
      and c.confrelid = pg_catalog.to_regclass('auth.users')
      and c.conkey = array[v_profile_id_attnum]::smallint[]
      and c.confkey = array[v_auth_id_attnum]::smallint[]
      and c.convalidated
  ) then
    raise exception
      'Preflight failed: no validated FK profiles.id -> auth.users.id';
  end if;

  if pg_catalog.to_regclass('public.addresses') is not null
     or pg_catalog.to_regnamespace('address_private') is not null
     or exists (select 1 from pg_catalog.pg_roles
                where rolname = 'address_rpc_owner') then
    raise exception
      'Preflight failed: addresses, address_private, or address_rpc_owner already exists; inspect first';
  end if;

  if exists (
    select 1
    from pg_catalog.pg_class c
    join pg_catalog.pg_namespace n on n.oid = c.relnamespace
    where c.relname in (
      'addresses_user_id_idx',
      'addresses_one_default_per_user_idx'
    )
      and n.nspname not in ('pg_catalog', 'information_schema')
  ) then
    raise exception 'Preflight failed: an index/relation target name already exists';
  end if;

  if exists (
    select 1
    from pg_catalog.pg_proc p
    join pg_catalog.pg_namespace n on n.oid = p.pronamespace
    where
      (n.nspname = 'public' and p.proname in (
        'create_customer_address',
        'set_default_address',
        'delete_customer_address',
        'addresses_set_updated_at'
      ))
      or (n.nspname = 'address_private'
          and p.proname = 'current_auth_uid')
  ) then
    raise exception
      'Preflight failed: a target function name/signature already exists; inspect the signature query above';
  end if;
end;
$$;

-- ============================================================================
-- MIGRATION DRAFT (not executed by this review)
-- ============================================================================

begin;

create role address_rpc_owner
  nologin nosuperuser nocreatedb nocreaterole noinherit noreplication nobypassrls;

create schema address_private authorization postgres;
revoke all on schema address_private from public, anon, authenticated;
grant usage on schema address_private to address_rpc_owner;

-- This postgres-owned SECURITY DEFINER helper returns only auth.uid().
-- The custom owner does not require USAGE on Supabase's auth schema.
create function address_private.current_auth_uid()
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select auth.uid()
$$;

revoke all on function address_private.current_auth_uid()
  from public, anon, authenticated;
grant execute on function address_private.current_auth_uid()
  to address_rpc_owner;

create table public.addresses (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,

  label text not null check (char_length(btrim(label)) between 1 and 50),
  recipient_name text not null
    check (char_length(btrim(recipient_name)) between 1 and 150),
  phone text not null check (char_length(btrim(phone)) between 1 and 30),

  address_line text not null
    check (char_length(btrim(address_line)) between 1 and 300),
  subdistrict text not null
    check (char_length(btrim(subdistrict)) between 1 and 150),
  district text not null
    check (char_length(btrim(district)) between 1 and 150),
  province text not null
    check (char_length(btrim(province)) between 1 and 150),
  postal_code text not null check (postal_code ~ '^[0-9]{5}$'),
  additional_details text
    check (additional_details is null
           or char_length(additional_details) <= 500),

  is_default boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index addresses_user_id_idx on public.addresses(user_id);
create unique index addresses_one_default_per_user_idx
  on public.addresses(user_id) where is_default;

alter table public.addresses enable row level security;

create policy "Users can read their own addresses"
on public.addresses for select to authenticated
using ((select auth.uid()) = user_id);

create policy "Users can update their own addresses"
on public.addresses for update to authenticated
using ((select auth.uid()) = user_id)
with check ((select auth.uid()) = user_id);

create policy "Address RPC owner can read caller addresses"
on public.addresses for select to address_rpc_owner
using ((select address_private.current_auth_uid()) = user_id);

create policy "Address RPC owner can insert caller addresses"
on public.addresses for insert to address_rpc_owner
with check ((select address_private.current_auth_uid()) = user_id);

create policy "Address RPC owner can update caller addresses"
on public.addresses for update to address_rpc_owner
using ((select address_private.current_auth_uid()) = user_id)
with check ((select address_private.current_auth_uid()) = user_id);

create policy "Address RPC owner can delete caller addresses"
on public.addresses for delete to address_rpc_owner
using ((select address_private.current_auth_uid()) = user_id);

revoke all on public.addresses from public, anon, authenticated;
grant select on public.addresses to authenticated;
grant update (
  label, recipient_name, phone, address_line, subdistrict,
  district, province, postal_code, additional_details
) on public.addresses to authenticated;

grant usage on schema public to address_rpc_owner;
grant select, insert, update, delete on public.addresses to address_rpc_owner;

create function public.addresses_set_updated_at()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  new.updated_at := pg_catalog.now();
  return new;
end;
$$;

create trigger addresses_set_updated_at
before update on public.addresses
for each row execute function public.addresses_set_updated_at();

create function public.create_customer_address(
  p_label text,
  p_recipient_name text,
  p_phone text,
  p_address_line text,
  p_subdistrict text,
  p_district text,
  p_province text,
  p_postal_code text,
  p_additional_details text default null
)
returns public.addresses
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := address_private.current_auth_uid();
  v_has_address boolean;
  v_address public.addresses%rowtype;
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(v_user_id::text, 0)
  );

  select exists (
    select 1 from public.addresses a where a.user_id = v_user_id
  ) into v_has_address;

  insert into public.addresses (
    user_id, label, recipient_name, phone, address_line,
    subdistrict, district, province, postal_code,
    additional_details, is_default
  )
  values (
    v_user_id, p_label, p_recipient_name, p_phone, p_address_line,
    p_subdistrict, p_district, p_province, p_postal_code,
    p_additional_details, not v_has_address
  )
  returning * into v_address;

  return v_address;
end;
$$;

create function public.set_default_address(p_address_id uuid)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := address_private.current_auth_uid();
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(v_user_id::text, 0)
  );

  update public.addresses a
  set is_default = false
  where a.user_id = v_user_id and a.is_default;

  update public.addresses a
  set is_default = true
  where a.id = p_address_id and a.user_id = v_user_id;

  if not found then
    raise exception 'Address not found or not owned by current user';
  end if;
end;
$$;

create function public.delete_customer_address(p_address_id uuid)
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := address_private.current_auth_uid();
  v_was_default boolean;
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(v_user_id::text, 0)
  );

  delete from public.addresses a
  where a.id = p_address_id and a.user_id = v_user_id
  returning a.is_default into v_was_default;

  if not found then
    raise exception 'Address not found or not owned by current user';
  end if;

  if v_was_default then
    update public.addresses a
    set is_default = true
    where a.id = (
      select remaining.id
      from public.addresses remaining
      where remaining.user_id = v_user_id
      order by remaining.created_at, remaining.id
      limit 1
    );
  end if;
end;
$$;

-- Trigger functions are callable only by triggers; do not grant EXECUTE
-- directly to authenticated or anon.
revoke all on function public.addresses_set_updated_at()
  from public, anon, authenticated;

-- PG16+ can grant SET without inheriting privileges. PG15 uses legacy GRANT
-- membership syntax temporarily; the membership is revoked below.
grant create on schema public to address_rpc_owner;

do $$
begin
  if pg_catalog.current_setting('server_version_num')::integer >= 160000 then
    execute
      'grant address_rpc_owner to postgres with set true, inherit false';
  else
    execute 'grant address_rpc_owner to postgres';
  end if;
end;
$$;

alter function public.create_customer_address(
  text, text, text, text, text, text, text, text, text
) owner to address_rpc_owner;
alter function public.set_default_address(uuid) owner to address_rpc_owner;
alter function public.delete_customer_address(uuid) owner to address_rpc_owner;

revoke address_rpc_owner from postgres;
revoke create on schema public from address_rpc_owner;

revoke all on function public.create_customer_address(
  text, text, text, text, text, text, text, text, text
) from public, anon, authenticated;
revoke all on function public.set_default_address(uuid)
  from public, anon, authenticated;
revoke all on function public.delete_customer_address(uuid)
  from public, anon, authenticated;

grant execute on function public.create_customer_address(
  text, text, text, text, text, text, text, text, text
) to authenticated;
grant execute on function public.set_default_address(uuid)
  to authenticated;
grant execute on function public.delete_customer_address(uuid)
  to authenticated;

commit;

-- ============================================================================
-- POST-INSTALL VERIFICATION (read-only; run separately on staging)
-- ============================================================================

-- Owner, security mode, volatility, and pinned function settings.
select
  n.nspname,
  p.proname,
  pg_catalog.pg_get_function_identity_arguments(p.oid) as arguments,
  owner_role.rolname as owner,
  owner_role.rolcanlogin,
  owner_role.rolsuper,
  owner_role.rolbypassrls,
  p.prosecdef as security_definer,
  p.provolatile as volatility,
  p.proconfig as function_settings
from pg_catalog.pg_proc p
join pg_catalog.pg_namespace n on n.oid = p.pronamespace
join pg_catalog.pg_roles owner_role on owner_role.oid = p.proowner
where
  (n.nspname = 'public' and p.proname in (
    'create_customer_address',
    'set_default_address',
    'delete_customer_address',
    'addresses_set_updated_at'
  ))
  or (n.nspname = 'address_private'
      and p.proname = 'current_auth_uid')
order by n.nspname, p.proname;

-- Expected all *_owner_ok and rls_enabled values to be true.
select
  (select r.rolname = 'address_rpc_owner'
   from pg_catalog.pg_proc p
   join pg_catalog.pg_roles r on r.oid = p.proowner
   where p.oid = pg_catalog.to_regprocedure(
     'public.create_customer_address(text,text,text,text,text,text,text,text,text)'
   )) as create_rpc_owner_ok,
  (select r.rolname = 'address_rpc_owner'
   from pg_catalog.pg_proc p
   join pg_catalog.pg_roles r on r.oid = p.proowner
   where p.oid = pg_catalog.to_regprocedure('public.set_default_address(uuid)')
  ) as set_default_owner_ok,
  (select r.rolname = 'address_rpc_owner'
   from pg_catalog.pg_proc p
   join pg_catalog.pg_roles r on r.oid = p.proowner
   where p.oid = pg_catalog.to_regprocedure('public.delete_customer_address(uuid)')
  ) as delete_rpc_owner_ok,
  (select pg_catalog.pg_get_userbyid(c.relowner) <> 'address_rpc_owner'
   from pg_catalog.pg_class c
   where c.oid = pg_catalog.to_regclass('public.addresses')
  ) as rpc_role_does_not_own_table,
  (select c.relrowsecurity
   from pg_catalog.pg_class c
   where c.oid = pg_catalog.to_regclass('public.addresses')
  ) as rls_enabled;

-- Expected: anon/authenticated lack schema USAGE and helper EXECUTE;
-- address_rpc_owner can use the helper.
select
  pg_catalog.has_schema_privilege('anon', 'address_private', 'USAGE')
    as anon_has_private_schema_usage,
  pg_catalog.has_schema_privilege('authenticated', 'address_private', 'USAGE')
    as authenticated_has_private_schema_usage,
  pg_catalog.has_function_privilege(
    'anon', 'address_private.current_auth_uid()', 'EXECUTE'
  ) as anon_can_execute_helper,
  pg_catalog.has_function_privilege(
    'authenticated', 'address_private.current_auth_uid()', 'EXECUTE'
  ) as authenticated_can_execute_helper,
  pg_catalog.has_function_privilege(
    'address_rpc_owner', 'address_private.current_auth_uid()', 'EXECUTE'
  ) as rpc_owner_can_execute_helper;

-- Effective grants. Expected:
-- authenticated: SELECT + allowed detail-column UPDATE only.
-- address_rpc_owner: SELECT/INSERT/UPDATE/DELETE, constrained by its RLS policy.
select
  pg_catalog.has_table_privilege('authenticated', 'public.addresses', 'SELECT')
    as authenticated_can_select,
  pg_catalog.has_table_privilege('authenticated', 'public.addresses', 'INSERT')
    as authenticated_can_insert,
  pg_catalog.has_table_privilege('authenticated', 'public.addresses', 'DELETE')
    as authenticated_can_delete,
  pg_catalog.has_column_privilege(
    'authenticated', 'public.addresses', 'label', 'UPDATE'
  ) as authenticated_can_update_label,
  pg_catalog.has_column_privilege(
    'authenticated', 'public.addresses', 'is_default', 'UPDATE'
  ) as authenticated_can_update_default,
  pg_catalog.has_column_privilege(
    'authenticated', 'public.addresses', 'user_id', 'UPDATE'
  ) as authenticated_can_update_user_id,
  pg_catalog.has_table_privilege('address_rpc_owner', 'public.addresses', 'SELECT')
    as rpc_owner_can_select,
  pg_catalog.has_table_privilege('address_rpc_owner', 'public.addresses', 'INSERT')
    as rpc_owner_can_insert,
  pg_catalog.has_table_privilege('address_rpc_owner', 'public.addresses', 'UPDATE')
    as rpc_owner_can_update,
  pg_catalog.has_table_privilege('address_rpc_owner', 'public.addresses', 'DELETE')
    as rpc_owner_can_delete;

-- Expected false: app roles are not members of the elevated RPC-owner role.
select
  r.rolcanlogin,
  r.rolsuper,
  r.rolbypassrls,
  r.rolinherit,
  pg_catalog.pg_has_role(r.oid, 'postgres', 'member')
    as rpc_owner_is_member_of_postgres,
  pg_catalog.pg_has_role(r.oid, 'service_role', 'member')
    as rpc_owner_is_member_of_service_role,
  pg_catalog.pg_has_role(r.oid, 'authenticated', 'member')
    as rpc_owner_is_member_of_authenticated,
  pg_catalog.pg_has_role('authenticated', r.oid, 'member')
    as authenticated_is_rpc_owner_member,
  pg_catalog.pg_has_role('anon', r.oid, 'member')
    as anon_is_rpc_owner_member,
  pg_catalog.pg_has_role('service_role', r.oid, 'member')
    as service_role_is_rpc_owner_member,
  pg_catalog.pg_has_role('postgres', r.oid, 'set')
    as postgres_can_still_set_rpc_owner
from pg_catalog.pg_roles r
where r.rolname = 'address_rpc_owner';

-- Review command, roles, row predicates, and WITH CHECK predicates.
-- Inspect RPC bodies; confirm create derives user_id from current_auth_uid
-- and set/delete filter by both the requested id and that current user id.
select
  p.proname,
  pg_catalog.pg_get_functiondef(p.oid) as function_definition
from pg_catalog.pg_proc p
join pg_catalog.pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and p.proname in (
    'create_customer_address',
    'set_default_address',
    'delete_customer_address'
  )
order by p.proname;

select
  schemaname, tablename, policyname, permissive, roles, cmd, qual, with_check
from pg_catalog.pg_policies
where schemaname = 'public' and tablename = 'addresses'
order by policyname;

-- Confirm the timestamp trigger exists, is enabled, and uses an invoker function.
select
  t.tgname,
  t.tgenabled,
  p.proname as trigger_function,
  p.prosecdef as trigger_function_is_security_definer,
  pg_catalog.pg_get_userbyid(p.proowner) as trigger_function_owner
from pg_catalog.pg_trigger t
join pg_catalog.pg_class c on c.oid = t.tgrelid
join pg_catalog.pg_namespace n on n.oid = c.relnamespace
join pg_catalog.pg_proc p on p.oid = t.tgfoid
where n.nspname = 'public'
  and c.relname = 'addresses'
  and t.tgname = 'addresses_set_updated_at'
  and not t.tgisinternal;

-- Staging behavior check (manual, using a real authenticated session):
-- UPDATE only an allowed column on an address owned by that user, request
-- RETURNING updated_at, and verify it advances. Roll back or restore the
-- test value. Do not perform this check as postgres/service_role because
-- that would not validate the authenticated Table API path.

-- Inspect predicates in the installed RPCs. Confirm create derives user_id
-- from current_auth_uid and set/delete filter by both id and that UID.
select
  p.proname,
  pg_catalog.pg_get_functiondef(p.oid) as function_definition
from pg_catalog.pg_proc p
join pg_catalog.pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and p.proname in (
    'create_customer_address',
    'set_default_address',
    'delete_customer_address'
  )
order by p.proname;

-- Expected: authenticated can call RPCs; anon cannot.
select
  pg_catalog.has_function_privilege(
    'authenticated',
    'public.create_customer_address(text,text,text,text,text,text,text,text,text)',
    'EXECUTE'
  ) as authenticated_can_create_rpc,
  pg_catalog.has_function_privilege(
    'anon',
    'public.create_customer_address(text,text,text,text,text,text,text,text,text)',
    'EXECUTE'
  ) as anon_can_create_rpc,
  pg_catalog.has_function_privilege(
    'authenticated', 'public.set_default_address(uuid)', 'EXECUTE'
  ) as authenticated_can_set_default_rpc,
  pg_catalog.has_function_privilege(
    'anon', 'public.set_default_address(uuid)', 'EXECUTE'
  ) as anon_can_set_default_rpc,
  pg_catalog.has_function_privilege(
    'authenticated', 'public.delete_customer_address(uuid)', 'EXECUTE'
  ) as authenticated_can_delete_rpc,
  pg_catalog.has_function_privilege(
    'anon', 'public.delete_customer_address(uuid)', 'EXECUTE'
  ) as anon_can_delete_rpc;

-- Temporary ownership-transfer privileges must be gone after installation.
select
  pg_catalog.pg_has_role('postgres', 'address_rpc_owner', 'set')
    as postgres_can_still_set_rpc_owner,
  pg_catalog.has_schema_privilege('address_rpc_owner', 'public', 'CREATE')
    as rpc_owner_still_has_public_create;
