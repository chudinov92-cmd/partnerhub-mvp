-- DEPRECATED/INCOMPLETE. Не запускать. Каноническая версия: 2026-12-07-map-pins-overload-fix.sql
-- =============================================================================
-- M10: fetch_map_viewport_pins (часть 2/3) — extras + итоговый SELECT
-- =============================================================================
-- Перезаписывает функцию полностью, уже с обфусцированными координатами.
-- =============================================================================

-- Сначала удалим старую (если part3a не выполнялся)
drop function if exists public.fetch_map_viewport_pins(
  double precision, double precision, double precision, double precision, int,
  uuid, uuid, boolean,
  text, text, text, text, int, int, timestamptz, text[], text, uuid[], text
);

begin;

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
