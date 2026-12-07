# 2026-12-07: Восстановление пинов карты — дубли overload fetch_map_viewport_pins

## Контекст
После деплоя M4–M10 в проде с карты пропали HTML-пины других пользователей (десктоп и мобилка). Свой пин и голубые light points оставались видны.

Причина: в БД одновременно существовали две версии `public.fetch_map_viewport_pins` — старая с `p_own` (создаётся legacy-миграциями `2026-09-16-perf-hot-paths.sql` и `2026-09-17-fetch-map-viewport-pins-own-outside-bbox.sql`) и новая без `p_own` (M10). Новый клиент вызывает RPC без `p_own`, PostgREST не может выбрать overload и возвращает `PGRST203: Could not choose the best candidate function`. `fetchMapViewportPins` падал, `mapLocations` оставался пустым — HTML-пины не рисовались. Дополнительно light points и grid clusters в проде использовали точные `lat/lng` вместо `lat_obf/lng_obf`: M10-части RPC не были применены, а legacy-миграции пересоздавали старые версии.

## Что было сделано
1. Создана идемпотентная SQL-миграция `2026-12-07-map-pins-overload-fix.sql`:
   - удаляет зависимую `fetch_map_profiles_interested_in` и **обе** версии `fetch_map_viewport_pins` (с `p_own` и без);
   - создаёт канонические M10-RPC: `fetch_map_viewport_pins` (без `p_own`, чужие точки по `lat_obf/lng_obf`, своя — по точным), обёртку `fetch_map_profiles_interested_in`, `fetch_map_viewport_points_light`, `fetch_map_grid_clusters` — все на `lat_obf/lng_obf`, `SECURITY DEFINER`, `search_path = 'public, extensions'`;
   - выдаёт гранты `anon, authenticated`, комментарии к функциям;
   - в `DO`-блоке проверяет, что в `public` осталась ровно одна версия `fetch_map_viewport_pins`, иначе откатывает транзакцию;
   - завершается `commit` + `notify pgrst, 'reload schema'`.
2. `2026-11-12-M10-obfuscate-coords-part3a-pins-create.sql` и `part3b-pins-extras.sql` помечены шапкой `DEPRECATED/INCOMPLETE. Не запускать` со ссылкой на канонический файл (оба обрываются на середине определения и в репозитории неполные).
3. В `my-app/deploy/timeweb/deploy-app.sh` миграция зарегистрирована сразу после legacy-миграций карты (`2026-09-16-perf-hot-paths`, `2026-09-17-fetch-map-viewport-pins-own-outside-bbox`) и до `security-baseline`: повторный `RUN_MIGRATIONS=1` больше не откатывает канонические RPC.
4. Зафиксирована отдельная задача на Этап 2: `ai_docs/tasks/2026-12-07-fetch-own-location-leak.md` (утечка точных координат любого профиля через `fetch_own_location`).

## Что затронуто
- `my-app/supabase/sql/2026-12-07-map-pins-overload-fix.sql` — новая миграция
- `my-app/supabase/sql/2026-11-12-M10-obfuscate-coords-part3a-pins-create.sql` — пометка DEPRECATED
- `my-app/supabase/sql/2026-11-12-M10-obfuscate-coords-part3b-pins-extras.sql` — пометка DEPRECATED
- `my-app/deploy/timeweb/deploy-app.sh` — регистрация миграции для `RUN_MIGRATIONS=1`
- Функции БД: `fetch_map_viewport_pins`, `fetch_map_profiles_interested_in`, `fetch_map_viewport_points_light`, `fetch_map_grid_clusters`

Клиентский код **не менялся**, приложение **не пересобиралось**. Email-миграция `2026-11-18-email-dm-once-per-unread.sql` **не применялась**, коммит `bee2fc4` не тронут. Фича Free-ответов (`2026-12-07-free-dm-replies.sql`) не менялась.

## Проверка
1. В БД (psql/Studio): `select proname, pg_get_function_identity_arguments(oid) from pg_proc where proname in ('fetch_map_viewport_pins','fetch_map_profiles_interested_in','fetch_map_viewport_points_light','fetch_map_grid_clusters') order by 1;` — ровно одна строка `fetch_map_viewport_pins` без `p_own`.
2. RPC (anon-ключ):
   - `POST /rest/v1/rpc/fetch_map_viewport_pins` с bbox и `p_limit` → HTTP 200, непустой массив (ранее был HTTP 300/PGRST203);
   - `POST /rest/v1/rpc/fetch_map_profiles_interested_in` → HTTP 200;
   - `POST /rest/v1/rpc/fetch_map_viewport_points_light` и `fetch_map_grid_clusters` → HTTP 200; для одного и того же профиля `light.lat/lng` совпадают с координатами пина (обе функции теперь читают `lat_obf/lng_obf`).
3. Браузер: `/map` → пины других пользователей видны на десктопе и мобилке; на street-zoom (>= 13) рисуются HTML-пины; свой пин на месте; после `Cmd+Shift+R` поведение сохраняется.

## Статус применения
**Применено на проде 2026-12-07** через Supabase Studio SQL Editor (без запуска `deploy-app.sh`, без деплоя email-кода и без email-миграции `2026-11-18`).

Проверено снаружи (anon-ключ, bbox 57.90–58.15 / 56.05–56.50):
- `fetch_map_viewport_pins` без `p_own` — **HTTP 200, 15 строк** (до фикса был HTTP 300 / `PGRST203`);
- `fetch_map_viewport_pins` с `p_own` — **HTTP 404 / `PGRST202`** → в БД осталась ровно одна версия функции, дубль overload устранён;
- `fetch_map_viewport_points_light` — HTTP 200; координаты **15/15** общих профилей совпадают с пинами (обе RPC читают `lat_obf/lng_obf`, точные `lat/lng` не отдаются);
- `fetch_map_grid_clusters` — HTTP 200, 4 кластера;
- `fetch_map_profiles_interested_in` — HTTP 200, непустая выдача для роли «Дизайнер» (1 строка);
- `fetch_active_locations` (старый путь) — HTTP 200;
- браузер: пины других пользователей появились на карте **на десктопе и мобилке**, свой пин на месте (подтверждено пользователем).

Этап 2 (`fetch_own_location`) на момент проверки **не закрыт**: anon-ключ + чужой `profile_id` → HTTP 200, 1 строка. Задача зафиксирована отдельно.

## Follow-up (не входит в этот фикс)
- Этап 2: закрыть утечку `fetch_own_location` (SQL + клиент на авторизованный `supabase`, отдельный деплой) — см. `ai_docs/tasks/2026-12-07-fetch-own-location-leak.md`.
- Добавить в репозиторий каноническое определение `fetch_active_locations` (сейчас отсутствует).
- Показывать `mapViewportError` в `MapColumn` — сейчас ошибка загрузки пинов не отображается, из-за чего поломка была «молчаливой».
