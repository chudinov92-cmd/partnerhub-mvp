-- =============================================================================
-- M7: count_* функции — SECURITY INVOKER с auth.uid()
-- =============================================================================
-- Проблема: count_profile_contacts, count_today_chat_posts,
-- count_today_profile_views — SECURITY DEFINER, принимают чужой ID.
-- Любой authenticated может узнать чужие метрики.
-- =============================================================================
-- Решение: перевести на SECURITY INVOKER, убрать параметр ID,
-- получать текущего пользователя через auth.uid() внутри функции.
-- RLS на таблицах надёжно ограничит.
-- =============================================================================
-- count_filled_profile_fields — не трогаем: принимает запись, а не ID,
-- не делает запросов к БД (чистая функция).
-- =============================================================================

begin;

-- =============================================================================
-- ШАГ 0: Удалить старые политики, которые зависят от старых функций
-- =============================================================================
drop policy if exists profile_contacts_insert_owner on public.profile_contacts;
drop policy if exists posts_insert_not_blocked on public.posts;
drop policy if exists profile_views_insert_viewer on public.profile_views;

-- =============================================================================
-- 1. count_profile_contacts → INVOKER, auth.uid() вместо p_owner_id
-- =============================================================================
drop function if exists public.count_profile_contacts(uuid);

create or replace function public.count_profile_contacts()
 returns integer
 language sql
 stable
 security invoker
 set search_path = 'public'
as $function$
  select count(*)::integer
  from public.profile_contacts pc
  where pc.owner_id = auth.uid();
$function$;

grant execute on function public.count_profile_contacts() to authenticated;

comment on function public.count_profile_contacts() is
  'Количество контактов текущего пользователя (M7: SECURITY INVOKER)';

-- =============================================================================
-- 1a. Пересоздать политику с новой сигнатурой
-- =============================================================================
create policy profile_contacts_insert_owner
on public.profile_contacts
for insert
to authenticated
with check (
  owner_id in (
    select p.id from public.profiles p where p.auth_user_id = auth.uid()
  )
  and owner_id <> contact_profile_id
  and (
    public.profile_subscription_plan(owner_id) <> 'free'
    or public.count_profile_contacts() < 5
  )
);

-- =============================================================================
-- 2. count_today_chat_posts → INVOKER, auth.uid() вместо p_author_id
-- =============================================================================
drop function if exists public.count_today_chat_posts(uuid);

create or replace function public.count_today_chat_posts()
 returns integer
 language sql
 stable
 security invoker
 set search_path = 'public'
as $function$
  select count(*)::integer
  from public.posts po
  where po.author_id = auth.uid()
    and po.created_at >= date_trunc('day', now());
$function$;

grant execute on function public.count_today_chat_posts() to authenticated;

comment on function public.count_today_chat_posts() is
  'Количество сообщений в общем чате за сегодня текущего пользователя (M7: SECURITY INVOKER)';

-- =============================================================================
-- 2a. Пересоздать политику с новой сигнатурой
-- =============================================================================
create policy posts_insert_not_blocked
on public.posts
for insert
to authenticated
with check (
  exists (
    select 1
    from public.profiles p
    where p.id = posts.author_id
      and p.auth_user_id = auth.uid()
      and coalesce(p.is_blocked, false) = false
      and public.profile_subscription_plan(p.id) = 'pro_plus'
      and public.count_today_chat_posts() < 10
  )
);

-- =============================================================================
-- 3. count_today_profile_views → INVOKER, auth.uid() вместо p_viewer_id
-- =============================================================================
drop function if exists public.count_today_profile_views(uuid);

create or replace function public.count_today_profile_views()
 returns integer
 language sql
 stable
 security invoker
 set search_path = 'public'
as $function$
  select count(distinct pv.viewed_profile_id)::integer
  from public.profile_views pv
  where pv.viewer_id = auth.uid()
    and pv.last_opened_at >= date_trunc('day', now());
$function$;

grant execute on function public.count_today_profile_views() to authenticated;

comment on function public.count_today_profile_views() is
  'Количество просмотренных профилей за сегодня текущего пользователя (M7: SECURITY INVOKER)';

-- =============================================================================
-- 3a. Пересоздать политику с новой сигнатурой
-- =============================================================================
create policy profile_views_insert_viewer
on public.profile_views
for insert
to authenticated
with check (
  viewer_id in (
    select p.id from public.profiles p where p.auth_user_id = auth.uid()
  )
  and viewer_id <> viewed_profile_id
  and (
    public.profile_subscription_plan(viewer_id) <> 'free'
    or public.count_today_profile_views() < 5
  )
);

commit;

notify pgrst, 'reload schema';