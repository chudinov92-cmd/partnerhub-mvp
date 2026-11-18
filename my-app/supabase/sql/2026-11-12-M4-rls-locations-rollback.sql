-- =============================================================================
-- M4: ОТКАТ — RLS на public.locations
-- =============================================================================
-- Возвращает исходное состояние: RLS выключен, все права у anon и authenticated.
-- =============================================================================

begin;

-- =============================================================================
-- 1. Удалить политики
-- =============================================================================
drop policy if exists locations_select_active on public.locations;
drop policy if exists locations_select_own on public.locations;
drop policy if exists locations_insert_own on public.locations;
drop policy if exists locations_update_own on public.locations;
drop policy if exists locations_delete_own on public.locations;

-- =============================================================================
-- 2. Отключить RLS
-- =============================================================================
alter table public.locations disable row level security;

-- =============================================================================
-- 3. Вернуть исходные гранты (все права у anon и authenticated)
-- =============================================================================
revoke all on table public.locations from public, anon, authenticated;
grant all on table public.locations to anon, authenticated;

commit;

notify pgrst, 'reload schema';