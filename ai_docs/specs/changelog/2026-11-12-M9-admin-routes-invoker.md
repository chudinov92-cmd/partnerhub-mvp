---
**date:** 2026-11-12
**author:** Cline (assisted)
**tags:** M9, security, admin, service_role, rls

## Изменения

### Проблема
Все админские API-роуты использовали `createSupabaseAdminClient()` (service_role), который обходит RLS. Несмотря на то, что проверка роли (`requireMinRole`) была на месте, service_role давал неограниченный доступ к данным в обход RLS-политик.

### Решение
В 6 админских route-файлах `createSupabaseAdminClient()` заменён на `createSupabaseRouteClient(cookieStore)` — JWT-клиент от текущей сессии. Админские RLS-политики уже настроены на `auth.uid()` и разрешают нужные операции.

**Заменены:**
- `api/admin/posts/route.ts` — UPDATE/DELETE posts, INSERT audit_log
- `api/admin/support/route.ts` — SELECT messages, chats, chat_members
- `api/admin/support/reply/route.ts` — INSERT messages, UPDATE chats, INSERT audit_log
- `api/admin/users/route.ts` — UPDATE profiles, INSERT audit_log
- `api/admin/analytics/dashboard-counts/route.ts` — count(*) из таблиц
- `_lib/supportProfile.ts` — параметр переименован в `sb`

**Оставлены на service_role (необходимо для RPC / auth.admin):**
- `analytics/activity-kpis`, `map-search`, `paywall-funnel`, `profile-demand`, `revenue` (RPC только для service_role)
- `users/purge/route.ts` (использует `admin_purge_account` RPC + `auth.admin.deleteUser`)
- `users/lookup/route.ts` (использует `auth.admin.getUserById`)

### Файлы
- `my-app/src/app/api/admin/posts/route.ts`
- `my-app/src/app/api/admin/support/route.ts`
- `my-app/src/app/api/admin/support/reply/route.ts`
- `my-app/src/app/api/admin/users/route.ts`
- `my-app/src/app/api/admin/analytics/dashboard-counts/route.ts`
- `my-app/src/app/api/admin/support/_lib/supportProfile.ts`

### Проверка
- `npx nx build my-app` — успешно