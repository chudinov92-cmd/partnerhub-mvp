-- DEPRECATED/INCOMPLETE. Не запускать. Каноническая версия: 2026-12-07-map-pins-overload-fix.sql
-- =============================================================================
-- M10: fetch_map_viewport_pins — обфусцированные координаты (часть 1/3)
-- =============================================================================
-- Сигнатура, CTE v_me и in_view
-- =============================================================================

begin;

drop function if exists public.fetch_map_viewport_pins(
  double precision, double precision, double precision, double precision, int,
  uuid, uuid, boolean,
  text, text, text, text, int, int, timestamptz, text[], text, uuid[], text
);

create or replace function public.fetch_map_viewport_pins(
  p_min_lat double precision,
  p_max_lat double precision,
  p_min_lng double precision,
  p_max_lng double precision,
  p_limit int default 200,
  p_focused uuid default null,
  p_paid_only boolean default false,
  p_profession text default null,
  p_industry text default null,
  p_subindustry text default null,
  p_current_status text default null,
  p_age_from int default null,
  p_age_to int default null,
  p_online_after timestamptz default null,
  p_seeking text[] default null,
  p_interested_in_role text default null,
  p_contact_ids uuid[] default null,
  p_city text default null
)
returns table (
  location_id uuid,
  user_id uuid,
  lat double precision,
  lng double precision,
  city text,
  profile jsonb
)
language sql
stable
security definer
set search_path = 'public, extensions'
as $function$
  with v_me as (
    select public.current_profile_id_auth() as id
  ),
  in_view as (
    select
      l.id as location_id,
      l.user_id,
      case when (select id from v_me) is not null and l.user_id = (select id from v_me)
        then l.lat
        else l.lat_obf
      end as lat,
      case when (select id from v_me) is not null and l.user_id = (select id from v_me)
        then l.lng
        else l.lng_obf
      end as lng,
      l.city as location_city,
      p.id,
      p.full_name,
      p.age,
      p.city as profile_city,
      p.industry,
      p.subindustry,
      p.role_title,
      p.last_seen_at,
      p.content_updated_at,
      p.skills,
      p.resources,
      p.current_status,
      p.experience_years,
      p.interested_in,
      p.seeking,
      p.rating_avg,
      p.rating_count,
      p.is_pro,
      p.pro_expires_at,
      p.subscription_plan,
      public.profile_effective_plan_rank(p.is_pro, p.pro_expires_at, p.subscription_plan) as plan_rank,
      (
        select coalesce(jsonb_agg(
          jsonb_build_object(
            'id', pw.id,
            'role_title', pw.role_title,
            'industry', pw.industry,
            'subindustry', pw.subindustry,
            'experience_years', pw.experience_years,
            'sort_order', pw.sort_order
          )
          order by pw.sort_order nulls last, pw.id
        ), '[]'::jsonb)
        from public.profile_work pw
        where pw.profile_id = p.id
      ) as work_blocks
    from public.locations l
    join public.profiles p on p.id = l.user_id
    where l.is_active = true
      and l.lat_obf is not null
      and l.lat_obf between p_min_lat and p_max_lat
      and l.lng_obf between p_min_lng and p_max_lng
      and p.deleted_at is null
      and p.map_visible = true
      and (p_profession is null or public.profile_matches_map_profession(p.id, p.role_title, p_profession))
      and (p_industry is null or p.industry is not distinct from p_industry)
      and (p_subindustry is null or p.subindustry is not distinct from p_subindustry)
      and (p_current_status is null or p.current_status is not distinct from p_current_status)
      and (p_age_from is null or (p.age is not null and p.age >= p_age_from))
      and (p_age_to is null or (p.age is not null and p.age <= p_age_to))
      and (p_online_after is null or (p.last_seen_at is not null and p.last_seen_at >= p_online_after))
      and (p_seeking is null or cardinality(p_seeking) = 0 or p.seeking && p_seeking)
      and (
        p_interested_in_role is null
        or public.profile_interested_in_exact(p.interested_in, p_interested_in_role)
      )
      and (p_contact_ids is null or cardinality(p_contact_ids) = 0 or p.id = any (p_contact_ids))
      and (p_city is null or p.city is not distinct from p_city)
      and (
        not coalesce(p_paid_only, false)
        or public.profile_effective_plan_rank(p.is_pro, p.pro_expires_at, p.subscription_plan) >= 2
      )
  );