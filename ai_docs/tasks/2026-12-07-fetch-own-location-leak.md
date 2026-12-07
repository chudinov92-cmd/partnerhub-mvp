# Задача: закрыть утечку точных координат через `fetch_own_location` (Этап 2)

**Дата:** 2026-12-07
**Статус:** SQL применён и клиент задеплоен 2026-12-07 (ветка `hotfix/own-location-auth`, `fb10a03`). Утечка закрыта: anon → 401/42501. Осталось: подтвердить свой пин на карте (Cmd+Shift+R) и при включении email-фичи вернуть сервер на `main`.
**Приоритет:** высокий (приватность)
**Требует:** SQL-миграции + изменения клиента + **деплоя приложения**

## Проблема

`public.fetch_own_location(p_profile_id)` возвращает точные `lat/lng` **любого** профиля анонимному клиенту. Проверено снаружи: запрос с `anon`-ключом и чужим `profile_id` возвращает точные координаты. Функция `SECURITY DEFINER`, грант на `anon`/`public`, внутри нет проверки `p_profile_id = current_profile_id_auth()`.

`fetch_own_location` используется в `libs/profile/src/lib/services/map.ts` (`fetchOwnActiveLocation`) через `supabasePublic` — то есть роль `anon`/`authenticated` без привязки к владельцу.

## Целевое поведение

- `fetch_own_location` возвращает точку **только текущего авторизованного пользователя** (`locations.user_id = current_profile_id_auth()`).
- Грант `execute` — только `authenticated`; у `anon` и `public` доступа нет.
- Клиент вызывает RPC только авторизованным клиентом Supabase (не `supabasePublic`).

## 2.1. SQL

Идемпотентная миграция `my-app/supabase/sql/YYYY-MM-DD-fetch-own-location-auth.sql`:

```sql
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

commit;

notify pgrst, 'reload schema';
```

## 2.2. Клиент

В `libs/profile/src/lib/services/map.ts`:
- импортировать авторизованный клиент `supabase` из `@my-startup/auth` (не `supabasePublic`);
- в `fetchOwnActiveLocation` вызывать `supabase.rpc("fetch_own_location", { p_profile_id: id })`.

`fetchActiveLocations` / `fetchActiveLocationUserIds` можно оставить на `supabasePublic`, но собственный пин должен приходить через авторизованный клиент.

## Ограничения деплоя

- Деплой с `main` уедет вместе с email-коммитом `bee2fc4` (`2026-11-18-email-dm-once-per-unread`), который пользователь просил отложить. Варианты:
  1. Сначала применить email-миграцию и выкатить всё вместе (только по согласованию).
  2. Сделать отдельную ветку/хотфикс-деплой только с правкой `map.ts` (без email-кода).
- SQL-миграцию `2026-11-18-email-dm-once-per-unread.sql` в рамках этой задачи не применять без явного решения пользователя.

## Реализация (2026-12-07)

- SQL: `my-app/supabase/sql/2026-12-07-fetch-own-location-auth.sql` (владелец-only, revoke anon/public, grant authenticated).
- Клиент: `libs/profile/src/lib/services/map.ts` — `fetchOwnActiveLocation` на авторизованном `supabase` (не `supabasePublic`).
- `deploy-app.sh`: миграция зарегистрирована после map-pins фикса.
- Ветка для деплоя без email-кода: `hotfix/own-location-auth` (`bb50551` + только клиентская правка).
- Порядок: **сначала деплой ветки, затем SQL** — иначе текущий клиент (`supabasePublic`, `persistSession: false`) останется без своего пина.

## Проверка

1. До деплоя: `anon`-ключ + чужой `profile_id` → **нет данных**. В текущей реализации execute у `anon` отозван, поэтому ожидается `permission denied for function` (HTTP 401), а не пустой массив — это нормально и строже.
2. `authenticated` без JWT (anon) на `fetch_own_location` → ошибка доступа (`permission denied for function`).
3. После деплоя приложения: свой пин на карте на месте (точные координаты), карта не падает.
4. `npx nx build my-app` — без ошибок.

## Ссылки

- `ai_docs/specs/changelog/2026-12-07-map-pins-overload-fix.md` — Этап 1 (пины, overload).
- `ai_docs/specs/decision-log.md` — запись от 2026-12-07 про канонические M10-RPC.
