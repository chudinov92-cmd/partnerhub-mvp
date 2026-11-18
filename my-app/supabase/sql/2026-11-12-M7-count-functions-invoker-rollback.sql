-- =============================================================================
-- M7: ОТКАТ — count_* функции (возврат к SECURITY DEFINER с параметрами)
-- =============================================================================
-- Восстанавливает исходные сигнатуры и тела.
-- =============================================================================

begin;

-- =============================================================================
-- 1. count_profile_contacts (uuid) — SECURITY DEFINER
-- =============================================================================
drop function if exists public.count_profile_contacts();

create or replace function public.count_profile_contacts(p_owner_id uuid)
 returns integer
 language sql
 stable
 security definer
 set search_path = 'public'
as $function$
  select count(*)::integer
  from public.profile_contacts pc
  where pc.owner_id = p_owner_id;
$function$;

grant execute on function public.count_profile_contacts(uuid) to authenticated;

comment on function public.count_profile_contacts(uuid) is
  'Количество контактов пользователя p_owner_id';

-- =============================================================================
-- 2. count_today_chat_posts (uuid) — SECURITY DEFINER
-- =============================================================================
drop function if exists public.count_today_chat_posts();

create or replace function public.count_today_chat_posts(p_author_id uuid)
 returns integer
 language sql
 stable
 security definer
 set search_path = 'public'
as $function$
  select count(*)::integer
  from public.posts po
  where po.author_id = p_author_id
    and po.created_at >= date_trunc('day', now());
$function$;

grant execute on function public.count_today_chat_posts(uuid) to authenticated;

comment on function public.count_today_chat_posts(uuid) is
  'Количество сообщений в общем чате за сегодня пользователя p_author_id';

-- =============================================================================
-- 3. count_today_profile_views (uuid) — SECURITY DEFINER
-- =============================================================================
drop function if exists public.count_today_profile_views();

create or replace function public.count_today_profile_views(p_viewer_id uuid)
 returns integer
 language sql
 stable
 security definer
 set search_path = 'public'
as $function$
  select count(distinct pv.viewed_profile_id)::integer
  from public.profile_views pv
  where pv.viewer_id = p_viewer_id
    and pv.last_opened_at >= date_trunc('day', now());
$function$;

grant execute on function public.count_today_profile_views(uuid) to authenticated;

comment on function public.count_today_profile_views(uuid) is
  'Количество просмотренных профилей за сегодня пользователя p_viewer_id';

commit;

notify pgrst, 'reload schema';