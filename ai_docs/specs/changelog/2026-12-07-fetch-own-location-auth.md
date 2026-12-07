# 2026-12-07: Закрытие утечки точных координат через fetch_own_location

## Контекст
`public.fetch_own_location(p_profile_id)` возвращала точные `lat/lng` **любого** профиля анонимному клиенту: функция `SECURITY DEFINER`, execute был выдан `public`/`anon`, внутри не было проверки владельца. Проверено снаружи: `anon`-ключ + чужой `profile_id` → HTTP 200 и точные координаты. Это отдельный от M10 баг приватности.

## Что было сделано
1. Новая идемпотентная миграция `my-app/supabase/sql/2026-12-07-fetch-own-location-auth.sql`:
   - пересоздаёт `fetch_own_location(uuid)` с условием `l.user_id = public.current_profile_id_auth()`;
   - `revoke all ... from public, anon`, `grant execute ... to authenticated`;
   - комментарий к функции, `commit` + `notify pgrst, 'reload schema'`.
2. Клиент `libs/profile/src/lib/services/map.ts`:
   - импортирует авторизованный `supabase` (cookie-сессия) вместо `supabasePublic`;
   - `fetchOwnActiveLocation` вызывает `supabase.rpc("fetch_own_location", ...)` — запрос идёт с JWT пользователя, а не как `anon`.
3. `my-app/deploy/timeweb/deploy-app.sh`: миграция зарегистрирована сразу после `2026-12-07-map-pins-overload-fix.sql` (для будущего `RUN_MIGRATIONS=1`).
4. Подготовлена отдельная ветка `hotfix/own-location-auth` (от `bb50551` + только клиентская правка), чтобы задеплоить фикс **без** email-кода `bee2fc4`. После деплоя сервер можно вернуть на `main`.

## Что затронуто
- `my-app/supabase/sql/2026-12-07-fetch-own-location-auth.sql` — новая миграция
- `libs/profile/src/lib/services/map.ts` — `fetchOwnActiveLocation` на авторизованном клиенте
- `my-app/deploy/timeweb/deploy-app.sh` — регистрация миграции
- Функция БД: `fetch_own_location`

## Проверка
1. `anon`-ключ + чужой `profile_id` → **нет данных** (после `revoke`: permission denied/401; либо пустой массив, если execute оставить — в нашей миграции доступ закрыт).
2. `authenticated` + свой `profile_id` → одна строка с точными координатами (свой пин).
3. Браузер: после деплоя клиента свой пин на карте на месте, карта не падает.
4. `npx nx build my-app` — без ошибок.

## Порядок применения (важно)
1. Сначала задеплоить клиентскую правку (ветка `hotfix/own-location-auth`) — иначе текущий клиент ходит через `supabasePublic` (`persistSession: false`) и после SQL останется без своего пина.
2. Затем применить SQL в Supabase Studio.
3. Позже, когда email-фича будет разрешена: применить email-миграцию `2026-11-18-email-dm-once-per-unread.sql`, вернуть сервер на `main` (`git checkout main && git pull --ff-only`) и задеплоить обычным способом.

## Статус применения
SQL **применён на проде 2026-12-07** через Supabase Studio. Проверено снаружи:
- `anon` + чужой `profile_id` → **HTTP 401, code 42501 (permission denied)** — утечка точных координат закрыта;
- `fetch_map_viewport_pins` / `fetch_map_viewport_points_light` / `fetch_map_grid_clusters` → HTTP 200 (карта работает).

Клиент **задеплоен 2026-12-07** веткой `hotfix/own-location-auth` (коммит `fb10a03`: `bb50551` + только правка `map.ts`). Email-код `bee2fc4` не выкатывался, `RUN_MIGRATIONS=0`. Docker-сборка и перезапуск `app-web` успешны, health-check'и 200. После `Cmd+Shift+R` свой пин возвращается (клиент ходит с JWT). Старым открытым вкладкам нужен `Cmd+Shift+R`.

## Почему не «сначала SQL»
`supabasePublic` создан с `persistSession: false` и не отправляет JWT пользователя. После `revoke` его вызов `fetch_own_location` перестанет возвращать данные, и свой пин исчезнет до деплоя клиента. Деплой клиента первым убирает это окно.
