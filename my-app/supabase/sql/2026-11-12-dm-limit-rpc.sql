-- =============================================================================
-- DM лимит: проверка на сервере (больше не только на клиенте)
-- =============================================================================
-- Создаёт функцию check_dm_daily_limit, которая возвращает true, если
-- текущий пользователь не превысил лимит уникальных собеседников за сутки.
-- Используется в ensure_private_chat (M6+).
-- =============================================================================

begin;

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
    select
      case
        when public.profile_has_paid_subscription(me.id) then
          (select subscription_plan from public.profiles where id = me.id)
        else 'free'
      end as plan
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
  'Проверка лимита уникальных собеседников за сегодня';

commit;

notify pgrst, 'reload schema';