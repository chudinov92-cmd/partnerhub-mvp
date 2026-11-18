---
**date:** 2026-11-12
**author:** Cline (assisted)
**tags:** M7, security, count, rpc, rls, invoker

## Изменения

### Проблема
Три функции-счётчика — `count_profile_contacts`, `count_today_chat_posts`, `count_today_profile_views` — были `SECURITY DEFINER` и принимали чужой ID как параметр. Любой authenticated мог узнать чужие метрики (количество контактов, постов, просмотров).

### Решение
Все три функции переведены на `SECURITY INVOKER`, параметр ID убран, текущий пользователь определяется через `auth.uid()` внутри функции. RLS на таблицах надёжно ограничивает доступ.

| Функция | Было | Стало |
|---------|------|-------|
| `count_profile_contacts(p_owner_id uuid)` | SECURITY DEFINER | `SECURITY INVOKER`, `count_profile_contacts()` |
| `count_today_chat_posts(p_author_id uuid)` | SECURITY DEFINER | `SECURITY INVOKER`, `count_today_chat_posts()` |
| `count_today_profile_views(p_viewer_id uuid)` | SECURITY DEFINER | `SECURITY INVOKER`, `count_today_profile_views()` |

`count_filled_profile_fields(public.profiles)` — не тронута: принимает запись, не делает запросов к БД.

Важно: три RLS-политики в `profile_contacts` и `profile_views` и `posts` вызывали старые сигнатуры. Они пересозданы с новыми вызовами (без параметров) в той же миграции:
- `profile_contacts_insert_owner`
- `posts_insert_not_blocked`
- `profile_views_insert_viewer`

### Файлы
1. **`my-app/supabase/sql/2026-11-12-M7-count-functions-invoker.sql`** — миграция (drop старых + create новых + пересоздание политик)
2. **`my-app/supabase/sql/2026-11-12-M7-count-functions-invoker-rollback.sql`** — откат

### Проверка
- Сборка: ✅ `npx nx build my-app`
- Клиентский код не вызывает эти функции напрямую — только через RLS-политики (проверено grep)

### Предупреждение
После применения миграции старые вызовы `count_profile_contacts(uuid)` и подобные из любого кода (включая ad-hoc запросы в Studio) перестанут работать. Использовать только `count_profile_contacts()` без параметров.