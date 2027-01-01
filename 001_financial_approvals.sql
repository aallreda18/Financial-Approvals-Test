-- Sorensen Center Financial Approvals — initial schema for a new Supabase project.
-- Run once in SQL Editor as a project administrator. This migration is intentionally
-- destructive only if same-named objects already exist; use a fresh project.
create extension if not exists pgcrypto;

create type public.user_role as enum ('student','supervisor','admin');
create type public.supervisor_state as enum ('Awaiting approval','Approved','Denied','Requires edits');
create type public.admin_state as enum ('In progress','Problem','Reconciled');

create table public.profiles (
 id uuid primary key references auth.users(id) on delete restrict,
 email text not null unique,
 name text not null,
 team text not null check(team in ('Administration','Communications','Evaluation','Leadership Community','Leader Development','Leadership Experiences')),
 role public.user_role not null default 'student', active boolean not null default true,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table public.financial_requests (
 id uuid primary key default gen_random_uuid(), requester_id uuid not null references public.profiles(id) on delete restrict,
 requester_name text not null, team text not null, vendor text not null, description text not null,
 quantity integer not null check(quantity > 0), expense_item text not null, justification text not null,
 event_name text not null, expected_participants integer check(expected_participants is null or expected_participants > 0),
 event_date date not null, estimated_cost numeric(12,2) not null check(estimated_cost > 0), class_code text not null,
 recipient_names text[] not null default '{}', hosted_meal_count text check(hosted_meal_count is null or hosted_meal_count in ('12_or_fewer','more_than_12')),
 supervisor_status public.supervisor_state not null default 'Awaiting approval', supervisor_note text,
 receipt_status text not null default 'Not received' check(receipt_status in ('Received','Not received')),
 admin_status public.admin_state not null default 'In progress', checked_out_by text, card text,
 final_total_cost numeric(12,2) check(final_total_cost is null or final_total_cost >= 0), purchase_date date,
 reference_summary text,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table public.request_history (
 id uuid primary key default gen_random_uuid(), request_id uuid not null references public.financial_requests(id) on delete cascade,
 actor_id uuid references public.profiles(id) on delete set null, action text not null,
 details jsonb not null default '{}', created_at timestamptz not null default now()
);
create table public.receipts (
 id uuid primary key default gen_random_uuid(), request_id uuid not null references public.financial_requests(id) on delete cascade,
 uploaded_by uuid not null references public.profiles(id) on delete restrict, object_path text not null unique,
 original_name text not null, content_type text, byte_size bigint check(byte_size is null or byte_size >= 0),
 amount numeric(12,2) check(amount is null or amount >= 0), tax_amount numeric(12,2) check(tax_amount is null or tax_amount >= 0),
 purchaser_name text not null, is_refund boolean not null default false, uploaded_at timestamptz not null default now()
);
create table public.request_notes (
 id uuid primary key default gen_random_uuid(), request_id uuid not null references public.financial_requests(id) on delete cascade,
 author_id uuid not null references public.profiles(id) on delete restrict, body text not null check(length(trim(body)) between 1 and 4000),
 created_at timestamptz not null default now()
);
create table public.notifications (
 id uuid primary key default gen_random_uuid(), user_id uuid not null references public.profiles(id) on delete cascade,
 request_id uuid references public.financial_requests(id) on delete cascade, title text not null, body text not null,
 read_at timestamptz, created_at timestamptz not null default now()
);
create table public.form_options (
 id uuid primary key default gen_random_uuid(), kind text not null check(kind in ('expense_item','class_code','card')),
 team text, value text not null, active boolean not null default true, sort_order integer not null default 0,
 check(kind<>'class_code' or team is not null),
 unique(kind,team,value)
);

create index financial_requests_team_created on public.financial_requests(team,created_at desc);
create index financial_requests_requester_created on public.financial_requests(requester_id,created_at desc);
create index request_notes_request on public.request_notes(request_id,created_at);
create index notifications_user_unread on public.notifications(user_id,read_at,created_at desc);

create or replace function public.is_admin() returns boolean language sql stable security definer set search_path=public,auth as $$
 select exists(select 1 from public.profiles p where p.id=auth.uid() and p.active and (p.role='admin' or (p.team='Administration' and p.role='supervisor')));
$$;
create or replace function public.is_team_supervisor(target_team text) returns boolean language sql stable security definer set search_path=public,auth as $$
 select exists(select 1 from public.profiles p where p.id=auth.uid() and p.active and p.team=target_team and p.role in ('supervisor','admin'));
$$;
create or replace function public.can_access_request(target uuid) returns boolean language sql stable security definer set search_path=public,auth as $$
 select public.is_admin() or exists(select 1 from public.financial_requests r join public.profiles p on p.id=auth.uid() and p.active where r.id=target and (r.requester_id=p.id or r.team=p.team));
$$;
create or replace function public.handle_new_user() returns trigger language plpgsql security definer set search_path=public,auth as $$
declare selected_team text;
begin
 if new.email not ilike '%@byu.edu' then raise exception 'A @byu.edu email address is required'; end if;
 selected_team:=coalesce(new.raw_user_meta_data->>'team','');
 if selected_team not in ('Administration','Communications','Evaluation','Leadership Community','Leader Development','Leadership Experiences') then raise exception 'Choose a valid team'; end if;
 insert into public.profiles(id,email,name,team,role) values(new.id,lower(new.email),coalesce(nullif(trim(new.raw_user_meta_data->>'name'),''),split_part(new.email,'@',1)),selected_team,'student');
 return new;
end; $$;
create trigger on_auth_user_created after insert on auth.users for each row execute procedure public.handle_new_user();
create or replace function public.sync_auth_email() returns trigger language plpgsql security definer set search_path=public as $$
begin
 if old.email is distinct from new.email then update public.profiles set email=lower(new.email) where id=new.id; end if;
 return new;
end; $$;
create trigger on_auth_user_email_updated after update of email on auth.users for each row execute procedure public.sync_auth_email();

-- Users can change only their own display name. Role/team/active are admin-controlled.
create or replace function public.guard_profile_update() returns trigger language plpgsql security definer set search_path=public,auth as $$
begin
 if auth.uid()=old.id and not public.is_admin() then
  if new.id<>old.id or new.email<>old.email or new.team<>old.team or new.role<>old.role or new.active<>old.active then raise exception 'Only an admin can change email, team, role, or active status'; end if;
 end if;
 new.updated_at:=now(); return new;
end; $$;
create trigger guard_profile_update before update on public.profiles for each row execute procedure public.guard_profile_update();

create or replace function public.guard_request_update() returns trigger language plpgsql security definer set search_path=public,auth as $$
begin
 if not public.is_admin() then
  if not public.is_team_supervisor(old.team) then raise exception 'Only this team supervisor or an admin can update this request'; end if;
  if new.requester_id is distinct from old.requester_id or new.team is distinct from old.team or new.requester_name is distinct from old.requester_name or new.vendor is distinct from old.vendor or new.description is distinct from old.description or new.quantity is distinct from old.quantity or new.expense_item is distinct from old.expense_item or new.justification is distinct from old.justification or new.event_name is distinct from old.event_name or new.expected_participants is distinct from old.expected_participants or new.event_date is distinct from old.event_date or new.estimated_cost is distinct from old.estimated_cost or new.class_code is distinct from old.class_code or new.recipient_names is distinct from old.recipient_names or new.hosted_meal_count is distinct from old.hosted_meal_count or new.admin_status is distinct from old.admin_status or new.checked_out_by is distinct from old.checked_out_by or new.card is distinct from old.card or new.final_total_cost is distinct from old.final_total_cost or new.purchase_date is distinct from old.purchase_date or new.reference_summary is distinct from old.reference_summary then raise exception 'Supervisors may only update supervisor status and note'; end if;
 end if;
 new.updated_at:=now(); return new;
end; $$;
create trigger guard_request_update before update on public.financial_requests for each row execute procedure public.guard_request_update();

create or replace function public.log_request_change() returns trigger language plpgsql security definer set search_path=public,auth as $$
declare actor uuid:=auth.uid();
begin
 if tg_op='INSERT' then
  insert into public.request_history(request_id,actor_id,action,details) values(new.id,actor,'Submitted',jsonb_build_object('status',new.supervisor_status));
  insert into public.notifications(user_id,request_id,title,body)
    select p.id,new.id,'Approval needed',new.requester_name||' submitted a request for '||new.vendor||'.'
    from public.profiles p where p.active and p.team=new.team and p.role in ('supervisor','admin') and p.id<>new.requester_id;
  return new;
 end if;
 if old.supervisor_status is distinct from new.supervisor_status then
  insert into public.request_history(request_id,actor_id,action,details) values(new.id,actor,'Supervisor status changed',jsonb_build_object('from',old.supervisor_status,'to',new.supervisor_status,'note',new.supervisor_note));
  insert into public.notifications(user_id,request_id,title,body) values(new.requester_id,new.id,'Request status updated','Your request for '||new.vendor||' is now '||new.supervisor_status||'.');
 end if;
 if old.admin_status is distinct from new.admin_status then
  insert into public.request_history(request_id,actor_id,action,details) values(new.id,actor,'Admin status changed',jsonb_build_object('from',old.admin_status,'to',new.admin_status));
  insert into public.notifications(user_id,request_id,title,body) values(new.requester_id,new.id,'Admin status updated','Your request for '||new.vendor||' is now '||new.admin_status||'.');
 end if;
 if old.receipt_status is distinct from new.receipt_status and new.receipt_status='Received' then
  insert into public.notifications(user_id,request_id,title,body) select p.id,new.id,'Receipt uploaded','A receipt was added for '||new.vendor||'.' from public.profiles p where p.active and (p.team=new.team and p.role in ('supervisor','admin') or p.role='admin');
 end if;
 return new;
end; $$;
create trigger financial_request_lifecycle after insert or update on public.financial_requests for each row execute procedure public.log_request_change();

create or replace function public.log_receipt_change() returns trigger language plpgsql security definer set search_path=public,auth as $$
declare rid uuid; vendor_name text; requester uuid; team_name text;
begin
 rid:=case when tg_op='DELETE' then old.request_id else new.request_id end;
 select vendor,requester_id,team into vendor_name,requester,team_name from public.financial_requests where id=rid;
 if tg_op='INSERT' then
  update public.financial_requests set receipt_status='Received' where id=rid;
  insert into public.request_history(request_id,actor_id,action,details) values(rid,new.uploaded_by,case when new.is_refund then 'Refund receipt uploaded' else 'Receipt uploaded' end,jsonb_build_object('file',new.original_name,'amount',new.amount,'tax',new.tax_amount));
  insert into public.notifications(user_id,request_id,title,body) values(requester,rid,case when new.is_refund then 'Refund receipt uploaded' else 'Receipt uploaded' end,'A receipt was added for '||vendor_name||'.');
  return new;
 elsif tg_op='DELETE' then
  if not exists(select 1 from public.receipts where request_id=rid) then update public.financial_requests set receipt_status='Not received' where id=rid; end if;
  return old;
 end if;
 return null;
end; $$;
create trigger receipt_lifecycle after insert or delete on public.receipts for each row execute procedure public.log_receipt_change();

alter table public.profiles enable row level security;
alter table public.financial_requests enable row level security;
alter table public.request_history enable row level security;
alter table public.receipts enable row level security;
alter table public.request_notes enable row level security;
alter table public.notifications enable row level security;
alter table public.form_options enable row level security;

create policy "profiles self or admin select" on public.profiles for select to authenticated using(id=auth.uid() or public.is_admin() or (public.is_team_supervisor(team)));
create policy "signup profile insert self student" on public.profiles for insert to authenticated with check(id=auth.uid() and role='student');
create policy "profile self or admin update" on public.profiles for update to authenticated using(id=auth.uid() or public.is_admin()) with check(id=auth.uid() or public.is_admin());
create policy "admin can deactivate profile" on public.profiles for update to authenticated using(public.is_admin()) with check(public.is_admin());
create policy "requester or same team select" on public.financial_requests for select to authenticated using(requester_id=auth.uid() or exists(select 1 from public.profiles p where p.id=auth.uid() and p.active and p.team=financial_requests.team) or public.is_admin());
create policy "active user creates own request" on public.financial_requests for insert to authenticated with check(requester_id=auth.uid() and supervisor_status='Awaiting approval' and admin_status='In progress' and exists(select 1 from public.profiles p where p.id=auth.uid() and p.active and p.team=team));
create policy "supervisor decision or admin update" on public.financial_requests for update to authenticated using(public.is_admin() or public.is_team_supervisor(team)) with check(public.is_admin() or public.is_team_supervisor(team));
create policy "admin deletes requests" on public.financial_requests for delete to authenticated using(public.is_admin());
create policy "history participants select" on public.request_history for select to authenticated using(public.can_access_request(request_id));
create policy "receipt participants select" on public.receipts for select to authenticated using(public.can_access_request(request_id));
create policy "approved owner or admin inserts receipt metadata" on public.receipts for insert to authenticated with check(uploaded_by=auth.uid() and exists(select 1 from public.financial_requests r where r.id=request_id and (r.requester_id=auth.uid() or public.is_admin()) and (r.supervisor_status='Approved' or public.is_admin())));
create policy "admin deletes receipt metadata" on public.receipts for delete to authenticated using(public.is_admin());
create policy "request participants read notes" on public.request_notes for select to authenticated using(public.can_access_request(request_id));
create policy "participants add notes" on public.request_notes for insert to authenticated with check(author_id=auth.uid() and public.can_access_request(request_id));
create policy "note author or admin deletes" on public.request_notes for delete to authenticated using(author_id=auth.uid() or public.is_admin());
create policy "own notifications select" on public.notifications for select to authenticated using(user_id=auth.uid());
create policy "own notifications update" on public.notifications for update to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid());
create policy "form options read" on public.form_options for select to authenticated using(active or public.is_admin());
create policy "admins manage options" on public.form_options for all to authenticated using(public.is_admin()) with check(public.is_admin());

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('receipts','receipts',false,20971520,array['image/jpeg','image/png','image/webp','application/pdf']) on conflict(id) do nothing;
create policy "request participants download receipt files" on storage.objects for select to authenticated using(bucket_id='receipts' and public.can_access_request((storage.foldername(name))[1]::uuid));
create policy "request owner upload approved receipt" on storage.objects for insert to authenticated with check(bucket_id='receipts' and exists(select 1 from public.financial_requests r where r.id=(storage.foldername(name))[1]::uuid and (r.requester_id=auth.uid() or public.is_admin()) and (r.supervisor_status='Approved' or public.is_admin())));
create policy "admin deletes receipt files" on storage.objects for delete to authenticated using(bucket_id='receipts' and public.is_admin());

do $$ begin
 if exists(select 1 from pg_publication where pubname='supabase_realtime') then
  alter publication supabase_realtime add table public.financial_requests;
  alter publication supabase_realtime add table public.notifications;
 end if;
exception when duplicate_object then null;
end $$;

insert into public.form_options(kind,value,sort_order) select 'expense_item',v,n from unnest(array[
 'Conference and Event Hosting','Conference Registration','Food and Beverages','Hosted Meals','Laundry Services','Office Supplies','Paper','Printed Media (Items Printed)','Printing Services','Promotional and Branded Items','Subscriptions','Travel'
]) with ordinality as t(v,n);
insert into public.form_options(kind,value,sort_order) select 'card',v,n from unnest(array[
 'Campus Card 1 (122692)','Campus Card 2 (122694)','-0622','-0389','-9605 (Devin’s)','-0575 (Anthony’s)'
]) with ordinality as t(v,n);
insert into public.form_options(kind,team,value,sort_order) values
('class_code','Administration','47800 — Administration General Operations',1),('class_code','Administration','47801 — General Operations Wages',2),('class_code','Administration','47802 — Office Events',3),('class_code','Administration','47803 — Student Employee Meetings',4),('class_code','Administration','47804 — Employee Appreciation',5),('class_code','Administration','47805 — Professional Development',6),
('class_code','Communications','47810 — Communications General Operations',1),('class_code','Communications','47811 — Communications Wages',2),('class_code','Communications','47812 — Equipment',3),('class_code','Communications','47813 — Software & Subscriptions',4),('class_code','Communications','47814 — Supplies',5),('class_code','Communications','47815 — Printing & Shipping',6),('class_code','Communications','47816 — Advertising and Promotion',7),('class_code','Communications','47817 — Professional Services & Contract Labor',8),
('class_code','Evaluation','47820 — Evaluation General Operations',1),('class_code','Evaluation','47821 — Evaluation Wages',2),
('class_code','Leadership Community','47830 — Leadership Community General Operations',1),('class_code','Leadership Community','47831 — Leadership Community Wages',2),('class_code','Leadership Community','47832 — Fellows',3),('class_code','Leadership Community','47833 — Research Community General Operations',4),('class_code','Leadership Community','47839 — Teaching Community General Operations',5),('class_code','Leadership Community','47844 — Leadership Practice Community General Operations',6),('class_code','Leadership Community','47849 — Experiential Learning Community General Operations',7),('class_code','Leadership Community','47851 — Post Devotional Discussion',8),('class_code','Leadership Community','47852 — Leadership & the Scriptures',9),('class_code','Leadership Community','47853 — Students for Understanding',10),('class_code','Leadership Community','47854 — Student Engagement Community General Operations',11),('class_code','Leadership Community','47855 — Dating Initiatives',12),('class_code','Leadership Community','47856 — Sorensen Center Alumni Association',13),('class_code','Leadership Community','47857 — Campus Conversations',14),
('class_code','Leader Development','47860 — Leader Development General Operations',1),('class_code','Leader Development','47861 — Leader Development Wages',2),('class_code','Leader Development','47862 — Educational Assessments',3),('class_code','Leader Development','47863 — Leader Development Events',4),('class_code','Leader Development','47864 — Faculty & Staff Coach Programs',5),
('class_code','Leadership Experiences','47880 — Leadership Experiences General Operations',1),('class_code','Leadership Experiences','47881 — Leadership Experiences Wages',2),('class_code','Leadership Experiences','47882 — Annual Event #1 (Lead with Light)',3),('class_code','Leadership Experiences','47883 — Annual Event #2 (David E. Verla A. Awards)',4),('class_code','Leadership Experiences','47884 — Annual Event #3 (Art Showcase)',5),('class_code','Leadership Experiences','47885 — Annual Event #4 (Leading By Faith)',6),('class_code','Leadership Experiences','47886 — Annual Event #5 (Sorensen Awards Gala)',7),('class_code','Leadership Experiences','47887 — Annual Event #6 (Ensign)',8),('class_code','Leadership Experiences','47888 — Annual Event #7 (BYU-I)',9),('class_code','Leadership Experiences','47889 — Annual Event #8 (BYU-H)',10),('class_code','Leadership Experiences','47890 — Annual Event #9 (ACNSL)',11);
