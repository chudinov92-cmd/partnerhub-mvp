-- =============================================================================
-- Free: ответы на входящие личные сообщения
-- =============================================================================
-- Правило:
--   Free может отправлять сообщение в личный чат, только если собеседник уже
--   написал хотя бы одно сообщение. Новый диалог первым начать нельзя.
--   Чат поддержки — исключение (доступен на любом тарифе).
--   Pro / Pro+ — без изменений.
--
-- Проверка выполняется на уровне БД (RLS), поэтому её нельзя обойти прямым
-- INSERT через PostgREST. API /api/chat/send-message дополнительно вызывает
-- can_send_dm_in_chat(), чтобы вернуть понятную ошибку.
--
-- Запуск (self-hosted Timeweb):
--   docker exec -i supabase-db psql -U supabase_admin -d postgres \
--     < /root/zeip/my-app/supabase/sql/2026-12-07-free-dm-replies.sql
-- =============================================================================

begin;

-- -----------------------------------------------------------------------------
-- 1. Может ли текущий пользователь отправить сообщение в чат
-- -----------------------------------------------------------------------------
create or replace function public.can_send_dm_in_chat(p_chat_id uuid)
returns boolean
language sql
stable
security definer
set search_path = 'public'
as $function$
  with me as (
    select id from public.profiles where auth_user_id = auth.uid()
  )
  select case
    when not exists (select 1 from me) then false
    -- Платный активный тариф: можно писать (лимиты собеседников — на клиенте/API)
    when public.profile_subscription_plan((select id from me)) <> 'free' then true
    -- Чат поддержки: доступен всем тарифам
    when exists (
      select 1
      from public.chat_members cm
      join public.profiles p on p.id = cm.user_id
      where cm.chat_id = p_chat_id
        and p.auth_user_id = 'd469c17a-4756-45a3-a1a6-0487b7a8a7e0'::uuid
    ) then true
    -- Free: только ответ на входящее сообщение в этом чате
    else exists (
      select 1
      from public.messages m
      where m.chat_id = p_chat_id
        and m.sender_id <> (select id from me)
    )
  end;
$function$;

comment on function public.can_send_dm_in_chat(uuid) is
  'Free: отправка в ЛС только при наличии входящего сообщения; оплаченные тарифы и поддержка — без ограничений';

grant execute on function public.can_send_dm_in_chat(uuid) to authenticated;

-- -----------------------------------------------------------------------------
-- 2. RLS: INSERT в messages — добавляем проверку тарифа
-- -----------------------------------------------------------------------------
drop policy if exists messages_insert_member_not_blocked on public.messages;
create policy messages_insert_member_not_blocked
  on public.messages
  for insert
  to authenticated
  with check (
    sender_id = public.current_profile_id_auth()
    and public.user_is_member_of_chat(chat_id)
    and public.can_send_dm_in_chat(chat_id)
    and exists (
      select 1 from public.profiles p
      where p.id = messages.sender_id
        and coalesce(p.is_blocked, false) = false
    )
    and not exists (
      select 1 from public.chat_members cm
      where cm.chat_id = messages.chat_id
        and cm.user_id <> messages.sender_id
        and public.is_blocked_pair(cm.user_id, messages.sender_id)
    )
  );

-- -----------------------------------------------------------------------------
-- 3. RLS: UPDATE своих messages — та же проверка
--    (иначе Free мог бы «переписать» старое сообщение вместо ответа)
-- -----------------------------------------------------------------------------
drop policy if exists messages_update_own on public.messages;
create policy messages_update_own
  on public.messages
  for update
  to authenticated
  using (sender_id = public.current_profile_id_auth())
  with check (
    sender_id = public.current_profile_id_auth()
    and public.user_is_member_of_chat(chat_id)
    and public.can_send_dm_in_chat(chat_id)
  );

