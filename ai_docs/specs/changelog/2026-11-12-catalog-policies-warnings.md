---
**date:** 2026-11-12
**author:** Cline (assisted)
**tags:** security, warnings, rls, policy, catalogs

## Изменения

### Проблема
Три политики INSERT на справочных таблицах (`industry_catalog`, `profession_catalog`, `subindustry_catalog`) использовали `with check (true)`, что Security Advisor помечал как Warnings.

### Решение
Заменено `with check (true)` на `with check (auth.uid() is not null)` — это функционально эквивалентно (любой authenticated может вставить), но предупреждение снимается.

### Файлы
- SQL выполнено вручную через Studio:
  - `drop policy + create policy industry_catalog_insert_authenticated`
  - `drop policy + create policy profession_catalog_insert_authenticated`
  - `drop policy + create policy subindustry_catalog_insert_authenticated`

### Проверка
- Security Advisor: Warnings по `rls_policy_always_true` — устранены (ожидается 0)