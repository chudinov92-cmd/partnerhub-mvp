---
**date:** 2026-11-12
**author:** Cline (assisted)
**tags:** M4, rls, locations, security, supabase

## Изменения

### Проблема
На `public.locations` RLS был выключен. `anon` и `authenticated` имели полные права (GRANT ALL). Любой пользователь мог изменить или удалить чужую точку на карте.

### Решение
Включён RLS на `public.locations` с минимальными грантами и 5 политиками:

**Политики:**
| Политика | Операция | Роль | Условие |
|----------|----------|------|---------|
| `locations_select_active` | SELECT | все | `is_active = true` |
| `locations_select_own` | SELECT | authenticated | `user_id = auth.uid()` |
| `locations_insert_own` | INSERT | authenticated | `user_id = auth.uid()` |
| `locations_update_own` | UPDATE | authenticated | `user_id = auth.uid()` |
| `locations_delete_own` | DELETE | authenticated | `user_id = auth.uid()` |

**Гранты:**
- `anon`: только SELECT (id, user_id, city, lat, lng, is_active)
- `authenticated`: SELECT + INSERT (user_id, lat, lng, city, is_active) + UPDATE (lat, lng, city, is_active) + DELETE

**Важно:** Точные координаты (`lat`, `lng`) по-прежнему доступны через SELECT — это временно, пока не реализован M10 (обфускация на уровне БД). Вопрос приватности координат решается отдельно в M10.

### Файлы
1. **`my-app/supabase/sql/2026-11-12-M4-rls-locations.sql`** — миграция
2. **`my-app/supabase/sql/2026-11-12-M4-rls-locations-rollback.sql`** — откат
3. **`my-app/supabase/sql/2026-11-12-security-baseline.sql`** — обновлён (добавлена секция 13)

### Анализ конфликтов со старыми миграциями
Проверены все 60+ SQL-файлов. **Конфликтов нет:**
- Ни один файл не устанавливает политики RLS на `locations`
- Ни один файл не выдаёт гранты на `locations` (кроме неявных GRANT ALL по умолчанию)
- Файлы, удаляющие строки из `locations` (DELETE), используют `service_role` или admin-клиент

### Отложено
- M10: обфускация координат на уровне БД (`lat_obf`, `lng_obf`), чтобы скрыть точные координаты от `anon`