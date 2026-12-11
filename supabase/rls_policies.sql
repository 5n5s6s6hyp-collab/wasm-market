-- WASM MARKET: safe setup for the existing Supabase schema.
-- No tables or listing rows are dropped or deleted.
-- Run in Supabase SQL Editor after reviewing the preflight checks below.

begin;

do $$
declare
  missing text;
begin
  if to_regclass('public.categories') is null
     or to_regclass('public.listings') is null
     or to_regclass('public.listing_images') is null then
    raise exception 'Required table missing. Expected categories, listings, listing_images.';
  end if;

  select string_agg(x, ', ') into missing
  from (values
    ('categories.name'), ('categories.slug'),
    ('listings.id'), ('listings.seller_id'), ('listings.category_id'),
    ('listings.title'), ('listings.description'), ('listings.price'),
    ('listings.city'), ('listings.status'), ('listings.created_at'),
    ('listing_images.listing_id'), ('listing_images.image_url')
  ) as required(x)
  where not exists (
    select 1
    from information_schema.columns c
    where c.table_schema='public'
      and c.table_name=split_part(x,'.',1)
      and c.column_name=split_part(x,'.',2)
  );

  if missing is not null then
    raise exception 'Schema mismatch; missing columns: % . No changes were applied.', missing;
  end if;
end $$;

-- Add any missing marketplace categories; existing rows are preserved.
insert into public.categories (name, slug) values
 ('السيارات','cars'),
 ('العقارات','real-estate'),
 ('الأجهزة','devices'),
 ('الأثاث','furniture'),
 ('المواشي','livestock'),
 ('الإلكترونيات','electronics'),
 ('الخدمات','services'),
 ('متنوعات','misc')
on conflict (name) do nothing;

alter table public.categories enable row level security;
alter table public.listings enable row level security;
alter table public.listing_images enable row level security;

grant usage on schema public to anon, authenticated;
grant select on public.categories to anon, authenticated;
grant select on public.listings to anon, authenticated;
grant insert, update on public.listings to authenticated;
grant select, insert on public.listing_images to anon, authenticated;

-- Permissive policies grant the intended operations.
drop policy if exists wasm_categories_read on public.categories;
create policy wasm_categories_read on public.categories
for select to anon, authenticated using (true);

drop policy if exists wasm_listings_read on public.listings;
create policy wasm_listings_read on public.listings
for select to anon, authenticated
using (
  status = 'approved'
  or seller_id = (select auth.uid())
  or (auth.jwt() -> 'app_metadata' ->> 'role') = 'admin'
);

drop policy if exists wasm_listings_insert_own_pending on public.listings;
create policy wasm_listings_insert_own_pending on public.listings
for insert to authenticated
with check (seller_id = (select auth.uid()) and status = 'pending');

drop policy if exists wasm_listings_admin_update on public.listings;
create policy wasm_listings_admin_update on public.listings
for update to authenticated
using ((auth.jwt() -> 'app_metadata' ->> 'role') = 'admin')
with check ((auth.jwt() -> 'app_metadata' ->> 'role') = 'admin');

drop policy if exists wasm_listing_images_read on public.listing_images;
create policy wasm_listing_images_read on public.listing_images
for select to anon, authenticated
using (
  exists (
    select 1 from public.listings l
    where l.id = listing_images.listing_id
      and (
        l.status = 'approved'
        or l.seller_id = (select auth.uid())
        or (auth.jwt() -> 'app_metadata' ->> 'role') = 'admin'
      )
  )
);

drop policy if exists wasm_listing_images_insert_owner on public.listing_images;
create policy wasm_listing_images_insert_owner on public.listing_images
for insert to authenticated
with check (
  exists (
    select 1 from public.listings l
    where l.id = listing_images.listing_id
      and l.seller_id = (select auth.uid())
      and l.status = 'pending'
  )
);

-- Restrictive guards prevent older permissive policies from widening access.
drop policy if exists wasm_categories_guard on public.categories;
create policy wasm_categories_guard on public.categories
as restrictive for select to anon, authenticated using (true);

drop policy if exists wasm_listings_select_guard on public.listings;
create policy wasm_listings_select_guard on public.listings
as restrictive for select to anon, authenticated
using (
  status = 'approved'
  or seller_id = (select auth.uid())
  or (auth.jwt() -> 'app_metadata' ->> 'role') = 'admin'
);

drop policy if exists wasm_listings_insert_guard on public.listings;
create policy wasm_listings_insert_guard on public.listings
as restrictive for insert to authenticated
with check (seller_id = (select auth.uid()) and status = 'pending');

drop policy if exists wasm_listings_update_guard on public.listings;
create policy wasm_listings_update_guard on public.listings
as restrictive for update to authenticated
using ((auth.jwt() -> 'app_metadata' ->> 'role') = 'admin')
with check ((auth.jwt() -> 'app_metadata' ->> 'role') = 'admin');

drop policy if exists wasm_images_select_guard on public.listing_images;
create policy wasm_images_select_guard on public.listing_images
as restrictive for select to anon, authenticated
using (
  exists (
    select 1 from public.listings l
    where l.id = listing_images.listing_id
      and (
        l.status = 'approved'
        or l.seller_id = (select auth.uid())
        or (auth.jwt() -> 'app_metadata' ->> 'role') = 'admin'
      )
  )
);

drop policy if exists wasm_images_insert_guard on public.listing_images;
create policy wasm_images_insert_guard on public.listing_images
as restrictive for insert to authenticated
with check (
  exists (
    select 1 from public.listings l
    where l.id = listing_images.listing_id
      and l.seller_id = (select auth.uid())
      and l.status = 'pending'
  )
);

commit;
