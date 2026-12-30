-- Cloudora database. Run once in the SQL Editor of a new Supabase project.
create table public.profiles (id uuid primary key references auth.users on delete cascade, full_name text check (char_length(full_name)<=100), phone text check (char_length(phone)<=30), role text not null default 'customer' check (role in ('customer','admin')), created_at timestamptz not null default now());
create table public.products (id text primary key, name text not null, kind text not null check (kind in ('hosting','wordpress','email')), price integer not null check (price>=0), compare_price integer check (compare_price>=0), active boolean not null default true);
create table public.hosting_plans (product_id text primary key references public.products on delete cascade, storage_gb int not null, websites int not null, bandwidth text not null, email_accounts int not null);
create table public.email_plans (product_id text primary key references public.products on delete cascade, mailbox_gb int not null, mailboxes int not null);
create table public.domain_pricing (extension text primary key, price integer not null check (price>=0));
create table public.orders (id uuid primary key default gen_random_uuid(), user_id uuid not null references public.profiles on delete cascade, status text not null default 'pending' check (status in ('pending','active','completed','cancelled')), subtotal integer not null default 0, tax integer not null default 0, total integer not null default 0, is_demo boolean not null default true, created_at timestamptz not null default now());
create table public.order_items (id uuid primary key default gen_random_uuid(), order_id uuid not null references public.orders on delete cascade, product_id text references public.products, name text not null, unit_price integer not null, quantity integer not null check (quantity between 1 and 10));
create table public.support_tickets (id uuid primary key default gen_random_uuid(), user_id uuid not null default auth.uid() references public.profiles on delete cascade, subject text not null check (char_length(subject) between 3 and 150), message text not null check (char_length(message) between 3 and 4000), status text not null default 'open' check (status in ('open','answered','closed')), reply text, created_at timestamptz not null default now());
create index on public.orders(user_id);
create index on public.order_items(order_id);
create index on public.order_items(product_id);
create index on public.support_tickets(user_id);

create schema if not exists private;
grant usage on schema private to authenticated;
create function private.is_admin() returns boolean language sql stable security definer set search_path='' as $$ select exists(select 1 from public.profiles where id=(select auth.uid()) and role='admin') $$;
create function private.new_user() returns trigger language plpgsql security definer set search_path='' as $$ begin insert into public.profiles(id,full_name) values (new.id, left(new.raw_user_meta_data->>'full_name',100)); return new; end $$;
create trigger on_auth_user_created after insert on auth.users for each row execute function private.new_user();
insert into public.profiles(id) select id from auth.users;

do $$ declare t text; begin
 foreach t in array array['profiles','products','hosting_plans','email_plans','domain_pricing','orders','order_items','support_tickets'] loop
  execute format('alter table public.%I enable row level security', t);
  execute format('revoke all on public.%I from anon, authenticated', t);
 end loop;
 foreach t in array array['products','hosting_plans','email_plans','domain_pricing'] loop
  execute format('grant select on public.%I to anon, authenticated', t);
  execute format('grant insert, update, delete on public.%I to authenticated', t);
  execute format('create policy public_read on public.%I for select using (true)', t);
  execute format('create policy admin_insert on public.%I for insert to authenticated with check (private.is_admin())', t);
  execute format('create policy admin_update on public.%I for update to authenticated using (private.is_admin()) with check (private.is_admin())', t);
  execute format('create policy admin_delete on public.%I for delete to authenticated using (private.is_admin())', t);
 end loop;
end $$;

grant select on public.profiles, public.orders, public.order_items, public.support_tickets to authenticated;
grant update (full_name, phone) on public.profiles to authenticated;
grant update (status) on public.orders to authenticated;
grant insert (subject, message) on public.support_tickets to authenticated;
grant update (status, reply) on public.support_tickets to authenticated;
create policy read_own on public.profiles for select to authenticated using (id=(select auth.uid()) or private.is_admin());
create policy update_own on public.profiles for update to authenticated using (id=(select auth.uid())) with check (id=(select auth.uid()));
create policy read_own on public.orders for select to authenticated using (user_id=(select auth.uid()) or private.is_admin());
create policy admin_update on public.orders for update to authenticated using (private.is_admin()) with check (private.is_admin());
create policy read_own on public.order_items for select to authenticated using (exists(select 1 from public.orders o where o.id=order_id and (o.user_id=(select auth.uid()) or private.is_admin())));
create policy read_own on public.support_tickets for select to authenticated using (user_id=(select auth.uid()) or private.is_admin());
create policy insert_own on public.support_tickets for insert to authenticated with check (user_id=(select auth.uid()));
create policy admin_update on public.support_tickets for update to authenticated using (private.is_admin()) with check (private.is_admin());

-- Prices are always read on the server, never taken from the browser.
create function public.place_order(items jsonb) returns uuid language plpgsql security definer set search_path='' as $$
declare uid uuid := auth.uid(); oid uuid; it record; pname text; pprice int; pid text; sub int := 0;
begin
 if uid is null then raise exception 'Login required'; end if;
 if jsonb_typeof(items)<>'array' or jsonb_array_length(items) not between 1 and 20 then raise exception 'Invalid cart'; end if;
 insert into public.orders(user_id) values(uid) returning id into oid;
 for it in select * from jsonb_to_recordset(items) as x(id text, qty int) loop
  pid := null; pname := null; pprice := null;
  if it.qty is null or it.qty not between 1 and 10 then raise exception 'Invalid quantity'; end if;
  if it.id ~ '^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.(com|net|org|pk)$' then
   select price, it.id || ' (demo, 1 year)' into pprice, pname from public.domain_pricing where extension = substring(it.id from '\.[a-z]+$');
  else
   select id, name, price into pid, pname, pprice from public.products where id=it.id and active;
  end if;
  if pprice is null then raise exception 'Unknown product'; end if;
  insert into public.order_items(order_id,product_id,name,unit_price,quantity) values(oid,pid,pname,pprice,it.qty);
  sub := sub + pprice*it.qty;
 end loop;
 update public.orders set subtotal=sub, tax=round(sub*0.16), total=sub+round(sub*0.16) where id=oid;
 return oid;
end $$;
revoke execute on function public.place_order(jsonb) from public, anon;
grant execute on function public.place_order(jsonb) to authenticated;

insert into public.products(id,name,kind,price,compare_price) values ('starter','Starter Hosting','hosting',399,499),('premium','Premium Hosting','hosting',719,899),('business','Business Hosting','hosting',1199,1499),('wp','WordPress Hosting','wordpress',799,999),('mail-basic','Email Basic','email',200,250),('mail-team','Email Team','email',792,990);
insert into public.hosting_plans values ('starter',10,1,'100 GB',2),('premium',50,25,'Unmetered',25),('business',100,100,'Unmetered',100),('wp',50,10,'Unmetered',10);
insert into public.email_plans values ('mail-basic',10,1),('mail-team',30,5);
insert into public.domain_pricing values ('.com',3200),('.net',3800),('.org',3500),('.pk',2500);
