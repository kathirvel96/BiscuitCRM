-- ============================================================================
-- CRUMBFLOW — BISCUIT MANUFACTURING CRM + DISTRIBUTOR PORTAL
-- SUPABASE COMPLETE DATABASE SETUP (PostgreSQL 15+)
-- Apply this whole file once in Supabase > SQL Editor on a NEW project.
-- Supabase Auth handles passwords. NEVER store passwords in public tables.
-- Currency examples in the demo are INR, but amounts are currency-neutral.
-- ============================================================================
create extension if not exists pgcrypto;

-- 1. ACCOUNTS, ROLES, AND CUSTOMER LINKS
create table if not exists public.customers (
 id uuid primary key default gen_random_uuid(),
 name text not null, customer_type text not null default 'distributor' check(customer_type in ('distributor','wholesaler','retailer','direct')),
 contact_name text, email text, phone text, gst_number text, address text, city text, region text,
 credit_limit numeric(14,2) not null default 0 check(credit_limit>=0),
 credit_days integer not null default 0 check(credit_days>=0),
 status text not null default 'active' check(status in ('active','on_hold','inactive')),
 notes text, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table if not exists public.profiles (
 id uuid primary key references auth.users(id) on delete cascade,
 full_name text, role text not null default 'customer' check(role in ('admin','manager','sales','production','warehouse','viewer','customer')),
 customer_id uuid references public.customers(id) on delete set null,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create or replace function public.create_new_user_profile() returns trigger language plpgsql security definer set search_path = '' as $$
begin
 insert into public.profiles(id,full_name,role) values(new.id,coalesce(new.raw_user_meta_data->>'full_name',split_part(new.email,'@',1)),'customer') on conflict(id) do nothing;
 return new;
end $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users for each row execute function public.create_new_user_profile();
insert into public.profiles(id,full_name,role)
select id,coalesce(raw_user_meta_data->>'full_name',split_part(email,'@',1)),'customer' from auth.users
on conflict(id) do nothing;

-- SECURITY DEFINER helpers avoid recursive profile RLS checks.
create or replace function public.current_role() returns text language sql stable security definer set search_path = '' as $$
 select coalesce((select role from public.profiles where id=(select auth.uid())),'customer');
$$;
create or replace function public.current_customer_id() returns uuid language sql stable security definer set search_path = '' as $$
 select customer_id from public.profiles where id=(select auth.uid());
$$;
create or replace function public.is_staff() returns boolean language sql stable security definer set search_path = '' as $$
 select public.current_role() in ('admin','manager','sales','production','warehouse','viewer');
$$;
create or replace function public.can_edit() returns boolean language sql stable security definer set search_path = '' as $$
 select public.current_role() in ('admin','manager','sales','production','warehouse');
$$;
create or replace function public.is_admin() returns boolean language sql stable security definer set search_path = '' as $$
 select public.current_role() in ('admin','manager');
$$;

-- 2. PROSPECTS / CONTACT RELATIONSHIPS
create table if not exists public.leads (
 id uuid primary key default gen_random_uuid(), company text not null, contact_name text,email text,phone text,
 stage text not null default 'new' check(stage in ('new','contacted','qualified','proposal','negotiation','won','lost')),
 estimated_value numeric(14,2) not null default 0 check(estimated_value>=0),next_follow_up date,source text,notes text,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table if not exists public.suppliers (
 id uuid primary key default gen_random_uuid(), name text not null,contact_name text,email text,phone text,address text,tax_id text,
 lead_time_days integer not null default 0 check(lead_time_days>=0),status text not null default 'active' check(status in('active','inactive')),
 notes text,created_at timestamptz not null default now(),updated_at timestamptz not null default now()
);

-- 3. CATALOG / PRICING / MATERIALS / RECIPES
create table if not exists public.categories (
 id uuid primary key default gen_random_uuid(),name text not null,slug text not null unique,description text,
 active boolean not null default true,created_at timestamptz not null default now(),updated_at timestamptz not null default now()
);
create table if not exists public.products (
 id uuid primary key default gen_random_uuid(),name text not null,sku text not null unique,
 category_id uuid references public.categories(id) on delete set null,description text,flavour text,
 pack_weight_g numeric(12,2) not null default 0 check(pack_weight_g>=0),pack_size text,
 unit_price numeric(14,2) not null default 0 check(unit_price>=0),cost_price numeric(14,2) not null default 0 check(cost_price>=0),
 stock_quantity numeric(14,3) not null default 0 check(stock_quantity>=0),
 reorder_level numeric(14,3) not null default 0 check(reorder_level>=0),image_url text,
 published boolean not null default false,active boolean not null default true,
 created_at timestamptz not null default now(),updated_at timestamptz not null default now()
);
create table if not exists public.raw_materials (
 id uuid primary key default gen_random_uuid(),name text not null,sku text not null unique,
 material_type text not null default 'ingredient' check(material_type in ('ingredient','packaging','consumable')),
 unit text not null default 'kg' check(unit in ('kg','g','l','ml','pcs','roll')),
 quantity_on_hand numeric(14,3) not null default 0 check(quantity_on_hand>=0),
 reorder_level numeric(14,3) not null default 0 check(reorder_level>=0),
 unit_cost numeric(14,2) not null default 0 check(unit_cost>=0),preferred_supplier_id uuid references public.suppliers(id) on delete set null,
 storage_location text,active boolean not null default true,created_at timestamptz not null default now(),updated_at timestamptz not null default now()
);
create table if not exists public.recipes (
 id uuid primary key default gen_random_uuid(),product_id uuid not null references public.products(id) on delete cascade,
 raw_material_id uuid not null references public.raw_materials(id) on delete restrict,
 quantity_per_batch numeric(14,3) not null check(quantity_per_batch>0),notes text,
 created_at timestamptz not null default now(),updated_at timestamptz not null default now(),
 unique(product_id,raw_material_id)
);

-- 4. PRODUCTION / QC / MATERIAL MOVEMENTS
create table if not exists public.production_batches (
 id uuid primary key default gen_random_uuid(),batch_number text not null unique,
 product_id uuid not null references public.products(id) on delete restrict,
 planned_date date,manufactured_on date,expiry_date date,
 planned_quantity numeric(14,3) not null default 0 check(planned_quantity>=0),
 produced_quantity numeric(14,3) not null default 0 check(produced_quantity>=0),
 rejected_quantity numeric(14,3) not null default 0 check(rejected_quantity>=0),
 status text not null default 'planned' check(status in ('planned','in_progress','qc_pending','completed','cancelled')),
 line_name text,notes text,created_at timestamptz not null default now(),updated_at timestamptz not null default now(),
 check(rejected_quantity<=produced_quantity)
);
create table if not exists public.quality_checks (
 id uuid primary key default gen_random_uuid(),batch_id uuid not null references public.production_batches(id) on delete cascade,
 checked_on date,result text not null default 'pending' check(result in('pending','pass','fail','hold')),
 moisture_pct numeric(6,3) check(moisture_pct between 0 and 100),
 sample_count integer not null default 0 check(sample_count>=0),defect_count integer not null default 0 check(defect_count>=0),
 inspector text,notes text,created_at timestamptz not null default now(),updated_at timestamptz not null default now(),
 check(defect_count<=sample_count)
);
create table if not exists public.stock_movements (
 id uuid primary key default gen_random_uuid(),item_type text not null check(item_type in('raw_material','finished_product')),
 item_id uuid not null,quantity_delta numeric(14,3) not null check(quantity_delta<>0),
 reason text not null,reference_type text,reference_id uuid,created_by uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now()
);

-- 5. ORDERS / PURCHASING / DELIVERY / BILLING
create sequence if not exists public.order_number_seq start 10001;
create table if not exists public.sales_orders (
 id uuid primary key default gen_random_uuid(),order_number text not null unique default ('SO-'||nextval('public.order_number_seq')::text),
 customer_id uuid not null references public.customers(id) on delete restrict,
 order_date date not null default current_date,requested_delivery date,
 status text not null default 'confirmed' check(status in('draft','confirmed','in_production','ready','dispatched','delivered','cancelled')),
 total_amount numeric(14,2) not null default 0 check(total_amount>=0),notes text,
 created_by uuid references auth.users(id) on delete set null,created_at timestamptz not null default now(),updated_at timestamptz not null default now()
);
create table if not exists public.sales_order_items (
 id uuid primary key default gen_random_uuid(),order_id uuid not null references public.sales_orders(id) on delete cascade,
 product_id uuid not null references public.products(id) on delete restrict,
 quantity numeric(14,3) not null check(quantity>0),unit_price numeric(14,2) not null check(unit_price>=0),
 line_total numeric(14,2) generated always as (round(quantity*unit_price,2)) stored,
 created_at timestamptz not null default now(),updated_at timestamptz not null default now()
);
create table if not exists public.purchase_orders (
 id uuid primary key default gen_random_uuid(),po_number text not null unique,
 supplier_id uuid not null references public.suppliers(id) on delete restrict,order_date date not null default current_date,
 expected_date date,status text not null default 'draft' check(status in('draft','ordered','part_received','received','cancelled')),
 total_amount numeric(14,2) not null default 0 check(total_amount>=0),notes text,
 created_at timestamptz not null default now(),updated_at timestamptz not null default now()
);
create table if not exists public.purchase_order_items (
 id uuid primary key default gen_random_uuid(),purchase_order_id uuid not null references public.purchase_orders(id) on delete cascade,
 raw_material_id uuid not null references public.raw_materials(id) on delete restrict,
 quantity numeric(14,3) not null check(quantity>0),unit_cost numeric(14,2) not null check(unit_cost>=0),
 line_total numeric(14,2) generated always as (round(quantity*unit_cost,2)) stored,
 created_at timestamptz not null default now(),updated_at timestamptz not null default now()
);
create table if not exists public.dispatches (
 id uuid primary key default gen_random_uuid(),order_id uuid not null unique references public.sales_orders(id) on delete restrict,
 tracking_number text,carrier text,dispatched_on date,delivered_on date,
 status text not null default 'pending' check(status in('pending','shipped','delivered','returned')),
 notes text,created_at timestamptz not null default now(),updated_at timestamptz not null default now()
);
create table if not exists public.invoices (
 id uuid primary key default gen_random_uuid(),invoice_number text not null unique,
 order_id uuid references public.sales_orders(id) on delete set null,customer_id uuid not null references public.customers(id) on delete restrict,
 issued_on date not null default current_date,due_on date,amount numeric(14,2) not null default 0 check(amount>=0),
 status text not null default 'draft' check(status in('draft','sent','part_paid','paid','overdue','void')),
 notes text,created_at timestamptz not null default now(),updated_at timestamptz not null default now()
);
create table if not exists public.payments (
 id uuid primary key default gen_random_uuid(),invoice_id uuid not null references public.invoices(id) on delete restrict,
 paid_on date not null default current_date,amount numeric(14,2) not null check(amount>0),
 method text not null default 'bank_transfer' check(method in('bank_transfer','cash','upi','cheque','card','other')),
 reference text,notes text,created_at timestamptz not null default now(),updated_at timestamptz not null default now()
);
create table if not exists public.tasks (
 id uuid primary key default gen_random_uuid(),title text not null,description text,
 priority text not null default 'medium' check(priority in('low','medium','high','urgent')),
 status text not null default 'todo' check(status in('todo','in_progress','done','cancelled')),
 due_date date,customer_id uuid references public.customers(id) on delete set null,
 lead_id uuid references public.leads(id) on delete set null,
 created_at timestamptz not null default now(),updated_at timestamptz not null default now()
);
create table if not exists public.site_content (
 id uuid primary key default gen_random_uuid(),key text not null unique,title text not null,subtitle text,body text,image_url text,
 cta_label text,cta_url text,sort_order integer not null default 0,enabled boolean not null default true,
 created_at timestamptz not null default now(),updated_at timestamptz not null default now()
);

-- 6. INDEXES FOR MOST USED LOOKUPS
create index if not exists idx_products_category on public.products(category_id);
create index if not exists idx_products_catalog on public.products(published,active);
create index if not exists idx_leads_stage_followup on public.leads(stage,next_follow_up);
create index if not exists idx_orders_customer_date on public.sales_orders(customer_id,order_date desc);
create index if not exists idx_items_sales_order on public.sales_order_items(order_id);
create index if not exists idx_purchase_items_po on public.purchase_order_items(purchase_order_id);
create index if not exists idx_batch_product_status on public.production_batches(product_id,status);
create index if not exists idx_qc_batch on public.quality_checks(batch_id);
create index if not exists idx_invoice_customer_due on public.invoices(customer_id,due_on);
create index if not exists idx_movements_item on public.stock_movements(item_type,item_id,created_at desc);
create index if not exists idx_tasks_due on public.tasks(due_date,status);

-- 7. UPDATED_AT & TOTALS
create or replace function public.touch_updated_at() returns trigger language plpgsql as $$begin new.updated_at=now();return new;end$$;
do $$declare tbl text;begin
 foreach tbl in array array['customers','profiles','leads','suppliers','categories','products','raw_materials','recipes','production_batches','quality_checks','sales_orders','sales_order_items','purchase_orders','purchase_order_items','dispatches','invoices','payments','tasks','site_content'] loop
 execute format('drop trigger if exists trg_touch on public.%I',tbl);
 execute format('create trigger trg_touch before update on public.%I for each row execute function public.touch_updated_at()',tbl);
 end loop;
end$$;
create or replace function public.recalculate_sales_total() returns trigger language plpgsql security definer set search_path = '' as $$
declare target uuid;begin
 target:=coalesce(new.order_id,old.order_id);
 update public.sales_orders set total_amount=coalesce((select sum(line_total) from public.sales_order_items where order_id=target),0) where id=target;
 return null;
end $$;
drop trigger if exists trg_sales_total on public.sales_order_items;
create trigger trg_sales_total after insert or update or delete on public.sales_order_items for each row execute function public.recalculate_sales_total();
create or replace function public.recalculate_purchase_total() returns trigger language plpgsql security definer set search_path = '' as $$
declare target uuid;begin
 target:=coalesce(new.purchase_order_id,old.purchase_order_id);
 update public.purchase_orders set total_amount=coalesce((select sum(line_total) from public.purchase_order_items where purchase_order_id=target),0) where id=target;
 return null;
end $$;
drop trigger if exists trg_purchase_total on public.purchase_order_items;
create trigger trg_purchase_total after insert or update or delete on public.purchase_order_items for each row execute function public.recalculate_purchase_total();

-- 8. AUTOMATED INVENTORY: COMPLETED PRODUCTION, RECEIVED POs, SHIPPED ORDERS
-- Recipe quantities are defined PER MANUFACTURING BATCH, not per pack.
-- Production completion consumes one set of BOM quantities and increases
-- finished product stock by good (produced minus rejected) packs.
create or replace function public.on_batch_completion() returns trigger language plpgsql security definer set search_path = '' as $$
declare mat record;good_qty numeric;begin
 if tg_op='UPDATE' and old.status='completed' then
  if new.status<>'completed' or new.product_id<>old.product_id or new.produced_quantity<>old.produced_quantity or new.rejected_quantity<>old.rejected_quantity then
   raise exception 'Completed production batches are locked to protect inventory history';
  end if;
 end if;
 if new.status='completed' and (tg_op='INSERT' or old.status is distinct from 'completed') then
  if new.produced_quantity<=new.rejected_quantity then raise exception 'Good finished quantity must be positive';end if;
  if not exists(select 1 from public.quality_checks where batch_id=new.id and result='pass') then
    raise exception 'A passing quality inspection is required before completing a batch';end if;
  if not exists(select 1 from public.recipes where product_id=new.product_id) then
    raise exception 'Create a bill of materials (recipe) before completing this batch';end if;
  for mat in select rm.id,rm.name,r.quantity_per_batch from public.recipes r join public.raw_materials rm on rm.id=r.raw_material_id where r.product_id=new.product_id order by rm.id for update of rm loop
    update public.raw_materials set quantity_on_hand=quantity_on_hand-mat.quantity_per_batch where id=mat.id and quantity_on_hand>=mat.quantity_per_batch;
    if not found then raise exception 'Insufficient raw material: %',mat.name;end if;
    insert into public.stock_movements(item_type,item_id,quantity_delta,reason,reference_type,reference_id,created_by)
    values('raw_material',mat.id,-mat.quantity_per_batch,'production consumption','production_batch',new.id,auth.uid());
  end loop;
  good_qty:=new.produced_quantity-new.rejected_quantity;
  update public.products set stock_quantity=stock_quantity+good_qty where id=new.product_id;
  insert into public.stock_movements(item_type,item_id,quantity_delta,reason,reference_type,reference_id,created_by)
  values('finished_product',new.product_id,good_qty,'production completed','production_batch',new.id,auth.uid());
 end if;
 return new;
end $$;
drop trigger if exists trg_batch_complete on public.production_batches;
create trigger trg_batch_complete after insert or update on public.production_batches for each row execute function public.on_batch_completion();

create or replace function public.on_purchase_received() returns trigger language plpgsql security definer set search_path = '' as $$
declare mat record;begin
 if tg_op='UPDATE' and old.status='received' and (new.status<>'received' or new.supplier_id<>old.supplier_id) then
  raise exception 'Received purchase orders cannot be reversed by editing';end if;
 if new.status='received' and (tg_op='INSERT' or old.status is distinct from 'received') then
  if not exists(select 1 from public.purchase_order_items where purchase_order_id=new.id) then raise exception 'Add purchase order lines before receiving';end if;
  for mat in select raw_material_id,quantity from public.purchase_order_items where purchase_order_id=new.id loop
   update public.raw_materials set quantity_on_hand=quantity_on_hand+mat.quantity where id=mat.raw_material_id;
   insert into public.stock_movements(item_type,item_id,quantity_delta,reason,reference_type,reference_id,created_by)
   values('raw_material',mat.raw_material_id,mat.quantity,'purchase received','purchase_order',new.id,auth.uid());
  end loop;
 end if;
 return new;
end $$;
drop trigger if exists trg_purchase_receive on public.purchase_orders;
create trigger trg_purchase_receive after insert or update on public.purchase_orders for each row execute function public.on_purchase_received();

create or replace function public.on_dispatch_shipped() returns trigger language plpgsql security definer set search_path = '' as $$
declare item record;order_status text;begin
 if tg_op='UPDATE' and old.status in ('shipped','delivered','returned') and new.status='pending' then
  raise exception 'Already shipped dispatch cannot return to pending';end if;
 if new.status in('shipped','delivered') and (tg_op='INSERT' or old.status='pending') then
  select status into order_status from public.sales_orders where id=new.order_id for update;
  if order_status='cancelled' then raise exception 'Cannot dispatch a cancelled sales order';end if;
  if not exists(select 1 from public.sales_order_items where order_id=new.order_id) then raise exception 'Add sales order line items before shipping';end if;
  for item in select product_id,sum(quantity) as qty from public.sales_order_items where order_id=new.order_id group by product_id order by product_id loop
   update public.products set stock_quantity=stock_quantity-item.qty where id=item.product_id and stock_quantity>=item.qty;
   if not found then raise exception 'Insufficient finished goods stock to dispatch';end if;
   insert into public.stock_movements(item_type,item_id,quantity_delta,reason,reference_type,reference_id,created_by)
   values('finished_product',item.product_id,-item.qty,'dispatched','sales_order',new.order_id,auth.uid());
  end loop;
  update public.sales_orders set status=case when new.status='delivered' then 'delivered' else 'dispatched' end where id=new.order_id;
 elsif tg_op='UPDATE' and old.status='shipped' and new.status='delivered' then
  update public.sales_orders set status='delivered' where id=new.order_id;
 end if;
 return new;
end $$;
drop trigger if exists trg_dispatch_ship on public.dispatches;
create trigger trg_dispatch_ship after insert or update on public.dispatches for each row execute function public.on_dispatch_shipped();

-- Protect previously posted inventory events from line-item edits.
create or replace function public.guard_purchase_line_changes() returns trigger language plpgsql security definer set search_path = '' as $$
declare parent_id uuid;po_status text;begin
 parent_id:=case when tg_op='DELETE' then old.purchase_order_id else new.purchase_order_id end;
 select status into po_status from public.purchase_orders where id=parent_id;
 if po_status='received' then raise exception 'Cannot edit a received purchase order line';end if;
 return case when tg_op='DELETE' then old else new end;
end $$;
drop trigger if exists trg_purchase_line_guard on public.purchase_order_items;
create trigger trg_purchase_line_guard before insert or update or delete on public.purchase_order_items for each row execute function public.guard_purchase_line_changes();
create or replace function public.guard_sales_line_changes() returns trigger language plpgsql security definer set search_path = '' as $$
declare parent_id uuid;order_status text;begin
 parent_id:=case when tg_op='DELETE' then old.order_id else new.order_id end;
 select status into order_status from public.sales_orders where id=parent_id;
 if order_status in('dispatched','delivered','cancelled') then raise exception 'Cannot edit items of shipped, delivered or cancelled orders';end if;
 return case when tg_op='DELETE' then old else new end;
end $$;
drop trigger if exists trg_sales_line_guard on public.sales_order_items;
create trigger trg_sales_line_guard before insert or update or delete on public.sales_order_items for each row execute function public.guard_sales_line_changes();

-- 9. ROW LEVEL SECURITY / PERMISSIONS
-- Never expose service_role key in the browser. Anonymous only sees published
-- products, active categories and enabled public marketing content.
do $$declare tbl text;begin
 foreach tbl in array array['customers','profiles','leads','suppliers','categories','products','raw_materials','recipes','production_batches','quality_checks','stock_movements','sales_orders','sales_order_items','purchase_orders','purchase_order_items','dispatches','invoices','payments','tasks','site_content'] loop
 execute format('alter table public.%I enable row level security',tbl);
 end loop;
end$$;
-- Generic operational tables: staff read, approved editors write.
do $$declare tbl text;begin
 foreach tbl in array array['leads','suppliers','raw_materials','recipes','production_batches','quality_checks','purchase_orders','purchase_order_items','dispatches','tasks'] loop
 execute format('create policy %I on public.%I for select to authenticated using (public.is_staff())','staff_read_'||tbl,tbl);
 execute format('create policy %I on public.%I for insert to authenticated with check (public.can_edit())','staff_insert_'||tbl,tbl);
 execute format('create policy %I on public.%I for update to authenticated using (public.can_edit()) with check (public.can_edit())','staff_update_'||tbl,tbl);
 execute format('create policy %I on public.%I for delete to authenticated using (public.can_edit())','staff_delete_'||tbl,tbl);
 end loop;
end$$;
-- Public catalog + staff management.
create policy cat_read on public.categories for select to anon,authenticated using (active or public.is_staff());
create policy cat_insert on public.categories for insert to authenticated with check(public.is_admin());
create policy cat_update on public.categories for update to authenticated using(public.is_admin()) with check(public.is_admin());
create policy cat_delete on public.categories for delete to authenticated using(public.is_admin());
create policy product_read on public.products for select to anon,authenticated using((active and published) or public.is_staff());
create policy product_insert on public.products for insert to authenticated with check(public.can_edit());
create policy product_update on public.products for update to authenticated using(public.can_edit()) with check(public.can_edit());
create policy product_delete on public.products for delete to authenticated using(public.is_admin());
create policy content_read on public.site_content for select to anon,authenticated using(enabled or public.is_staff());
create policy content_insert on public.site_content for insert to authenticated with check(public.is_admin());
create policy content_update on public.site_content for update to authenticated using(public.is_admin()) with check(public.is_admin());
create policy content_delete on public.site_content for delete to authenticated using(public.is_admin());
-- Customers: staff see all; a distributor sees only its linked business.
create policy customers_read on public.customers for select to authenticated using(public.is_staff() or id=public.current_customer_id());
create policy customers_insert on public.customers for insert to authenticated with check(public.can_edit());
create policy customers_update on public.customers for update to authenticated using(public.can_edit()) with check(public.can_edit());
create policy customers_delete on public.customers for delete to authenticated using(public.is_admin());
-- Profiles: current user can read their own, staff read, admins only update roles.
create policy profile_read on public.profiles for select to authenticated using(id=auth.uid() or public.is_staff());
create policy profile_update on public.profiles for update to authenticated using(public.is_admin()) with check(public.is_admin());
-- Sales orders: customers may see their own only; submit via RPC (not insert policy).
create policy orders_read on public.sales_orders for select to authenticated using(public.is_staff() or customer_id=public.current_customer_id());
create policy orders_insert on public.sales_orders for insert to authenticated with check(public.can_edit());
create policy orders_update on public.sales_orders for update to authenticated using(public.can_edit()) with check(public.can_edit());
create policy orders_delete on public.sales_orders for delete to authenticated using(public.is_admin());
create policy lines_read on public.sales_order_items for select to authenticated using(public.is_staff() or exists(select 1 from public.sales_orders so where so.id=order_id and so.customer_id=public.current_customer_id()));
create policy lines_insert on public.sales_order_items for insert to authenticated with check(public.can_edit());
create policy lines_update on public.sales_order_items for update to authenticated using(public.can_edit()) with check(public.can_edit());
create policy lines_delete on public.sales_order_items for delete to authenticated using(public.can_edit());
-- Customer invoice/payment visibility (no public access).
create policy invoice_read on public.invoices for select to authenticated using(public.is_staff() or customer_id=public.current_customer_id());
create policy invoice_insert on public.invoices for insert to authenticated with check(public.can_edit());
create policy invoice_update on public.invoices for update to authenticated using(public.can_edit()) with check(public.can_edit());
create policy invoice_delete on public.invoices for delete to authenticated using(public.is_admin());
create policy payment_read on public.payments for select to authenticated using(public.is_staff() or exists(select 1 from public.invoices i where i.id=invoice_id and i.customer_id=public.current_customer_id()));
create policy payment_insert on public.payments for insert to authenticated with check(public.can_edit());
create policy payment_update on public.payments for update to authenticated using(public.can_edit()) with check(public.can_edit());
create policy payment_delete on public.payments for delete to authenticated using(public.is_admin());
-- Immutable movements, staff read. Writing through inventory triggers only.
create policy stock_read on public.stock_movements for select to authenticated using(public.is_staff());

-- 10. RPC: ATOMIC WHOLESALE ORDER PLACEMENT
-- Reads authoritative prices. Limits quantity and item count. Authenticated linked
-- customers only. A customer cannot impersonate another business. Orders do not
-- decrement inventory until actual shipment (see dispatch trigger).
create or replace function public.place_distributor_order(p_items jsonb,p_notes text default null)
returns text language plpgsql security definer set search_path = '' as $$
declare buyer uuid;new_order uuid;new_number text;item jsonb;prod record;qty numeric(14,3);distinct_count int;begin
 if auth.uid() is null then raise exception 'Sign in to place an order';end if;
 buyer:=public.current_customer_id();
 if buyer is null then raise exception 'Your partner account is not linked to an approved customer';end if;
 if not exists(select 1 from public.customers where id=buyer and status='active') then raise exception 'Your customer account is not active';end if;
 if p_items is null or jsonb_typeof(p_items)<>'array' or jsonb_array_length(p_items)<1 or jsonb_array_length(p_items)>100 then
  raise exception 'Order must contain between 1 and 100 products';end if;
 select count(distinct x->>'product_id') into distinct_count from jsonb_array_elements(p_items) x;
 if distinct_count<>jsonb_array_length(p_items) then raise exception 'Duplicate product lines are not allowed';end if;
 insert into public.sales_orders(customer_id,status,notes,created_by) values(buyer,'confirmed',left(coalesce(p_notes,''),2000),auth.uid()) returning id,order_number into new_order,new_number;
 for item in select value from jsonb_array_elements(p_items) loop
  if (item->>'quantity') is null or (item->>'quantity') !~ '^[0-9]+(\.[0-9]+)?$' then raise exception 'Invalid quantity';end if;
  qty:=(item->>'quantity')::numeric;
  if qty<=0 or qty>100000 then raise exception 'Quantity must be between 1 and 100000';end if;
  select id,unit_price into prod from public.products where id=(item->>'product_id')::uuid and active=true and published=true;
  if not found then raise exception 'Unavailable product in cart';end if;
  insert into public.sales_order_items(order_id,product_id,quantity,unit_price) values(new_order,prod.id,qty,prod.unit_price);
 end loop;
 return new_number;
end $$;
revoke all on function public.place_distributor_order(jsonb,text) from public,anon;
grant execute on function public.place_distributor_order(jsonb,text) to authenticated;

-- 11. SAMPLE HOMEPAGE CONTENT (SAFE TO EDIT IN ADMIN)
insert into public.site_content(key,title,subtitle,body,cta_label,cta_url,sort_order,enabled) values
('hero','Baked with care. Delivered with confidence.','YOUR TRUSTED BISCUIT PARTNER','Discover our wholesale range, request supplies and track your orders from one place.','Explore products','#products',0,true),
('quality','Quality in every batch','CONSISTENT QUALITY','From ingredients to packaging, we put traceability first.',null,null,1,true),
('delivery','Distribution made simple','RELIABLE SUPPLY','Easy ordering and transparent order status for partners.',null,null,2,true),
('craft','Crafted for the everyday','BAKED WITH CARE','Dependable biscuits made for every shelf and every smile.',null,null,3,true)
on conflict(key) do nothing;
insert into public.categories(name,slug,description,active) values
('Cookies & Classics','cookies','Everyday bakery favourites',true),
('Cream Biscuits','cream','Filled sandwich biscuits',true),
('Healthy Range','healthy','High-fibre and honey biscuit range',true)
on conflict(slug) do nothing;

-- 12. ROLE BOOTSTRAP — RUN THIS AS SQL EDITOR ADMIN AFTER REGISTERING
-- FIRST create an account through Supabase Authentication / Users or sign up.
-- THEN execute (replace with YOUR actual account email):
-- update public.profiles set role='admin'
-- where id=(select id from auth.users where email='owner@yourcompany.com');
-- To link a distributor login to its business:
-- update public.profiles set role='customer', customer_id='REAL_CUSTOMER_UUID'
-- where id=(select id from auth.users where email='buyer@distributor.com');
-- Do NOT provide admin privileges through browser-side JavaScript.

-- 13. OPTIONAL SUPABASE STORAGE SETUP FOR PRODUCT PHOTOS
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('product-images','product-images',true,5242880,array['image/jpeg','image/png','image/webp'])
on conflict(id) do nothing;
create policy product_image_read on storage.objects for select to anon,authenticated using(bucket_id='product-images');
create policy product_image_upload on storage.objects for insert to authenticated with check(bucket_id='product-images' and public.can_edit());
create policy product_image_update on storage.objects for update to authenticated using(bucket_id='product-images' and public.can_edit()) with check(bucket_id='product-images' and public.can_edit());
create policy product_image_delete on storage.objects for delete to authenticated using(bucket_id='product-images' and public.can_edit());

-- SECURITY NOTE: Staff CRUD is broad within authorized roles in this starter.
-- For a regulated factory, add role-specific approval flows, audit review,
-- immutable ledgers, batch recall workflows, and financial controls before production.
-- IMPORTANT: Do not enter SUPABASE_SERVICE_ROLE_KEY in any VITE_ variable.
