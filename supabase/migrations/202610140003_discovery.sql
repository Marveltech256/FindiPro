begin;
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
    'country_code','service_radius_km','images','portfolio_images','verified','is_verified','verification_status',
    'plan','premium','is_premium','subscription_status','subscription_expires_at','is_approved','is_blocked'])
$$;
create or replace function public.discover_providers(p_country text default 'UG',p_after_id text default '',
    p_limit integer default 50,p_latitude double precision default null,p_longitude double precision default null,p_category text default null)
returns setof jsonb language plpgsql stable security definer set search_path=pg_catalog,public as $$
begin
  if p_limit not between 1 and 100 or p_country !~ '^[A-Z]{2}$' or
      (p_latitude is null)<>(p_longitude is null) or abs(p_latitude)>90 or abs(p_longitude)>180 then
    raise exception 'Invalid discovery bounds'; end if;
  return query select private.public_provider(to_jsonb(u),to_jsonb(p))
    from public.providers p join public.profiles u on u.id::text=p.id::text
    where p.id::text>coalesce(p_after_id,'') and not coalesce(u.is_blocked,false) and u.role<>'deleted'
      and coalesce(p.available,true) and coalesce(p.is_approved,true) and not coalesce(p.is_blocked,false)
      and coalesce((to_jsonb(u)->>'is_approved')::boolean,true)
      and upper(coalesce(p.country_code,u.country_code,'UG'))=p_country
      and (p_category is null or regexp_replace(lower(coalesce(to_jsonb(p)->>'category','')),'[[:space:]_&/\\-]','','g')
        like '%'||regexp_replace(lower(p_category),'[[:space:]_&/\\-]','','g')||'%')
      and (p_latitude is null or p.service_radius_km is null or
        (p.service_radius_km>0 and p.service_radius_km<'Infinity'::numeric
          and private.distance_km(p_latitude,p_longitude,(to_jsonb(p)->>'latitude')::double precision,
            (to_jsonb(p)->>'longitude')::double precision)<=p.service_radius_km))
    order by p.id::text limit p_limit;
end $$;
revoke all on function public.discover_providers(text,text,integer,double precision,double precision,text) from public;
grant execute on function public.discover_providers(text,text,integer,double precision,double precision,text) to anon,authenticated;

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
    return jsonb_build_object('uid',profile->>'firebase_uid','full_name',profile->>'full_name','role',profile->>'role,
      'avatar_url',profile->>'avatar_url','is_online',profile->'is_online','last_seen',profile->'last_seen');
  end if;
  return null;
end $$;
revoke all on function public.get_public_profile(text) from public;
grant execute on function public.get_public_profile(text) to anon,authenticated;
commit;
