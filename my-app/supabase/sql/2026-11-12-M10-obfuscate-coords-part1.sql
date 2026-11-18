-- =============================================================================
-- M10: Обфускация координат на уровне БД (lat_obf / lng_obf)
-- =============================================================================
-- Проблема: точные координаты (lat/lng) видны всем через SELECT и RPC.
-- Обфускация только на клиенте — через REST API можно получить точные.
-- =============================================================================
-- Решение:
--   1. Колонки lat_obf, lng_obf в locations
--   2. Триггер before insert or update of lat, lng, user_id
--   3. Все RPC-функции карты переходят на lat_obf/lng_obf
--   4. Своя точка возвращается с точными координатами
--   5. Соль в public.app_config (key = 'location_obf_salt')
-- =============================================================================
-- ВНИМАНИЕ: Перед применением нужно вставить соль:
--   insert into public.app_config (key, value)
--   values ('location_obf_salt', '<сгенерированный-uuid>')
--   on conflict (key) do nothing;
-- =============================================================================
-- Применять одним блоком. Откат — отдельный файл.
-- =============================================================================

begin;

-- =============================================================================
-- 1. Добавить колонки lat_obf, lng_obf
-- =============================================================================
alter table public.locations
  add column if not exists lat_obf double precision,
  add column if not exists lng_obf double precision;

-- =============================================================================
-- 2. Индекс для обфусцированных координат (только активные)
-- =============================================================================
create index if not exists idx_locations_active_obf
  on public.locations (lat_obf, lng_obf)
  where is_active = true and lat_obf is not null;

-- =============================================================================
-- 3. Триггерная функция: вычисляет lat_obf/lng_obf
-- =============================================================================
create or replace function public.trg_locations_obfuscate_coords()
returns trigger
language plpgsql
security definer
set search_path = 'public, extensions'
as $$
declare
  v_salt text;
  v_hash text;
  v_seed bigint;
  v_seed2 bigint;
  v_angle double precision;
  v_dist_m double precision;
  v_dlat double precision;
  v_dlng double precision;
begin
  -- Получаем соль
  select value into v_salt
  from public.app_config
  where key = 'location_obf_salt';

  -- Если соль пустая — обнуляем обфусцированные координаты (fail closed)
  if v_salt is null or v_salt = '' then
    new.lat_obf := null;
    new.lng_obf := null;
    return new;
  end if;

  -- Вычисляем детерминированный хеш от соль + user_id
  v_hash := encode(
    extensions.digest(v_salt || new.user_id::text, 'sha256'),
    'hex'
  );

  -- Первые 8 символов hex -> bigint (32 бита) для угла
  v_seed := ('x' || substr(v_hash, 1, 8))::bit(32)::bigint;
  -- Следующие 8 символов hex -> bigint для дистанции
  v_seed2 := ('x' || substr(v_hash, 9, 8))::bit(32)::bigint;

  -- Угол: 0–360 градусов
  v_angle := abs(v_seed) % 360;

  -- Радиус: 100–300 метров
  v_dist_m := 100.0 + (abs(v_seed2) % 201)::double precision;

  -- Смещение в градусах (1° широты ≈ 111320 м)
  -- Для долготы используем cos(55°) — средняя широта РФ
  v_dlat := v_dist_m / 111320.0;
  v_dlng := v_dist_m / (111320.0 * cos(radians(55.0)));

  new.lat_obf := new.lat + v_dlat * cos(radians(v_angle));
  new.lng_obf := new.lng + v_dlng * sin(radians(v_angle));

  return new;
end;
$$;

comment on function public.trg_locations_obfuscate_coords() is
  'M10: вычисляет det-обфусцированные координаты (lat_obf/lng_obf) от соли и user_id';

-- =============================================================================
-- 4. Триггер на INSERT и UPDATE of lat, lng, user_id
-- =============================================================================
drop trigger if exists trg_locations_obfuscate_coords on public.locations;
create trigger trg_locations_obfuscate_coords
  before insert or update of lat, lng, user_id
  on public.locations
  for each row
  execute function public.trg_locations_obfuscate_coords();

-- =============================================================================
-- 5. Backfill: обновить существующие строки (чтобы сработал триггер)
-- =============================================================================
update public.locations
set lat = lat
where lat_obf is null and lat is not null;

commit;

notify pgrst, 'reload schema';