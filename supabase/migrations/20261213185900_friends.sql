create schema if not exists tsafrir_private;
revoke all on schema tsafrir_private from public, anon, authenticated;
grant usage on schema tsafrir_private to authenticated;

create table if not exists tsafrir_private.friend_profiles (
 id uuid primary key references auth.users(id) on delete cascade,
 code text not null unique check (code ~ '^[A-F0-9]{16}$'),
 nickname text not null check (char_length(nickname) between 1 and 16),
 attempt_window timestamptz not null default now(),
 attempts integer not null default 0
);
create table if not exists tsafrir_private.friendships (
 requester uuid not null references tsafrir_private.friend_profiles(id) on delete cascade,
 recipient uuid not null references tsafrir_private.friend_profiles(id) on delete cascade,
 state text not null default 'pending' check (state in ('pending','accepted','declined')),
 changed_at timestamptz not null default now(),
 primary key (requester,recipient),
 check (requester<>recipient)
);
create unique index if not exists tsafrir_friend_pair on tsafrir_private.friendships
 (least(requester,recipient), greatest(requester,recipient));
create index if not exists tsafrir_friend_recipient on tsafrir_private.friendships (recipient,state);
create index if not exists tsafrir_friend_requester on tsafrir_private.friendships (requester,state);
alter table tsafrir_private.friend_profiles enable row level security;
alter table tsafrir_private.friendships enable row level security;
revoke all on tsafrir_private.friend_profiles, tsafrir_private.friendships from public, anon, authenticated;

create or replace function tsafrir_private.friends_action(p_action text,p_code text,p_other uuid,p_name text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 u uuid:=auth.uid();
 other_id uuid;
 my_code text;
 v_code text;
 my_nickname text:=left(coalesce(nullif(btrim(p_name),''),'מכניסט'),16);
 existing tsafrir_private.friendships%rowtype;
 total int;
begin
 if u is null or not exists(select 1 from auth.users where id=u) then
  return jsonb_build_object('error','auth');
 end if;
 if p_action='list' then
  select p.code into my_code from tsafrir_private.friend_profiles p where p.id=u;
  if my_code is null then
   insert into tsafrir_private.friend_profiles(id,code,nickname)
   values (u,upper(left(replace(pg_catalog.gen_random_uuid()::text,'-',''),16)),my_nickname)
   on conflict(id) do nothing;
   select p.code into my_code from tsafrir_private.friend_profiles p where p.id=u;
  end if;
  update tsafrir_private.friend_profiles p set nickname=my_nickname where p.id=u and p.nickname<>my_nickname;
  return jsonb_build_object('code',my_code,
   'links',coalesce((select jsonb_agg(to_jsonb(q) order by q.changed_at desc) from (
    select case when f.state='pending' and f.requester=u then null else p.id end as friend_id,
           case when f.state='pending' and f.requester=u then null else p.nickname end as nickname,
           f.state, f.recipient=u as incoming, f.changed_at
    from tsafrir_private.friendships f
    join tsafrir_private.friend_profiles p on p.id=case when f.requester=u then f.recipient else f.requester end
    where (f.requester=u or f.recipient=u)
      and (f.state='accepted' or (f.state='pending' and f.changed_at>now()-interval '7 days'))
   ) q),'[]'::jsonb));
 end if;
 if p_action='request' then
  if char_length(coalesce(p_code,''))>32 then return jsonb_build_object('error','missing'); end if;
  v_code:=upper(regexp_replace(coalesce(p_code,''),'[[:space:]-]','','g'));
  if v_code !~ '^[A-F0-9]{16}$' then return jsonb_build_object('error','missing'); end if;
  -- Separate, non-row lock prevents holding a profile row while waiting for pair locks.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(u::text,844));
  update tsafrir_private.friend_profiles p set
   attempts=case when attempt_window<=now()-interval '1 hour' then 1 else attempts+1 end,
   attempt_window=case when attempt_window<=now()-interval '1 hour' then now() else attempt_window end
  where p.id=u and (attempt_window<=now()-interval '1 hour' or attempts<12)
  returning p.attempts into total;
  if not found then return jsonb_build_object('error','limit'); end if;
  select p.id into other_id from tsafrir_private.friend_profiles p where p.code=v_code;
  if other_id is null then return jsonb_build_object('error','missing'); end if;
  if other_id=u then return jsonb_build_object('error','self'); end if;
 elsif p_action in ('accept','decline') then
  other_id:=p_other;
  if other_id is null or other_id=u then return jsonb_build_object('error','missing'); end if;
 else
  return jsonb_build_object('error','missing');
 end if;

 -- All friendship writes serialize by participants, ordered to avoid deadlocks.
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(least(u,other_id)::text,845));
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(greatest(u,other_id)::text,845));
 select f.* into existing from tsafrir_private.friendships f where
  least(f.requester,f.recipient)=least(u,other_id) and greatest(f.requester,f.recipient)=greatest(u,other_id);
 if p_action='request' then
  if existing.state='accepted' then return jsonb_build_object('error','already_friends'); end if;
  if existing.state='pending' and existing.changed_at>now()-interval '7 days' then
   return jsonb_build_object('error',case when existing.recipient=u then 'incoming' else 'already_sent' end);
  end if;
  if existing.state='declined' and existing.changed_at>now()-interval '7 days' then
   return jsonb_build_object('error','unavailable');
  end if;
  if (select count(*) from tsafrir_private.friendships f where f.requester=u and f.state='pending' and f.changed_at>now()-interval '7 days')>=8
   or (select count(*) from tsafrir_private.friendships f where f.recipient=other_id and f.state='pending' and f.changed_at>now()-interval '7 days')>=12 then
    return jsonb_build_object('error','unavailable');
  end if;
  insert into tsafrir_private.friendships(requester,recipient,state)
  values (u,other_id,'pending')
  on conflict (least(requester,recipient),greatest(requester,recipient))
  do update set requester=excluded.requester, recipient=excluded.recipient, state='pending',changed_at=now();
 else
  if existing.recipient is distinct from u or existing.requester is distinct from other_id
    or existing.state is distinct from 'pending' or existing.changed_at<=now()-interval '7 days' then
   return jsonb_build_object('error','unavailable');
  end if;
  if p_action='accept' then
   if (select count(*) from tsafrir_private.friendships f where (f.requester=u or f.recipient=u) and f.state='accepted')>=30
    or (select count(*) from tsafrir_private.friendships f where (f.requester=other_id or f.recipient=other_id) and f.state='accepted')>=30 then
    return jsonb_build_object('error','limit');
   end if;
  end if;
  update tsafrir_private.friendships f set
   state=case when p_action='accept' then 'accepted' else 'declined' end,changed_at=now()
  where f.requester=other_id and f.recipient=u and f.state='pending';
 end if;
 return jsonb_build_object('ok',true);
end;
$$;
revoke all on function tsafrir_private.friends_action(text,text,uuid,text) from public, anon, authenticated;
grant execute on function tsafrir_private.friends_action(text,text,uuid,text) to authenticated;
create or replace function public.tsafrir_friends(p_action text,p_code text default null,p_other uuid default null,p_name text default null)
returns jsonb language sql security invoker set search_path='' as $$
 select tsafrir_private.friends_action(p_action,p_code,p_other,p_name);
$$;
revoke all on function public.tsafrir_friends(text,text,uuid,text) from public, anon, authenticated;
grant execute on function public.tsafrir_friends(text,text,uuid,text) to authenticated;
