-- Private clan chats are opt-in. The old, publicly visible clan code does not grant chat access.
create table tsafrir_private.clan_threads(
 id uuid primary key default gen_random_uuid(), owner uuid not null unique references auth.users on delete cascade,
 label text not null check(char_length(label) between 1 and 24), made_at timestamptz not null default now()
);
create table tsafrir_private.clan_roster(
 thread uuid references tsafrir_private.clan_threads on delete cascade, uid uuid references auth.users on delete cascade,
 accepted boolean not null default false, nickname text not null, primary key(thread,uid)
);
create index on tsafrir_private.clan_roster(uid,thread);
create table tsafrir_private.clan_feed(
 id bigint generated always as identity primary key, thread uuid references tsafrir_private.clan_threads on delete cascade,
 uid uuid references auth.users on delete cascade, posted_at timestamptz not null default now(), body text not null,
 game uuid references tsafrir_private.group_rooms on delete set null, check(char_length(body) between 1 and 180)
);
create index on tsafrir_private.clan_feed(thread,id desc);
alter table tsafrir_private.clan_threads enable row level security;
alter table tsafrir_private.clan_roster enable row level security;
alter table tsafrir_private.clan_feed enable row level security;
revoke all on tsafrir_private.clan_threads,tsafrir_private.clan_roster,tsafrir_private.clan_feed from public,anon,authenticated;
create function tsafrir_private.clan_chat_action(op text,tid uuid,payload jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 u uuid:=auth.uid(); thread_row tsafrir_private.clan_threads%rowtype; own_role tsafrir_private.clan_roster%rowtype;
 my_nick text:=left(coalesce(nullif(btrim(payload->>'name'),''),'מכניסט'),16);
 target uuid; room uuid; line text;
begin
 if u is null then return jsonb_build_object('error','auth');end if;
 if payload is not null and (jsonb_typeof(payload)<>'object' or pg_column_size(payload)>1300) then return jsonb_build_object('error','invalid');end if;
 if op='list' then
  return coalesce((select jsonb_agg(jsonb_build_object('id',t.id,'label',t.label,'owner',t.owner=u,'accepted',m.accepted) order by t.made_at desc)
    from tsafrir_private.clan_roster m join tsafrir_private.clan_threads t on t.id=m.thread where m.uid=u),'[]'::jsonb);
 elsif op='create' then
  line:=btrim(coalesce(payload->>'label',''));
  if char_length(line) not between 1 and 24 or line~'[[:cntrl:]]' then return jsonb_build_object('error','invalid');end if;
  perform pg_advisory_xact_lock(hashtextextended(u::text,4488));
  if exists(select 1 from tsafrir_private.clan_threads t where t.owner=u) then return jsonb_build_object('error','already');end if;
  insert into tsafrir_private.clan_threads(owner,label) values(u,line) returning * into thread_row;
  insert into tsafrir_private.clan_roster values(thread_row.id,u,true,my_nick);
  return jsonb_build_object('id',thread_row.id);
 end if;
 select * into thread_row from tsafrir_private.clan_threads t where t.id=tid for update;
 if not found then return jsonb_build_object('error','missing');end if;
 select * into own_role from tsafrir_private.clan_roster m where m.thread=tid and m.uid=u;
 if not found then return jsonb_build_object('error','missing');end if;
 if op='accept' then
  update tsafrir_private.clan_roster m set accepted=true,nickname=my_nick where m.thread=tid and m.uid=u;return jsonb_build_object('ok',true);
 elsif op='leave' then
  if thread_row.owner=u then return jsonb_build_object('error','invalid');end if;
  delete from tsafrir_private.clan_roster m where m.thread=tid and m.uid=u;return jsonb_build_object('ok',true);
 end if;
 if not own_role.accepted then return jsonb_build_object('error','invite');end if;
 update tsafrir_private.clan_roster m set nickname=my_nick where m.thread=tid and m.uid=u and m.nickname<>my_nick;
 if op='invite' then
  if thread_row.owner<>u then return jsonb_build_object('error','owner');end if;
  begin target:=(payload->>'target')::uuid;exception when invalid_text_representation then return jsonb_build_object('error','invalid');end;
  if target is null or not exists(select 1 from tsafrir_private.friendships f where f.state='accepted' and
        least(f.requester,f.recipient)=least(u,target) and greatest(f.requester,f.recipient)=greatest(u,target)) then return jsonb_build_object('error','friends');end if;
  if (select count(*) from tsafrir_private.clan_roster where thread=tid)>=24 or
     (select count(*) from tsafrir_private.clan_roster where uid=target)>=12 then return jsonb_build_object('error','limit');end if;
  insert into tsafrir_private.clan_roster values(tid,target,false,'חבר/ה') on conflict do nothing;
 elsif op in ('post','game') then
  if (select count(*) from tsafrir_private.clan_feed f where f.thread=tid and f.uid=u and f.posted_at>now()-interval '1 minute')>=6 then return jsonb_build_object('error','limit');end if;
  if op='game' then
   begin room:=(payload->>'room')::uuid;exception when invalid_text_representation then return jsonb_build_object('error','invalid');end;
   if not exists(select 1 from tsafrir_private.group_rooms g where g.code=room and g.host=u and g.phase='lobby' and g.made_at>now()-interval '3 minutes') then return jsonb_build_object('error','missing');end if;
   if exists(select 1 from tsafrir_private.clan_feed f where f.thread=tid and f.game=room) then return jsonb_build_object('ok',true);end if;
   line:='פתח/ה חדר למשחק';
  else
   line:=btrim(coalesce(payload->>'body',''));
   if char_length(line) not between 1 and 180 or line~'[[:cntrl:]]' then return jsonb_build_object('error','invalid');end if;
  end if;
  insert into tsafrir_private.clan_feed(thread,uid,body,game) values(tid,u,line,room);
 elsif op<>'read' then return jsonb_build_object('error','invalid');
 end if;
 return jsonb_build_object('id',tid,'label',thread_row.label,'owner',thread_row.owner=u,
  'members',(select count(*) from tsafrir_private.clan_roster m where m.thread=tid and m.accepted),
  'feed',coalesce((select jsonb_agg(to_jsonb(z) order by z.id) from (
     select f.id,f.body,m.nickname,f.uid=u as mine,(f.game is not null) as invitation,
       case when g.phase='lobby' and g.made_at>now()-interval '3 minutes' then f.game end as active_room
     from tsafrir_private.clan_feed f join tsafrir_private.clan_roster m on m.thread=f.thread and m.uid=f.uid
     left join tsafrir_private.group_rooms g on g.code=f.game where f.thread=tid and f.posted_at>now()-interval '7 days'
     order by f.id desc limit 40) z),'[]'::jsonb));
end $$;
revoke all on function tsafrir_private.clan_chat_action(text,uuid,jsonb) from public,anon,authenticated;
grant execute on function tsafrir_private.clan_chat_action(text,uuid,jsonb) to authenticated;
create function public.tsafrir_clan_chat(op text, tid uuid default null,payload jsonb default '{}'::jsonb)
returns jsonb language sql security invoker set search_path='' as $$select tsafrir_private.clan_chat_action(op,tid,payload)$$;
revoke all on function public.tsafrir_clan_chat(text,uuid,jsonb) from public,anon,authenticated;
grant execute on function public.tsafrir_clan_chat(text,uuid,jsonb) to authenticated;
