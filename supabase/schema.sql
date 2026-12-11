-- WASM MARKET database schema
-- Run this file in Supabase Dashboard > SQL Editor.
create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text,
  phone text,
  city text,
  avatar_url text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.categories (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  icon text,
  created_at timestamptz not null default now()
);

create table if not exists public.listings (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  category text not null,
  title text not null check (char_length(title) between 3 and 100),
  description text default '',
  price numeric(12,2) not null check (price >= 0),
  city text not null,
  status text not null default 'active' check (status in ('active','pending','sold','rejected','archived')),
  rejection_reason text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.listing_images (
  id uuid primary key default gen_random_uuid(),
  listing_id uuid not null references public.listings(id) on delete cascade,
  image_url text not null,
  created_at timestamptz not null default now()
);

create table if not exists public.favorites (
  user_id uuid not null references auth.users(id) on delete cascade,
  listing_id uuid not null references public.listings(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, listing_id)
);

create table if not exists public.conversations (
  id uuid primary key default gen_random_uuid(),
  listing_id uuid references public.listings(id) on delete set null,
  buyer_id uuid not null references auth.users(id) on delete cascade,
  seller_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  unique (listing_id, buyer_id, seller_id),
  check (buyer_id <> seller_id)
);

create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  sender_id uuid not null references auth.users(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 4000),
  read_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists listings_status_created_idx on public.listings(status, created_at desc);
create index if not exists listings_category_idx on public.listings(category);
create index if not exists listings_user_idx on public.listings(user_id);
create index if not exists listing_images_listing_idx on public.listing_images(listing_id);
create index if not exists messages_conversation_created_idx on public.messages(conversation_id, created_at);

insert into public.categories(name,icon) values
 ('السيارات','🚗'),('العقارات','🏠'),('الأجهزة','📱'),('الأثاث','🛋️'),
 ('المواشي','🐪'),('الإلكترونيات','💻'),('الخدمات','🛠️'),('متنوعات','📦')
on conflict (name) do nothing;

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public
as $$
begin
  insert into public.profiles(id,full_name)
  values(new.id, coalesce(new.raw_user_meta_data->>'full_name',''))
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
for each row execute procedure public.handle_new_user();

alter table public.profiles enable row level security;
alter table public.categories enable row level security;
alter table public.listings enable row level security;
alter table public.listing_images enable row level security;
alter table public.favorites enable row level security;
alter table public.conversations enable row level security;
alter table public.messages enable row level security;

drop policy if exists "categories readable by everyone" on public.categories;
create policy "categories readable by everyone" on public.categories for select using (true);
drop policy if exists "profiles readable by everyone" on public.profiles;
create policy "profiles readable by everyone" on public.profiles for select using (true);
drop policy if exists "users update own profile" on public.profiles;
create policy "users update own profile" on public.profiles for update using (auth.uid() = id) with check (auth.uid() = id);
drop policy if exists "users insert own profile" on public.profiles;
create policy "users insert own profile" on public.profiles for insert with check (auth.uid() = id);

drop policy if exists "active listings readable by everyone" on public.listings;
create policy "active listings readable by everyone" on public.listings for select using (status = 'active' or auth.uid() = user_id);
drop policy if exists "signed in users create own listings" on public.listings;
create policy "signed in users create own listings" on public.listings for insert with check (auth.uid() = user_id);
drop policy if exists "owners update own listings" on public.listings;
create policy "owners update own listings" on public.listings for update using (auth.uid() = user_id) with check (auth.uid() = user_id);
drop policy if exists "owners delete own listings" on public.listings;
create policy "owners delete own listings" on public.listings for delete using (auth.uid() = user_id);

drop policy if exists "images readable with listing" on public.listing_images;
create policy "images readable with listing" on public.listing_images for select using (
 exists(select 1 from public.listings l where l.id = listing_id and (l.status = 'active' or l.user_id = auth.uid()))
);
drop policy if exists "owners add listing images" on public.listing_images;
create policy "owners add listing images" on public.listing_images for insert with check (
 exists(select 1 from public.listings l where l.id = listing_id and l.user_id = auth.uid())
);
drop policy if exists "owners delete listing images" on public.listing_images;
create policy "owners delete listing images" on public.listing_images for delete using (
 exists(select 1 from public.listings l where l.id = listing_id and l.user_id = auth.uid())
);

drop policy if exists "users manage own favorites" on public.favorites;
create policy "users manage own favorites" on public.favorites for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "participants read conversations" on public.conversations;
create policy "participants read conversations" on public.conversations for select using (auth.uid() = buyer_id or auth.uid() = seller_id);
drop policy if exists "buyers create conversations" on public.conversations;
create policy "buyers create conversations" on public.conversations for insert with check (auth.uid() = buyer_id);
drop policy if exists "participants read messages" on public.messages;
create policy "participants read messages" on public.messages for select using (
 exists(select 1 from public.conversations c where c.id = conversation_id and (c.buyer_id = auth.uid() or c.seller_id = auth.uid()))
);
drop policy if exists "participants send messages" on public.messages;
create policy "participants send messages" on public.messages for insert with check (
 auth.uid() = sender_id and exists(select 1 from public.conversations c where c.id = conversation_id and (c.buyer_id = auth.uid() or c.seller_id = auth.uid()))
);
drop policy if exists "recipients mark messages read" on public.messages;
create policy "recipients mark messages read" on public.messages for update using (
 exists(select 1 from public.conversations c where c.id = conversation_id and (c.buyer_id = auth.uid() or c.seller_id = auth.uid()))
) with check (
 exists(select 1 from public.conversations c where c.id = conversation_id and (c.buyer_id = auth.uid() or c.seller_id = auth.uid()))
);

grant usage on schema public to anon, authenticated;
grant select on public.categories to anon, authenticated;
grant select, insert, update, delete on public.profiles, public.listings, public.listing_images, public.favorites, public.conversations, public.messages to authenticated;
grant select on public.listings, public.listing_images to anon;
