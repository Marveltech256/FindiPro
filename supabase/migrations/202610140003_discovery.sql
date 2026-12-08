begin;
create schema if not exists private;
revoke all on schema private from public;
grant usage on schema private to anon, authenticated;
create or replace function private.distance_km(a double precision,b double precision,c double precision,d double precision)
returns double precision language sql immutable strict set search_path=pg_catalog as $$
  select 12742 * asin(sqrt(least(1.0,greatest(0.0,
    power(sin(radians(c-a)/2),2)+cos(radians(a))*cos(radians(c))*power(sin(radians(d-b)/2),2)))))
$$;

-- Explicit public projection: account email, tokens, private documents and
-- administrator fields must never be copied into the discovery response.
create or replace function private.public_provider(profile jsonb,provider jsonb) returns jsonb
language sql immutable set search_path=pg_catalog,public as $$
  select coalesce(jsonb_object_agg(key,value),'{}'::jsonb) from jsonb_each(profile||provider||
    jsonb_build_object('uid',profile->>'firebase_uid','firebase_uid',profile->>'firebase_uid','role','provider'))
  where key=any(array['id','uid','firebase_uid','full_name','avatar_url','role','category','location','about','bio','skills',
    'years_experience','price_range','business_name','rating','review_count','available','latitude','longitude',
    'country_code','service_country','service_radius_km','service_cities','service_regions','images','portfolio_images',
    'verified','is_verified','verification_status','plan','premium','is_premium','subscription_status',
    'subscription_expires_at','is_approved','is_blocked'])
$$;
drop function if exists public.discover_providers(text,text,integer,double precision,double precision,text);
drop function if exists public.discover_providers(text,text,integer,double precision,double precision,text,boolean);
create or replace function public.discover_providers(
    p_country text default '',
    p_after_id text default '',
    p_limit integer default 50,
    p_latitude double precision default null,
    p_longitude double precision default null,
    p_category text default null,
    p_all_countries boolean default true)
returns setof jsonb language plpgsql stable security definer set search_path=pg_catalog,public as $$
declare
  after_raw text := coalesce(p_after_id,'');
  has_keyset boolean := position('|' in after_raw) > 0;
  cursor_kind text := split_part(after_raw,'|',1);
  cursor_dist double precision := case
    when not has_keyset then null
    when cursor_kind = 'inf' then 'Infinity'::double precision
    when cursor_kind = 'r' then null
    else cursor_kind::double precision
  end;
  cursor_rating numeric := case
    when has_keyset and cursor_kind = 'r' then split_part(after_raw,'|',2)::numeric
    else null
  end;
  cursor_id text := case
    when has_keyset and cursor_kind = 'r' then split_part(after_raw,'|',3)
    when has_keyset then split_part(after_raw,'|',2)
    else after_raw
  end;
  req_country text := nullif(upper(trim(coalesce(p_country,''))),'');
  filter_country boolean := not coalesce(p_all_countries,true) and req_country is not null;
begin
  if p_limit not between 1 and 100 or
      (filter_country and req_country !~ '^[A-Z]{2}$') or
      (p_latitude is null)<>(p_longitude is null) or abs(p_latitude)>90 or abs(p_longitude)>180 then
    raise exception 'Invalid discovery bounds'; end if;
  return query
  with eligible as (
    select u, p, p.id::text as pid,
      case
        when p_latitude is not null
          and (to_jsonb(p)->>'latitude')::double precision between -90 and 90
          and (to_jsonb(p)->>'longitude')::double precision between -180 and 180
          and not ((to_jsonb(p)->>'latitude')::double precision = 0 and (to_jsonb(p)->>'longitude')::double precision = 0)
        then private.distance_km(p_latitude, p_longitude,
          (to_jsonb(p)->>'latitude')::double precision,
          (to_jsonb(p)->>'longitude')::double precision)
        else null
      end as dist_km,
      coalesce((to_jsonb(p)->>'rating')::numeric, 0) as sort_rating
    from public.providers p join public.profiles u on u.id::text=p.id::text
    where not coalesce(u.is_blocked,false) and u.role<>'deleted'
      and coalesce(p.available,true) and coalesce(p.is_approved,true) and not coalesce(p.is_blocked,false)
      and coalesce((to_jsonb(u)->>'is_approved')::boolean,true)
      and (not filter_country or upper(coalesce(nullif(trim(to_jsonb(p)->>'service_country'),''),p.country_code,u.country_code,''))=req_country)
      and (p_category is null or regexp_replace(lower(coalesce(to_jsonb(p)->>'category','')),'[[:space:]_&/\\-]','','g')
        like '%'||regexp_replace(lower(p_category),'[[:space:]_&/\\-]','','g')||'%')
  ),
  ordered as (
    select u, p, pid, dist_km, sort_rating,
      coalesce(dist_km, 'Infinity'::double precision) as sort_dist,
      case
        when p_latitude is not null then
          (case when dist_km is null then 'inf' else dist_km::text end) || '|' || pid
        else
          'r|' || sort_rating::text || '|' || pid
      end as cursor_token
    from eligible
  )
  select private.public_provider(to_jsonb(u),to_jsonb(p)) || jsonb_build_object('discovery_cursor', cursor_token)
  from ordered
  where (
    after_raw = ''
    or (not has_keyset and pid > cursor_id)
    or (p_latitude is not null and has_keyset and cursor_dist is not null and (
      sort_dist > cursor_dist or (sort_dist = cursor_dist and pid > cursor_id)
    ))
    or (p_latitude is null and has_keyset and cursor_rating is not null and (
      sort_rating < cursor_rating or (sort_rating = cursor_rating and pid > cursor_id)
    ))
  )
  order by
    case when p_latitude is not null then sort_dist else 0::double precision end asc,
    case when p_latitude is null then sort_rating else 0::numeric end desc,
    pid asc
  limit p_limit;
end $$;
revoke all on function public.discover_providers(text,text,integer,double precision,double precision,text,boolean) from public;
grant execute on function public.discover_providers(text,text,integer,double precision,double precision,text,boolean) to anon,authenticated;

create or replace function public.get_public_profile(p_uid text) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog,public as $$
declare profile jsonb; provider jsonb;
begin
  select to_jsonb(u) into profile from public.profiles u where (u.id::text=p_uid or u.firebase_uid=p_uid) and not coalesce(u.is_blocked,false) and u.role<>'deleted';
  if profile is null then return null; end if;
  select to_jsonb(p) into provider from public.providers p where p.id::text=profile->>'id'
    and coalesce(p.available,true) and coalesce(p.is_approved,true) and not coalesce(p.is_blocked,false);
  if provider is not null then return private.public_provider(profile,provider); end if;
  if private.is_actor(profile->>'id') or private.is_admin() or exists(select 1 from public.messages m
      where private.participant(to_jsonb(m),array['sender_id','receiver_id']) and
        (m.sender_id::text in (profile->>'id',profile->>'firebase_uid') or m.receiver_id::text in (profile->>'id',profile->>'firebase_uid'))) then
    return jsonb_build_object('uid',profile->>'firebase_uid','full_name',profile->>'full_name','role',profile->>'role',
      'avatar_url',profile->>'avatar_url','is_online',profile->'is_online','last_seen',profile->'last_seen');
  end if;
  return null;
end $$;
revoke all on function public.get_public_profile(text) from public;
grant execute on function public.get_public_profile(text) to anon,authenticated;
commit;
