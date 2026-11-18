-- =============================================================================
-- M4: RLS на public.locations
-- =============================================================================
-- Проблема: RLS выключен, anon и authenticated имеют полные права.
-- Любой может изменить/удалить чужую точку на карте.
-- =============================================================================
-- Целевое состояние:
--   - RLS включён
--   - Анонимные пользователи: только SELECT активных точек (для карты)
--   - Авторизованные пользователи: SELECT всех своих точек,
--     INSERT своей точки, UPDATE своей точки, DELETE своей точки
--   - Никто не может трогать чужие точки
-- =============================================================================
-- Применять вручную через Supabase Studio (SQL Editor).
-- В deploy-app.sh НЕ добавлять.
-- =============================================================================

begin;

-- =============================================================================
-- 1. Отозвать все существующие права
-- =============================================================================
revoke all on table public.locations from public, anon, authenticated;

-- =============================================================================
-- 2. Grants: минимальные права по операциям
-- =============================================================================

-- anon: только SELECT для карты (без точных координат)
grant select (id, user_id, city, lat, lng, is_active)
  on table public.locations to anon;

-- authenticated: SELECT + INSERT своей строки + UPDATE своих полей + DELETE своей строки
grant select (id, user_id, city, lat, lng, is_active)
  on table public.locations to authenticated;
grant insert (user_id, lat, lng, city, is_active)
  on table public.locations to authenticated;
grant update (lat, lng, city, is_active)
  on table public.locations to authenticated;
grant delete
  on table public.locations to authenticated;

-- =============================================================================
-- 3. Политики RLS
-- =============================================================================

-- 3.1. SELECT: видимые (активные) точки на карте — для всех
drop policy if exists locations_select_active on public.locations;
create policy locations_select_active
  on public.locations
  for select
  using (
    is_active = true
  );

-- 3.2. SELECT: своя строка — для authenticated
drop policy if exists locations_select_own on public.locations;
create policy locations_select_own
  on public.locations
  for select
  to authenticated
  using (
    user_id = auth.uid()
  );

-- 3.3. INSERT: только своя строка
drop policy if exists locations_insert_own on public.locations;
create policy locations_insert_own
  on public.locations
  for insert
  to authenticated
  with check (
    user_id = auth.uid()
  );

-- 3.4. UPDATE: только свою строку
drop policy if exists locations_update_own on public.locations;
create policy locations_update_own
  on public.locations
  for update
  to authenticated
  using (
    user_id = auth.uid()
  )
  with check (
    user_id = auth.uid()
  );

-- 3.5. DELETE: только свою строку
drop policy if exists locations_delete_own on public.locations;
create policy locations_delete_own
  on public.locations
  for delete
  to authenticated
  using (
    user_id = auth.uid()
  );

-- =============================================================================
-- 4. Включить RLS
-- =============================================================================
alter table public.locations enable row level security;

commit;

notify pgrst, 'reload schema';