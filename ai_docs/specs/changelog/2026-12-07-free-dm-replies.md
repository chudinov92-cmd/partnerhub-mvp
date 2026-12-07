# 2026-12-07: Free — ответы на входящие личные сообщения

## Контекст
На тарифе Free личные сообщения были полностью закрыты. Платный пользователь мог написать Free-пользователю, но получить ответ не мог — диалог обрывался. Нужно было разрешить Free отвечать на входящие, сохранив монетизацию: первым писать должен платный пользователь.

## Что было сделано
1. Правило: Free может писать в личный чат, где собеседник уже написал хотя бы одно сообщение; сообщения в таком диалоге не ограничены; новый диалог первым — нельзя.
2. `libs/subscription`: добавлена функция `canSendInDirectChat()`, обновлены `FREE_PLAN_FEATURES` / `PRO_PLAN_FEATURES` / `PRO_PLUS_PLAN_FEATURES`, юнит-тесты.
3. Клиент: `useMapPageController` считает `canSendInActiveChat` (есть входящее), `useChatHandlers` пропускает отправку в такой диалог и больше не блокирует открытие существующего чата из профиля. Для Free без известного `chatId` сначала вызывается `ensure_private_chat`; paywall показывается только если сервер подтвердил, что диалога нет (это же чинит открытие чата из email/push до загрузки списка чатов). `useMapEffects` (`?write=`) открывает чат через `openChatWithProfile`.
4. `ChatDialog`: composer доступен при входящем; обновлена янтарная плашка и пустое состояние; проп переименован в `canSendInActiveChat`.
5. Сервер: миграция `2026-12-07-free-dm-replies.sql` — `can_send_dm_in_chat()`, RLS на INSERT/UPDATE `messages`, запрет нового чата для Free в `ensure_private_chat`, актуализация `check_dm_daily_limit()`; rollback рядом. Миграция зарегистрирована в `deploy-app.sh` перед security-baseline.
6. API `/api/chat/send-message`: предпроверка `can_send_dm_in_chat` → 403 с понятным текстом.
7. Тексты: `PaywallDrawer`, `paywallIntent`, `SubscriptionPlansView`, `settings`, `profile`, лендинг и `/subscription` (через константы).
8. Публичная оферта: п. 2.7 (Free) и уточнение в п. 3.2.
9. Документация OpenSpec обновлена.
10. Попутно исправлена существовавшая ошибка сборки в `libs/map-ui` (`PartnerMap.tsx`): удалена осиротевшая ссылка на `obfByUserId` — после M10 координаты уже обфусцированы на стороне БД, используются `row.pt.lat/lng`.

## Что затронуто
- `libs/subscription/src/lib/subscriptionPlans.ts`, `subscriptionPlans.test.ts`, `src/index.ts`
- `my-app/src/app/map/hooks/useMapPageController.ts`, `useChatHandlers.ts`, `useMapEffects.ts`
- `my-app/src/app/map/page.tsx`
- `libs/chat/src/lib/components/ChatDialog.tsx`, `ChatsColumn.tsx`, `chatWindows.types.ts`
- `my-app/src/app/api/chat/send-message/route.ts`
- `my-app/supabase/sql/2026-12-07-free-dm-replies.sql` (+ rollback)
- `my-app/deploy/timeweb/deploy-app.sh` (регистрация миграции)
- `my-app/src/data/legal/oferta.json`, `my-app/src/app/terms/*`
- `libs/map-ui/src/lib/components/PartnerMap.tsx` (фикс сборки: `obfByUserId`)
- `ai_docs/specs/business-logic.md`, `ai_docs/devel/features/subscription-pro.md`, `subscription-paid-access.md`, `ai_docs/devel/screens/private-chat.md`

## Проверка
1. `npx nx test subscription` — тесты `canSendInDirectChat`.
2. `npx nx build my-app` — без ошибок.
3. SQL: накатить `2026-12-07-free-dm-replies.sql` на тестовую БД.
4. Сценарии: Free + входящее → отправка; Free без чата → paywall; Free в чате без входящих → 403/RLS; поддержка → работает; Pro/Pro+ — без изменений; прямой REST INSERT от Free без входящего — блокируется.
