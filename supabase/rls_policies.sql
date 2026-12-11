-- WASM MARKET: safe, additive Row Level Security policies.
-- This script does NOT drop tables, delete rows, or reset existing data.
begin;

alter table public.categories enable row level security;
alter table public.listings enable row level security;
alter table public.listing_images enable row level security;

grant select on public.categories to anon, authenticated;
grant select, insert, update, delete on public.listings to authenticated;
grant select on public.listings to anon;
grant select, insert on public.listing_images to authenticated;
grant select on public.listing_images to anon;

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

drop policy if exists wasm_listings_owner_delete_pending on public.listings;
create policy wasm_listings_owner_delete_pending on public.listings
for delete to authenticated
using (
  (seller_id = (select auth.uid()) and status = 'pending')
  or (auth.jwt() -> 'app_metadata' ->> 'role') = 'admin'
);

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

commit;
