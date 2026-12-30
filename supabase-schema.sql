-- LedgerX multi-tenant Supabase schema
create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text unique,
  created_at timestamptz not null default now()
);
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path=public as $$
begin
  insert into public.profiles(id,email) values(new.id,lower(new.email))
  on conflict(id) do update set email=excluded.email;
  return new;
end; $$;
drop trigger if exists on_auth_user_created_ledgerx on auth.users;
create trigger on_auth_user_created_ledgerx after insert or update of email on auth.users
for each row execute procedure public.handle_new_user();
insert into public.profiles(id,email) select id,lower(email) from auth.users
on conflict(id) do update set email=excluded.email;

create table if not exists public.organizations (
 id uuid primary key default gen_random_uuid(),
 name text not null check(length(trim(name)) between 1 and 120),
 invite_code text not null unique default upper(substr(encode(gen_random_bytes(9),'hex'),1,12)),
 created_by uuid not null references auth.users(id),
 created_at timestamptz not null default now()
);
create table if not exists public.organization_members (
 organization_id uuid not null references public.organizations(id) on delete cascade,
 user_id uuid not null references public.profiles(id) on delete cascade,
 role text not null check(role in ('owner','admin','accountant','staff','viewer')),
 created_at timestamptz not null default now(),
 primary key(organization_id,user_id)
);
create table if not exists public.workspace_data (
 organization_id uuid primary key references public.organizations(id) on delete cascade,
 data jsonb not null default '{}'::jsonb,
 updated_at timestamptz not null default now(),
 updated_by uuid references auth.users(id)
);
create index if not exists organization_members_user_idx on public.organization_members(user_id);

create or replace function public.is_org_member(org_id uuid)
returns boolean language sql stable security definer set search_path=public as $$
 select exists(select 1 from public.organization_members where organization_id=org_id and user_id=auth.uid());
$$;
create or replace function public.has_org_role(org_id uuid, allowed text[])
returns boolean language sql stable security definer set search_path=public as $$
 select exists(select 1 from public.organization_members where organization_id=org_id and user_id=auth.uid() and role=any(allowed));
$$;

create or replace function public.create_organization(org_name text)
returns uuid language plpgsql security definer set search_path=public as $$
declare new_id uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 if length(trim(coalesce(org_name,'')))=0 then raise exception 'Organization name required'; end if;
 insert into public.organizations(name,created_by) values(trim(org_name),auth.uid()) returning id into new_id;
 insert into public.organization_members(organization_id,user_id,role) values(new_id,auth.uid(),'owner');
 insert into public.workspace_data(organization_id,data,updated_by) values(new_id,
 jsonb_build_object('business',jsonb_build_object('name',trim(org_name),'address','','phone','','email','','gstin','','currency','INR'),
 'customers','[]'::jsonb,'products','[]'::jsonb,'invoices','[]'::jsonb,'expenses','[]'::jsonb,'payments','[]'::jsonb,'fees','[]'::jsonb),auth.uid());
 return new_id;
end; $$;

create or replace function public.join_organization(p_invite_code text)
returns uuid language plpgsql security definer set search_path=public as $$
declare found_org uuid;
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 select id into found_org from public.organizations where invite_code=upper(trim(p_invite_code));
 if found_org is null then raise exception 'Invalid invite code'; end if;
 insert into public.organization_members(organization_id,user_id,role) values(found_org,auth.uid(),'staff')
 on conflict(organization_id,user_id) do nothing;
 return found_org;
end; $$;

create or replace function public.add_member_by_email(target_org uuid, member_email text, member_role text)
returns void language plpgsql security definer set search_path=public as $$
declare target_user uuid;
begin
 if member_role not in ('admin','accountant','staff','viewer') then raise exception 'Invalid role'; end if;
 if not public.has_org_role(target_org,array['owner','admin']) then raise exception 'Owner/admin permission required'; end if;
 select id into target_user from public.profiles where email=lower(trim(member_email));
 if target_user is null then raise exception 'User not registered'; end if;
 insert into public.organization_members(organization_id,user_id,role) values(target_org,target_user,member_role)
 on conflict(organization_id,user_id) do update set role=excluded.role;
end; $$;

alter table public.profiles enable row level security;
alter table public.organizations enable row level security;
alter table public.organization_members enable row level security;
alter table public.workspace_data enable row level security;

drop policy if exists "profiles self or shared org" on public.profiles;
create policy "profiles self or shared org" on public.profiles for select using (
 id=auth.uid() or exists(select 1 from public.organization_members a join public.organization_members b
 on a.organization_id=b.organization_id where a.user_id=auth.uid() and b.user_id=profiles.id)
);
drop policy if exists "members read organizations" on public.organizations;
create policy "members read organizations" on public.organizations for select using (public.is_org_member(id));
drop policy if exists "admins update organizations" on public.organizations;
create policy "admins update organizations" on public.organizations for update
using(public.has_org_role(id,array['owner','admin'])) with check(public.has_org_role(id,array['owner','admin']));
drop policy if exists "members read memberships" on public.organization_members;
create policy "members read memberships" on public.organization_members for select using(public.is_org_member(organization_id));
drop policy if exists "admins manage memberships" on public.organization_members;
create policy "admins manage memberships" on public.organization_members for all
using(public.has_org_role(organization_id,array['owner','admin']))
with check(public.has_org_role(organization_id,array['owner','admin']));
drop policy if exists "members read workspace" on public.workspace_data;
create policy "members read workspace" on public.workspace_data for select using(public.is_org_member(organization_id));
drop policy if exists "editors insert workspace" on public.workspace_data;
create policy "editors insert workspace" on public.workspace_data for insert
with check(public.has_org_role(organization_id,array['owner','admin','accountant','staff']));
drop policy if exists "editors update workspace" on public.workspace_data;
create policy "editors update workspace" on public.workspace_data for update
using(public.has_org_role(organization_id,array['owner','admin','accountant','staff']))
with check(public.has_org_role(organization_id,array['owner','admin','accountant','staff']));
drop policy if exists "admins delete workspace" on public.workspace_data;
create policy "admins delete workspace" on public.workspace_data for delete using(public.has_org_role(organization_id,array['owner','admin']));

grant usage on schema public to authenticated;
grant select on public.profiles,public.organizations,public.organization_members,public.workspace_data to authenticated;
grant update on public.organizations to authenticated;
grant insert,update,delete on public.organization_members,public.workspace_data to authenticated;
grant execute on function public.create_organization(text),public.join_organization(text),public.add_member_by_email(uuid,text,text) to authenticated;
grant execute on function public.is_org_member(uuid),public.has_org_role(uuid,text[]) to authenticated;

do $$ begin alter publication supabase_realtime add table public.workspace_data;
exception when duplicate_object then null; when undefined_object then null; end $$;
