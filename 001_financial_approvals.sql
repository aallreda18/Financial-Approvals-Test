create extension if not exists pgcrypto;

create type public.user_role as enum ('student','supervisor','admin');
create type public.supervisor_state as enum ('Awaiting approval','Approved','Denied','Requires edits');
create type public.admin_state as enum ('In progress','Problem','Reconciled');

create table public.profiles (
  id uuid primary key references auth.users(id) on delete restrict,
  name text not null,
  team text not null check (team in ('Administration','Communications','Evaluation','Leadership Community','Leader Development','Leadership Experiences')),
  role public.user_role not null default 'student',
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.financial_requests (
  id uuid primary key default gen_random_uuid(),
  requester_id uuid not null references public.profiles(id) on delete restrict,
  requester_name text not null,
  team text not null,
  vendor text not null,
  description text not null,
  quantity integer not null check(quantity > 0),
  expense_item text not null,
  justification text not null,
  event_name text not null,
  expected_participants integer check(expected_participants is null or expected_participants > 0),
  event_date date not null,
  estimated_cost numeric(12,2) not null check(estimated_cost > 0),
  class_code text not null,
  recipient_names text[] not null default '{}',
  supervisor_status public.supervisor_state not null default 'Awaiting approval',
  receipt_status text not null default 'Not received' check(receipt_status in ('Received','Not received')),
  admin_status public.admin_state not null default 'In progress',
  checked_out_by text,
  card text,
  final_total_cost numeric(12,2) check(final_total_cost is null or final_total_cost >= 0),
  purchase_date date,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.request_history (
  id uuid primary key default gen_random_uuid(), request_id uuid not null references public.financial_requests(id) on delete cascade,
  actor_id uuid references public.profiles(id) on delete set null, action text not null, details jsonb not null default '{}', created_at timestamptz not null default now()
);
create table public.receipts (
  id uuid primary key default gen_random_uuid(), request_id uuid not null references public.financial_requests(id) on delete cascade,
  uploaded_by uuid not null references public.profiles(id) on delete restrict, object_path text not null unique,
  original_name text not null, content_type text, byte_size bigint, amount numeric(12,2), uploaded_at timestamptz not null default now()
);
create table public.request_notes (
  id uuid primary key default gen_random_uuid(), request_id uuid not null references public.financial_requests(id) on delete cascade,
  author_id uuid not null references public.profiles(id) on delete restrict, body text not null, created_at timestamptz not null default now()
);
create table public.notifications (
  id uuid primary key default gen_random_uuid(), user_id uuid not null references public.profiles(id) on delete cascade,
  request_id uuid references public.financial_requests(id) on delete cascade, title text not null, body text not null,
  read_at timestamptz, created_at timestamptz not null default now()
);
create table public.form_options (
  id uuid primary key default gen_random_uuid(), kind text not null check(kind in ('expense_item','class_code','card')),
  team text, value text not null, active boolean not null default true, sort_order integer not null default 0,
  unique(kind,team,value)
);

create or replace function public.is_admin() returns boolean language sql stable security definer set search_path=public as $$
 select exists(select 1 from profiles p where p.id=auth.uid() and p.active and (p.role='admin' or p.team='Administration'));
$$;
create or replace function public.is_team_supervisor(target_team text) returns boolean language sql stable security definer set search_path=public as $$
 select exists(select 1 from profiles p where p.id=auth.uid() and p.active and p.team=target_team and p.role in ('supervisor','admin'));
$$;
create or replace function public.can_view_request(target uuid) returns boolean language sql stable security definer set search_path=public as $$
 select public.is_admin() or exists(select 1 from financial_requests r join profiles p on p.id=auth.uid() and p.active where r.id=target and (r.requester_id=p.id or (r.team=p.team and p.role='supervisor')));
$$;

create or replace function public.handle_new_user() returns trigger language plpgsql security definer set search_path=public as $$
begin
 if new.email not ilike '%@byu.edu' then raise exception 'A @byu.edu email address is required'; end if;
 insert into public.profiles(id,name,team,role) values(new.id,coalesce(new.raw_user_meta_data->>'name',split_part(new.email,'@',1)),coalesce(new.raw_user_meta_data->>'team','Administration'),'student') on conflict(id) do nothing;
 return new;
end; $$;
create trigger on_auth_user_created after insert on auth.users for each row execute procedure public.handle_new_user();

create or replace function public.notify_request_changes() returns trigger language plpgsql security definer set search_path=public as $$
declare target_user uuid; notif_title text; notif_body text;
begin
 if TG_OP='INSERT' then
   for target_user in select id from profiles where active and team=new.team and role in ('supervisor','admin') loop
    insert into notifications(user_id,request_id,title,body) values(target_user,new.id,'Approval needed',new.requester_name||' submitted a request for '||new.vendor||'.');
   end loop;
 elsif new.supervisor_status is distinct from old.supervisor_status then
   insert into notifications(user_id,request_id,title,body) values(new.requester_id,new.id,'Request status updated','Your request for '||new.vendor||' is now '||new.supervisor_status||'.');
 elsif new.admin_status is distinct from old.admin_status then
   insert into notifications(user_id,request_id,title,body) values(new.requester_id,new.id,'Admin status updated','Your request for '||new.vendor||' is now '||new.admin_status||'.');
 end if;
 return new;
end; $$;
create trigger financial_request_notifications after insert or update on financial_requests for each row execute procedure public.notify_request_changes();

alter table profiles enable row level security;
alter table financial_requests enable row level security;
alter table request_history enable row level security;
alter table receipts enable row level security;
alter table request_notes enable row level security;
alter table notifications enable row level security;
alter table form_options enable row level security;
create policy "profile self or admin read" on profiles for select to authenticated using(id=auth.uid() or is_admin());
create policy "profile self read write name" on profiles for update to authenticated using(id=auth.uid() or is_admin()) with check(id=auth.uid() or is_admin());
create policy "signup inserts profile" on profiles for insert to authenticated with check(id=auth.uid() and role='student');
create policy "requests visible to owner team supervisor or admin" on financial_requests for select to authenticated using(requester_id=auth.uid() or is_team_supervisor(team) or is_admin());
create policy "active student creates own request" on financial_requests for insert to authenticated with check(requester_id=auth.uid() and exists(select 1 from profiles p where p.id=auth.uid() and p.active and p.team=team));
create policy "supervisor or admin updates request" on financial_requests for update to authenticated using(is_team_supervisor(team) or is_admin()) with check(is_team_supervisor(team) or is_admin());
create policy "admin deletes request" on financial_requests for delete to authenticated using(is_admin());
create policy "history visible" on request_history for select to authenticated using(can_view_request(request_id));
create policy "actors add history" on request_history for insert to authenticated with check(actor_id=auth.uid() and can_view_request(request_id));
create policy "receipts visible" on receipts for select to authenticated using(can_view_request(request_id));
create policy "owner uploads receipts" on receipts for insert to authenticated with check(uploaded_by=auth.uid() and can_view_request(request_id));
create policy "notes visible" on request_notes for select to authenticated using(can_view_request(request_id));
create policy "visible user adds note" on request_notes for insert to authenticated with check(author_id=auth.uid() and can_view_request(request_id));
create policy "notifications own" on notifications for select to authenticated using(user_id=auth.uid());
create policy "mark own notification" on notifications for update to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid());
create policy "form options read" on form_options for select to authenticated using(active or is_admin());
create policy "admins edit form options" on form_options for all to authenticated using(is_admin()) with check(is_admin());

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('receipts','receipts',false,20971520,array['image/jpeg','image/png','application/pdf']) on conflict(id) do nothing;
create policy "receipt files visible to request participants" on storage.objects for select to authenticated using(bucket_id='receipts' and exists(select 1 from receipts rr where rr.object_path=name and can_view_request(rr.request_id)));
create policy "request owner uploads receipt file" on storage.objects for insert to authenticated with check(bucket_id='receipts' and (storage.foldername(name))[1]=auth.uid()::text);
create policy "request owner updates own receipt file" on storage.objects for update to authenticated using(bucket_id='receipts' and (storage.foldername(name))[1]=auth.uid()::text);

insert into form_options(kind,value,sort_order) select 'expense_item',v,n from unnest(array['Conference and Event Hosting','Conference Registration','Food and Beverages','Hosted Meals','Laundry Services','Office Supplies','Paper','Printed Media (Items Printed)','Printing Services','Promotional and Branded Items','Subscriptions','Travel']) with ordinality as t(v,n);
