import { PGlite } from '../../.dart_tool/security-tools/node_modules/@electric-sql/pglite/dist/index.js';
import { readFile } from 'node:fs/promises';
import assert from 'node:assert/strict';

const db = new PGlite();
try {
  await db.exec(`
    create role anon;
    create role authenticated;
    create schema private;
    create table public.profiles(
      id uuid primary key,
      firebase_uid text,
      role text,
      full_name text,
      avatar_url text,
      country_code text,
      is_approved boolean default true,
      is_blocked boolean default false
    );
    create table public.providers(
      id uuid primary key,
      user_id uuid,
      category text,
      location text,
      country_code text,
      service_country text,
      service_cities text[],
      service_regions text[],
      service_radius_km numeric,
      latitude double precision,
      longitude double precision,
      rating numeric default 0,
      review_count integer default 0,
      available boolean default true,
      is_approved boolean default true,
      is_blocked boolean default false
    );
    create or replace function private.is_actor(value text) returns boolean language sql as $$ select false $$;
    create or replace function private.is_admin() returns boolean language sql as $$ select false $$;
    create or replace function private.participant(row_data jsonb, keys text[]) returns boolean language sql as $$ select false $$;
  `);

  const sql = await readFile(new URL('../migrations/202610140003_discovery.sql', import.meta.url), 'utf8');
  await db.exec(sql);

  const ids = {
    near: '10000000-0000-4000-8000-000000000001',
    entebbe: '10000000-0000-4000-8000-000000000002',
    jinja: '10000000-0000-4000-8000-000000000003',
    nairobi: '10000000-0000-4000-8000-000000000004',
    noCoord: '10000000-0000-4000-8000-000000000005',
    zeroCoord: '10000000-0000-4000-8000-000000000006',
    blocked: '10000000-0000-4000-8000-000000000007',
    rejected: '10000000-0000-4000-8000-000000000008',
    unavail: '10000000-0000-4000-8000-000000000009',
  };

  await db.query(`insert into public.profiles(id,firebase_uid,role,full_name,country_code,is_approved,is_blocked) values
    ($1,'near','provider','Near Kampala','UG',true,false),
    ($2,'entebbe','provider','Entebbe','UG',true,false),
    ($3,'jinja','provider','Jinja','UG',true,false),
    ($4,'nairobi','provider','Nairobi','KE',true,false),
    ($5,'nocoord','provider','No Coords','UG',true,false),
    ($6,'zerocoord','provider','Zero Coords','UG',true,false),
    ($7,'blocked','provider','Blocked','UG',true,true),
    ($8,'rejected','provider','Rejected','UG',false,false),
    ($9,'unavail','provider','Unavailable','UG',true,false)`,
    Object.values(ids));

  await db.query(`insert into public.providers(id,user_id,category,country_code,service_country,latitude,longitude,service_radius_km,rating,available,is_approved,is_blocked) values
    ($1,$1,'Plumbing','UG','UG',0.3500,32.5850,5,3.5,true,true,false),
    ($2,$2,'Plumbing','UG','UG',0.0512,32.4637,5,4.2,true,true,false),
    ($3,$3,'Plumbing','UG','UG',0.4244,33.2041,5,4.8,true,true,false),
    ($4,$4,'Plumbing','KE','KE',-1.2864,36.8172,5,5.0,true,true,false),
    ($5,$5,'Plumbing','UG','UG',null,null,5,4.9,true,true,false),
    ($6,$6,'Plumbing','UG','UG',0,0,5,3.0,true,true,false),
    ($7,$7,'Plumbing','UG','UG',0.3476,32.5825,25,5.0,true,true,true),
    ($8,$8,'Plumbing','UG','UG',0.3476,32.5825,25,5.0,true,false,false),
    ($9,$9,'Plumbing','UG','UG',0.3476,32.5825,25,5.0,false,true,false)`,
    Object.values(ids));

  // Paginate 2 rows at a time from Kampala (0.3476, 32.5825)
  const collected = [];
  let cursor = '';
  for (let i = 0; i < 10; i++) {
    const res = await db.query(
      'select discover_providers($1,$2,$3,$4,$5,$6,$7) as r',
      ['UG', cursor, 2, 0.3476, 32.5825, 'Plumbing', true]
    );
    const rows = res.rows.map(x => x.r);
    if (rows.length === 0) break;
    collected.push(...rows.map(r => r.id));
    if (rows.length < 2) break;
    cursor = rows[rows.length - 1].discovery_cursor;
  }

  assert.deepEqual(collected, [
    ids.near,
    ids.entebbe,
    ids.jinja,
    ids.nairobi,
    ids.noCoord,
    ids.zeroCoord,
  ]);
  assert.equal(new Set(collected).size, collected.length);

  // When client coordinates are unavailable, all 6 eligible providers still appear (sorted by rating desc)
  const noLoc = (await db.query(
    'select discover_providers($1,$2,$3,$4,$5,$6,$7) as r',
    ['', '', 10, null, null, null, true]
  )).rows.map(x => x.r.id);
  assert.equal(noLoc.length, 6);
  assert.equal(noLoc[0], ids.nairobi); // rating 5.0

  console.log('discover_providers SQL passed: global distance ordering, multi-page pagination, null coords last, fallback ordering, and eligibility.');
} finally {
  await db.close();
}
