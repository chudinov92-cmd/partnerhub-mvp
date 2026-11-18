-- =============================================================================
-- M10: RPC-функции карты — обфусцированные координаты (часть 2/2)
-- =============================================================================
-- Продолжение: fetch_map_viewport_points_light, fetch_map_viewport_pins,
-- fetch_map_profiles_interested_in + гранты.
-- ВНИМАНИЕ: fetch_map_viewport_pins требует current_profile_id_auth().
-- =============================================================================

-- =============================================================================
-- 1b. fetch_map_viewport_points_light
-- =============================================================================
drop function if exists public.fetch_map_viewport_points_light(
  double precision, double precision, double precision, double precision, int,
  text, text, text, text, int, int, timestamptz, text[], text, uuid[], text
);

create or replace function public.fetch_map_viewport_points_light(
  p_min_lat double precision,
  p_max_lat double precision,
  p_min_lng double precision,
  p_max_lng double precision,
  p_limit int default 5000,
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
  profile_id uuid,
  lat double precision,
  lng double precision,
  subscription_plan text,
  rating_count integer,
  plan_rank integer
)
language sql
stable
security definer
set search_path = 'public, extensions'
as $function$
  select
    p.id as profile_id,
    l.lat_obf as lat,
    l.lng_obf as lng,
    coalesce(p.subscription_plan, 'free') as subscription_plan,
    coalesce(p.rating_count, 0) as rating_count,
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
  order by plan_rank desc, rating_count desc, p.id
  limit greatest(1, least(coalesce(p_limit, 5000), 5000));
$function$;

grant execute on function public.fetch_map_viewport_points_light(
  double precision, double precision, double precision, double precision, int,
  text, text, text, text, int, int, timestamptz, text[], text, uuid[], text
) to anon, authenticated;

comment on function public.fetch_map_viewport_points_light(
  double precision, double precision, double precision, double precision, int,
  text, text, text, text, int, int, timestamptz, text[], text, uuid[], text
) is 'M10: лёгкие точки по lat_obf/lng_obf';

commit;

notify pgrst, 'reload schema';