-- -----------------------------------------------------------------------------
-- 4. ensure_private_chat: Free не может создать новый чат (кроме поддержки)
-- -----------------------------------------------------------------------------
create or replace function public.ensure_private_chat(p_peer_profile_id uuid)
 returns uuid
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_me uuid;
  v_chat_id uuid;
begin
  select id into v_me from public.profiles where auth_user_id = auth.uid();
  if v_me is null then
    raise exception 'not_authorized';
  end if;

  if p_peer_profile_id is null or p_peer_profile_id = v_me then
    raise exception 'invalid_peer';
  end if;

  if not exists (select 1 from public.profiles where id = p_peer_profile_id) then
    raise exception 'peer_not_found';
  end if;

  -- M6: проверка блокировок в обе стороны
  if exists (
    select 1 from public.profile_blocks
    where (owner_id = v_me and blocked_profile_id = p_peer_profile_id)
       or (owner_id = p_peer_profile_id and blocked_profile_id = v_me)
  ) then
    raise exception 'blocked';
  end if;

  select cm1.chat_id into v_chat_id
  from public.chat_members cm1
  inner join public.chat_members cm2 on cm2.chat_id = cm1.chat_id
  inner join public.chats c on c.id = cm1.chat_id
  left join lateral (
    select max(m.created_at) as last_at
    from public.messages m
    where m.chat_id = cm1.chat_id
  ) lm on true
  where cm1.user_id = v_me
    and cm2.user_id = p_peer_profile_id
    and coalesce(c.is_group, false) = false
  order by lm.last_at desc nulls last, cm1.chat_id
  limit 1;

  if v_chat_id is not null then
    return v_chat_id;
  end if;

  -- Free: новый диалог можно начать только с поддержкой
  if public.profile_subscription_plan(v_me) = 'free'
     and not exists (
       select 1 from public.profiles p
       where p.id = p_peer_profile_id
         and p.auth_user_id = 'd469c17a-4756-45a3-a1a6-0487b7a8a7e0'::uuid
     )
  then
    raise exception 'dm_initiation_not_available';
  end if;

  insert into public.chats (is_group, title, created_by)
  values (false, null, v_me)
  returning id into v_chat_id;

  insert into public.chat_members (chat_id, user_id)
  values
    (v_chat_id, v_me),
    (v_chat_id, p_peer_profile_id);

  return v_chat_id;
end;
$function$;

grant execute on function public.ensure_private_chat(uuid) to authenticated;

comment on function public.ensure_private_chat(uuid) is
  'Найти или создать личный чат с p_peer_profile_id; M6: проверяет блокировки; Free: новый чат только с поддержкой';


-- -----------------------------------------------------------------------------
-- 5. check_dm_daily_limit: эффективный тариф вместо «когда-либо платил»
-- -----------------------------------------------------------------------------
create or replace function public.check_dm_daily_limit()
returns boolean
language sql
stable
security definer
set search_path = 'public'
as $function$
  with me as (
    select id from public.profiles where auth_user_id = auth.uid()
  ),
  my_plan as (
    select public.profile_subscription_plan(me.id) as plan
    from me
  ),
  partners_today as (
    select count(distinct cm2.user_id) as cnt
    from public.messages m
    join public.chat_members cm1 on cm1.chat_id = m.chat_id and cm1.user_id = (select id from me)
    join public.chat_members cm2 on cm2.chat_id = m.chat_id and cm2.user_id <> (select id from me)
    where m.sender_id = (select id from me)
      and m.created_at >= date_trunc('day', now())
  )
  select
    case
      when (select plan from my_plan) = 'pro_plus' then (select cnt from partners_today) < 30
      when (select plan from my_plan) = 'pro' then (select cnt from partners_today) < 10
      else false
    end;
$function$;

grant execute on function public.check_dm_daily_limit() to authenticated;

comment on function public.check_dm_daily_limit() is
  'Проверка лимита уникальных собеседников за сегодня (активный тариф)';

commit;

notify pgrst, 'reload schema';

