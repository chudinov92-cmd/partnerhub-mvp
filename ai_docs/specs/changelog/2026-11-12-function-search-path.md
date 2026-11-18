---
**date:** 2026-11-12
**author:** Cline (assisted)
**tags:** security, functions, search_path, warnings

## Изменения

### Проблема
16 функций в базе не имели `set search_path`, что создавало риск подмены объектов через другие схемы (Security Advisor Warnings).

### Решение
Для каждой функции выполнен `alter function ... security definer set search_path = public;`, что фиксирует порядок поиска объектов и предотвращает атаки через схемы.

**Затронутые функции (16 шт):**
- Админские проверки ролей: `admin_role_auth`, `is_admin_auth`, `is_moderator_auth`, `is_super_admin_auth`, `is_support_auth`
- Триггеры: `trg_posts_set_edited_at`, `trg_messages_set_edited_at`, `trg_profession_catalog_set_label_key`
- Хелперы: `set_updated_at`, `profile_work_bump_profile_content_updated_at`, `profiles_bump_content_updated_at`, `sync_is_pro_from_subscription_plan`, `touch_pioneer_promo_settings`
- Функции карты: `profile_effective_plan_rank`, `profile_interested_in_exact`, `profile_is_active_pro`

### Проверка
- Security Advisor: Warnings по `function_search_path_mutable` — устранены (ожидается 0)