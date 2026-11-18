---
**date:** 2026-11-12
**author:** Cline (assisted)
**tags:** security, chat, messages, blocks, rls

## Изменения

### Проблема
RLS-политика `messages_select_if_member` блокировала сообщения только в одну сторону: если **текущий пользователь** заблокировал отправителя. Если же **отправитель** заблокировал текущего — сообщения продолжали отображаться.

### Решение
В политику `messages_select_if_member` добавлена двусторонняя проверка блокировок:

```sql
not exists (
  select 1 from public.profile_blocks pb
  where (pb.owner_id = current_profile_id_auth() and pb.blocked_profile_id = messages.sender_id)
     or (pb.owner_id = messages.sender_id and pb.blocked_profile_id = current_profile_id_auth())
)
```

### Файлы
- SQL: `drop policy + create policy messages_select_if_member` (выполнено вручную через Studio)

### Проверка
- Если пользователь A заблокировал B — A не видит сообщения B (было и раньше)
- Если пользователь B заблокировал A — A теперь тоже не видит сообщения B (исправлено)