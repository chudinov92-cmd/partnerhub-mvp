-- =============================================================================
-- Этап 2: закрыть утечку точных координат через fetch_own_location
-- =============================================================================
-- Проблема: fetch_own_location(p_profile_id) возвращала точные lat/lng любого
-- профиля анонимному клиенту (SECURITY DEFINER + грант anon/public, без
-- проверки владельца).
--
-- Решение: функция отдаёт точку только текущему авторизованному пользователю
-- (locations.user_id = current_profile_id_auth()). Execute — только authenticated.
--
-- Требует деплоя клиента (map.ts переходит на авторизованный supabase).
-- Порядок: сначала деплой клиента, затем эта миграция (иначе свой пин
-- временно пропадёт, пока клиент ходит через supabasePublic/anon).
-- =============================================================================

begin;

drop function if exists public.fetch_own_location(uuid);

create function public.fetch_own_location(p_profile_id uuid)
returns table (
  id uuid,
  user_id uuid,
  lat double precision,
  lng double precision,
  city text,
  is_active boolean
)
language sql
stable
security definer
set search_path = 'public'
as $$
  select l.id, l.user_id, l.lat, l.lng, l.city, l.is_active
  from public.locations l
  where l.is_active = true
    and l.user_id = p_profile_id
    and l.user_id = public.current_profile_id_auth()
  limit 1;
$$;

revoke all on function public.fetch_own_location(uuid) from public, anon;
grant execute on function public.fetch_own_location(uuid) to authenticated;

comment on function public.fetch_own_location(uuid) is
  'Точная точка только текущего авторизованного пользователя; anon доступа не имеет';

commit;

notify pgrst, 'reload schema';
