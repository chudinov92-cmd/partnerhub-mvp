---
**date:** 2026-11-12
**author:** Cline (assisted)
**tags:** M10, security, privacy, map, obfuscation, rpc, locations

## Изменения

### Проблема
Точные координаты (`lat`/`lng`) из таблицы `locations` были доступны всем через SELECT и RPC-функции карты. Обфускация делалась только на клиенте (`geoPrivacy.ts`), а через REST API можно было получить точные координаты.

### Решение

**1. Колонки `lat_obf`, `lng_obf` + триггер:**
- Добавлены колонки `lat_obf`, `lng_obf` в `public.locations`
- Создан индекс `idx_locations_active_obf`
- Создана триггерная функция `trg_locations_obfuscate_coords` (BEFORE INSERT OR UPDATE of lat, lng, user_id)
- Смещение: `extensions.digest(соль || user_id::text, 'sha256')`, радиус 100–300 м, угол 0–360°
- Соль хранится в `public.app_config` (`key = 'location_obf_salt'`), пустая соль → `lat_obf`/`lng_obf` = null (fail closed)
- Выполнен backfill существующих строк

**2. RPC-функции карты (4 шт) переписаны:**
- `fetch_map_grid_clusters` — bbox по `lat_obf`/`lng_obf`
- `fetch_map_viewport_points_light` — возвращает `lat_obf`/`lng_obf`
- `fetch_map_viewport_pins` — для чужих точек `lat_obf`/`lng_obf`, для своей — точные `lat`/`lng`; `p_own` убран, «я» = `current_profile_id_auth()`
- `fetch_map_profiles_interested_in` — вызывает обновлённый `fetch_map_viewport_pins`
- Все функции: `SECURITY DEFINER`, `set search_path = 'public, extensions'`

**3. Новые RPC:**
- `fetch_own_location(uuid)` — своя точка с точными координатами
- `fetch_active_locations(int)` — список активных точек с обфусцированными координатами

**4. Клиентские изменения:**
- `viewport.ts` — убран `p_own` из вызовов `fetch_map_viewport_pins` и `loadMapViewportData`
- `map.ts` — `fetchActiveLocations` и `fetchOwnActiveLocation` через RPC вместо прямого чтения таблицы
- `useMapViewport.ts` — убран `ownProfileId` из параметров `loadMapViewportData`
- `PartnerMap.tsx` — удалена клиентская обфускация `obfuscateLatLngWithinRadius`

**5. Удалена старая политика:**
- `drop policy locations_select_active` (anon больше не читает координаты через прямые SELECT)

### Файлы
- `my-app/supabase/sql/2026-11-12-M10-obfuscate-coords-part1.sql` — колонки, триггер, backfill
- `my-app/supabase/sql/2026-11-12-M10-obfuscate-coords-part2-rpc1.sql` — fetch_map_grid_clusters
- `my-app/supabase/sql/2026-11-12-M10-obfuscate-coords-part2b-rpc2.sql` — fetch_map_viewport_points_light
- `my-app/supabase/sql/2026-11-12-M10-obfuscate-coords-part3a-pins-create.sql` — fetch_map_viewport_pins (часть 1)
- `my-app/supabase/sql/2026-11-12-M10-obfuscate-coords-part3b-pins-extras.sql` — fetch_map_viewport_pins (часть 2)
- `libs/profile/src/lib/services/viewport.ts` — клиентские изменения
- `libs/profile/src/lib/services/map.ts` — клиентские изменения
- `libs/map-ui/src/lib/components/PartnerMap.tsx` — клиентские изменения
- `my-app/src/app/map/hooks/useMapViewport.ts` — клиентские изменения

### Проверка
- `npx nx build my-app` — успешно
- `lat_obf`, `lng_obf` заполнены для всех существующих строк (проверено SELECT)
- Security Advisor: Errors пуста

### Важно
- Соль `location_obf_salt` задаётся один раз. При утечке — сменить, но это изменит позиции всех пинов.
- Координаты `lat_obf`/`lng_obf` видны в ответах RPC — это обфусцированные значения, безопасно для публичного показа.
- Своя точка (`fetch_own_location`) возвращает точные `lat`/`lng` — это нормально, так как пользователь видит свой собственный пин.