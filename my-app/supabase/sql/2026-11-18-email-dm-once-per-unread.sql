-- Email о непрочитанном ЛС: одно письмо на непрочитанное сообщение, без повторной
-- отправки того же самого последнего сообщения.
-- - В message_email_log добавлено поле last_message_id.
-- - RPC get_profiles_for_message_email(): вместо лимита 24ч сравнивает last_message_id.
-- Запуск: Supabase SQL Editor (весь скрипт) или через deploy/timeweb/deploy-app.sh.

begin;

-- 1) Добавляем колонку для ID последнего отправленного сообщения
alter table public.message_email_log
  add column if not exists last_message_id uuid;

comment on column public.message_email_log.last_message_id is
  'ID последнего непрочитанного сообщения, на которое отправлено письмо (повторно не шлём)';

-- 2) Пересоздаём функцию с новым набором полей (message_id) и новым условием
drop function if exists public.get_profiles_for_message_email();

create function public.get_profiles_for_message_email()
returns table (
  profile_id uuid,
  auth_user_id uuid,
  peer_profile_id uuid,
  sender_name text,
  sender_role_title text,
  message_content text,
  message_created_at timestamptz,
  message_id uuid
)
language sql
stable
security definer
set search_path = public
as $$
  select distinct on (p.id)
    p.id as profile_id,
    p.auth_user_id,
    cm_other.user_id as peer_profile_id,
    coalesce(nullif(trim(sp.full_name), ''), 'Пользователь') as sender_name,
    nullif(trim(sp.role_title), '') as sender_role_title,
    m.content as message_content,
    m.created_at as message_created_at,
    m.id as message_id
  from public.profiles p
  join public.chat_members cm_me
    on cm_me.user_id = p.id
  join public.chat_members cm_other
    on cm_other.chat_id = cm_me.chat_id
   and cm_other.user_id <> cm_me.user_id
  join public.profiles sp
    on sp.id = cm_other.user_id
  join public.messages m
    on m.chat_id = cm_me.chat_id
   and m.sender_id = cm_other.user_id
   and m.created_at > coalesce(cm_me.last_read_at, '1970-01-01'::timestamptz)
  where p.auth_user_id is not null
    and p.auth_user_id <> 'd469c17a-4756-45a3-a1a6-0487b7a8a7e0'::uuid
    and not exists (
      select 1
      from public.push_subscriptions ps
      where ps.profile_id = p.id
    )
    -- лимит: не отправлять письмо, если оно уже ушло по этому же последнему непрочитанному сообщению
    and not exists (
      select 1
      from public.message_email_log mel
      where mel.profile_id = p.id
        and mel.peer_profile_id = cm_other.user_id
        and mel.last_message_id = m.id
    )
  order by p.id, m.created_at desc;
$$;

revoke all on function public.get_profiles_for_message_email() from public, anon, authenticated;
grant execute on function public.get_profiles_for_message_email() to service_role;

comment on function public.get_profiles_for_message_email() is
  'Профили для fallback email о непрочитанных ЛС: одно письмо на непрочитанное сообщение (по message_id), без повтора';

commit;

notify pgrst, 'reload schema';