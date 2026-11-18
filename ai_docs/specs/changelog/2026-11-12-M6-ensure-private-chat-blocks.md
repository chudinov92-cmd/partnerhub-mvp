---
**date:** 2026-11-12
**author:** Cline (assisted)
**tags:** M6, security, chat, blocks, rpc

## Изменения

### Проблема
Функция `ensure_private_chat` (`SECURITY DEFINER`) не проверяла блокировки (`profile_blocks`) перед созданием чата. Заблокированный пользователь мог инициировать диалог, обходя UI-ограничения.

### Решение
Добавлена проверка `profile_blocks` в обе стороны сразу после валидации `peer_profile_id`:

```sql
if exists (
  select 1 from public.profile_blocks
  where (owner_id = v_me and blocked_profile_id = p_peer_profile_id)
     or (owner_id = p_peer_profile_id and blocked_profile_id = v_me)
) then
  raise exception 'blocked';
end if;
```

Ошибка `blocked` перехватывается на клиенте через `mapChatErrorMessage` и отображается пользователю как «Не удалось открыть диалог: пользователь заблокирован.»

### Файлы
1. **`my-app/supabase/sql/2026-11-12-M6-ensure-private-chat-blocks.sql`** — миграция (полный `create or replace function`)
2. **`my-app/supabase/sql/2026-11-12-M6-ensure-private-chat-blocks-rollback.sql`** — откат (дословно предыдущее тело функции)
3. **`libs/chat/src/lib/support.ts`** — добавлен код `blocked` в `CHAT_ERROR_MESSAGES`

### Проверка
- Сборка: ✅ `npx nx build my-app`
- Откат: полный SQL, без пометок «взять из резервной копии»

### Важно
- `security-baseline.sql` НЕ требует обновления — он управляет только грантами (revoke/grant execute), а не телом функции
- Перед применением миграции нужно убедиться, что текущее тело функции совпадает с откатом (проверено через `pg_get_functiondef`)