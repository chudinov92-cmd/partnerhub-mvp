-- =============================================================================
-- M10: RPC-функции карты — обфусцированные координаты (часть 1/2)
-- =============================================================================
-- После этой миграции fetch_map_grid_clusters и
-- fetch_map_viewport_points_light используют lat_obf/lng_obf.
-- =============================================================================
-- Применять ПОСЛЕ part1 (колонки + триггер + backfill).
-- =============================================================================

begin;

-- =============================================================================
-- 1a. fetch_map_grid_clusters
-- =============================================================================
drop function if exists public.fetch_map_grid_clusters(
  double precision, double precision, double precision, double precision, int,
  text, text, text, text, int, int, timestamptz, text[], text, uuid[], text
);

create or replace function public.fetch_map_grid_clusters(
  p_min_lat double precision,
  p_max_lat double precision,
  p_min_lng double precision,
  p_max_lng double precision,
  p_zoom int default 3,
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
  cell_lat double precision,
  cell_lng double precision,
  point_count bigint,
  has_pro boolean
)
language sql
stable
security definer
set search_path = 'public, extensions'
as $function$
  with params as (
    select greatest(1, least(12, coalesce(p_zoom, 3))) as z
  ),
  cell as (
    select case
      when (select z from params) <= 4 then 2.0
      when (select z from params) <= 6 then 0.5
      when (select z from params) <= 8 then 0.1
      else 0.05
    end as step
  ),
  base as (
    select
      l.lat_obf as lat,
      l.lng_obf as lng,
      public.profile_effective_plan_rank(p.is_pro, p.pro_expires_at, p.subscription_plan) as plan_rank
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
  )
  select
    (round((b.lat / c.step)::numeric) * c.step)::double precision as cell_lat,
    (round((b.lng / c.step)::numeric) * c.step)::double precision as cell_lng,
    count(*)::bigint as point_count,
    bool_or(b.plan_rank >= 2) as has_pro
  from base b
  cross join cell c
  group by 1, 2
  order by point_count desc
  limit 500;
$function$;

grant execute on function public.fetch_map_grid_clusters(
  double precision, double precision, double precision, double precision, int,
  text, text, text, text, int, int, timestamptz, text[], text, uuid[], text
) to anon, authenticated;

comment on function public.fetch_map_grid_clusters(
  double precision, double precision, double precision, double precision, int,
  text, text, text, text, int, int, timestamptz, text[], text, uuid[], text
) is 'M10: кластеры по lat_obf/lng_obf';