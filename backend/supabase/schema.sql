-- ============================================================================
-- STL Print Bridge — Supabase PostgreSQL Veritabanı Şeması ve RLS Kuralları
-- Kullanım: Supabase Dashboard -> SQL Editor ekranına yapıştırıp "Run" deyin.
-- ============================================================================

create extension if not exists "pgcrypto";

-- 1. Ana 3D STL / 3MF Model Tablosu (Dosyalar Cloudflare R2'da tutulur)
create table if not exists public.stl_models (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid references auth.users(id) on delete cascade,
  title text not null,
  description text not null default '',
  author_name text not null default 'Maker',
  category text not null default 'accessories',
  recommended_material text not null default 'PLA',
  is_public boolean not null default true,
  likes_count integer not null default 0,
  downloads_count integer not null default 0,
  triangle_count integer not null default 0,
  width_mm double precision not null default 0,
  depth_mm double precision not null default 0,
  height_mm double precision not null default 0,
  volume_cm3 double precision not null default 0,
  estimated_grams double precision not null default 0,
  file_size_bytes bigint not null default 0,
  file_name text not null,
  r2_stl_key text not null,
  r2_3mf_key text,
  file_url text not null,
  created_at timestamptz not null default now()
);

create index if not exists idx_stl_models_public_created
  on public.stl_models (is_public, created_at desc);

create index if not exists idx_stl_models_owner
  on public.stl_models (owner_id, created_at desc);

-- 2. Kullanıcıların Kişisel Kütüphanelerine Kaydettiği Modeller
create table if not exists public.saved_models (
  user_id uuid not null references auth.users(id) on delete cascade,
  model_id uuid not null references public.stl_models(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, model_id)
);

-- 3. Row Level Security (Satır Bazlı Güvenlik)
alter table public.stl_models enable row level security;
alter table public.saved_models enable row level security;

-- Herkese açık modelleri herkes okuyabilir; gizli modelleri yalnızca sahibi okuyabilir
drop policy if exists "stl_models_select_policy" on public.stl_models;
create policy "stl_models_select_policy"
  on public.stl_models for select
  using (is_public = true or auth.uid() = owner_id);

-- Giriş yapmış kullanıcı yalnızca kendi adına model ekleyebilir
drop policy if exists "stl_models_insert_policy" on public.stl_models;
create policy "stl_models_insert_policy"
  on public.stl_models for insert
  to authenticated
  with check (auth.uid() = owner_id);

-- Kullanıcı yalnızca kendi modelini güncelleyebilir (örn. gizli <-> herkese açık)
drop policy if exists "stl_models_update_policy" on public.stl_models;
create policy "stl_models_update_policy"
  on public.stl_models for update
  to authenticated
  using (auth.uid() = owner_id)
  with check (auth.uid() = owner_id);

-- Kullanıcı yalnızca kendi modelini silebilir
drop policy if exists "stl_models_delete_policy" on public.stl_models;
create policy "stl_models_delete_policy"
  on public.stl_models for delete
  to authenticated
  using (auth.uid() = owner_id);

-- Kütüphaneye kaydetme politikaları
drop policy if exists "saved_models_select_own" on public.saved_models;
create policy "saved_models_select_own"
  on public.saved_models for select
  to authenticated
  using (auth.uid() = user_id);

drop policy if exists "saved_models_insert_own" on public.saved_models;
create policy "saved_models_insert_own"
  on public.saved_models for insert
  to authenticated
  with check (auth.uid() = user_id);

drop policy if exists "saved_models_delete_own" on public.saved_models;
create policy "saved_models_delete_own"
  on public.saved_models for delete
  to authenticated
  using (auth.uid() = user_id);

-- 4. Atomik Beğeni ve Gönderim/İndirme Sayaç Fonksiyonları
create or replace function public.increment_model_likes(target_model_id uuid)
returns void
language sql
security definer
as $$
  update public.stl_models
  set likes_count = likes_count + 1
  where id = target_model_id and (is_public = true or owner_id = auth.uid());
$$;

create or replace function public.increment_model_downloads(target_model_id uuid)
returns void
language sql
security definer
as $$
  update public.stl_models
  set downloads_count = downloads_count + 1
  where id = target_model_id and (is_public = true or owner_id = auth.uid());
$$;
