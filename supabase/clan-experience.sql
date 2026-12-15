begin;
alter table tsafrir_private.clan_threads
 add column if not exists discoverable boolean not null default false,
 add column if not exists invite_key uuid unique,
 add column if not exists crest text;

create or replace function tsafrir_private.guard_clan_label() returns trigger language plpgsql
security definer set search_path='' as $$
declare k text:=lower(regexp_replace(btrim(new.label),'[[:space:]]+',' ','g'));
begin
 if new.label ~ '[[:cntrl:]]' or char_length(k) not between 2 and 24 then
  raise exception 'clan_label_invalid' using errcode='23514';
 end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(k,46211));
 if exists(select from tsafrir_private.clan_threads t where t.id is distinct from new.id and lower(regexp_replace(btrim(t.label),'[[:space:]]+',' ','g'))=k) then
  raise exception 'clan_label_taken' using errcode='23505';
 end if;
 new.label:=regexp_replace(btrim(new.label),'[[:space:]]+',' ','g');
 return new;
end $$;
drop trigger if exists clan_unique_label on tsafrir_private.clan_threads;
create trigger clan_unique_label before insert or update of label on tsafrir_private.clan_threads for each row execute function tsafrir_private.guard_clan_label();
revoke all on function tsafrir_private.guard_clan_label() from public,anon,authenticated;

create or replace function tsafrir_private.guard_clan_capacity() returns trigger language plpgsql
security definer set search_path='' as $$
begin
 if not new.accepted then return new; end if;
 if tg_op='UPDATE' and old.accepted then return new; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(new.thread::text,46212));
 if (select count(*) from tsafrir_private.clan_roster m where m.thread=new.thread and m.accepted)>=30 then
  raise exception 'clan_capacity' using errcode='23514';
 end if;
 return new;
end $$;
drop trigger if exists clan_capacity on tsafrir_private.clan_roster;
create trigger clan_capacity before insert or update of accepted on tsafrir_private.clan_roster for each row execute function tsafrir_private.guard_clan_capacity();
revoke all on function tsafrir_private.guard_clan_capacity() from public,anon,authenticated;

create or replace function tsafrir_private.clan_directory_action(op text,p jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
 me uuid:=auth.uid(); cl tsafrir_private.clan_threads%rowtype; t uuid; token uuid; n text;
 nick text:=left(coalesce(nullif(btrim(p->>'nickname'),''),'מכניסט'),16);
 r uuid; rname text; fcode text; picture text; raw bytea; cnt integer; is_member bool;
begin
 if me is null then return jsonb_build_object('error','auth'); end if;
 if jsonb_typeof(p) is distinct from 'object' or pg_column_size(p)>17000 then return jsonb_build_object('error','invalid'); end if;
 if op='directory' then
  n:=left(coalesce(btrim(p->>'query'),''),36);
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.count desc,x.label) from (
   select c.label,c.invite_key as code,c.crest,(select count(*) from tsafrir_private.clan_roster m where m.thread=c.id and m.accepted) as count
   from tsafrir_private.clan_threads c where c.discoverable and c.invite_key is not null
   and (n='' or position(lower(n) in lower(c.label))>0)
   order by count desc,c.label limit 24) x),'[]'::jsonb);
 end if;
 if op='new' then
  n:=btrim(coalesce(p->>'label',''));
  if char_length(n) not between 2 and 24 then return jsonb_build_object('error','name'); end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(me::text,4488));
  if exists(select from tsafrir_private.clan_roster m where m.uid=me and m.accepted)
   or exists(select from tsafrir_private.clan_threads c where c.owner=me) then return jsonb_build_object('error','membership');end if;
  begin
   insert into tsafrir_private.clan_threads(owner,label,discoverable,invite_key)
   values(me,n,true,pg_catalog.gen_random_uuid()) returning * into cl;
  exception when unique_violation then return jsonb_build_object('error','taken');
  when check_violation then return jsonb_build_object('error','name');
  end;
  insert into tsafrir_private.clan_roster(thread,uid,accepted,nickname) values(cl.id,me,true,nick);
  return jsonb_build_object('id',cl.id,'label',cl.label,'code',cl.invite_key);
 end if;
 if op in ('preview','join') then
  begin token:=(p->>'code')::uuid;exception when invalid_text_representation then return jsonb_build_object('error','missing');end;
  if token is null then return jsonb_build_object('error','missing');end if;
  if op='join' then perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(me::text,4488));end if;
  select c.* into cl from tsafrir_private.clan_threads c where c.invite_key=token;
  if not found then return jsonb_build_object('error','missing');end if;
  if op='join' then select c.* into cl from tsafrir_private.clan_threads c where c.id=cl.id and c.invite_key=token for update;
   if not found then return jsonb_build_object('error','missing');end if;
  end if;
  select count(*) into cnt from tsafrir_private.clan_roster m where m.thread=cl.id and m.accepted;
  select exists(select from tsafrir_private.clan_roster m where m.thread=cl.id and m.uid=me and m.accepted) into is_member;
  if op='preview' then return jsonb_build_object('label',cl.label,'crest',cl.crest,'count',cnt,'joined',is_member);end if;
  if is_member then return jsonb_build_object('id',cl.id,'ok',true);end if;
  if exists(select from tsafrir_private.clan_roster m where m.uid=me and m.accepted) then return jsonb_build_object('error','membership');end if;
  if cnt>=30 then return jsonb_build_object('error','full');end if;
  begin insert into tsafrir_private.clan_roster(thread,uid,accepted,nickname) values(cl.id,me,true,nick)
   on conflict (thread,uid) do update set accepted=true,nickname=excluded.nickname;
  exception when check_violation then return jsonb_build_object('error','full');end;
  return jsonb_build_object('id',cl.id,'ok',true);
 end if;

 begin t:=(p->>'id')::uuid;exception when invalid_text_representation then return jsonb_build_object('error','missing');end;
 select c.* into cl from tsafrir_private.clan_threads c join tsafrir_private.clan_roster m on m.thread=c.id
 where c.id=t and m.uid=me and m.accepted;
 if not found then return jsonb_build_object('error','missing');end if;
 if op in ('invite_key','publish') then
  if cl.owner<>me then return jsonb_build_object('error','owner');end if;
  update tsafrir_private.clan_threads c set invite_key=coalesce(c.invite_key,pg_catalog.gen_random_uuid()),discoverable=(c.discoverable or op='publish') where c.id=t returning c.invite_key into token;
  return jsonb_build_object('ok',true,'code',token);
 elsif op='crest' then
  if cl.owner<>me then return jsonb_build_object('error','owner');end if;
  picture:=p->>'crest';
  if picture is not null then
   if length(picture)>14500 or picture !~ '^data:image/webp;base64,[A-Za-z0-9+/]+={0,2}$' then return jsonb_build_object('error','image');end if;
   begin raw:=decode(split_part(picture,',',2),'base64');exception when others then return jsonb_build_object('error','image');end;
   if octet_length(raw)<20 or substring(raw,1,4)<>convert_to('RIFF','UTF8') or substring(raw,9,4)<>convert_to('WEBP','UTF8') then return jsonb_build_object('error','image');end if;
  end if;
  update tsafrir_private.clan_threads c set crest=picture where c.id=t;
  return jsonb_build_object('ok',true);
 elsif op='profile' then
  return jsonb_build_object('id',t,'label',cl.label,'crest',cl.crest,'code',cl.invite_key,'owner',cl.owner=me,'discoverable',cl.discoverable,
   'count',(select count(*) from tsafrir_private.clan_roster m where m.thread=t and m.accepted),
   'members',coalesce((select jsonb_agg(to_jsonb(x) order by x.trophies desc nulls last,x.name) from (
    select md5(t::text||':'||m.uid::text) as member,m.nickname as name,m.uid=me as me,
     case when tm.visible is distinct from false then tsafrir_private.count_earned_trophies(m.uid) end as trophies,
     f.game_look as look,
     case when jsonb_typeof(s.data->'d')='object' then (select count(*) from jsonb_object_keys(s.data->'d')) else 0 end as days
    from tsafrir_private.clan_roster m left join tsafrir_private.friend_profiles f on f.id=m.uid
    left join tsafrir_private.trophy_map_profiles tm on tm.player=m.uid left join public.scores s on s.id=m.uid::text
    where m.thread=t and m.accepted) x),'[]'::jsonb));
 elsif op='friend' and coalesce(p->>'member','') ~ '^[a-f0-9]{32}$' then
  select m.uid,m.nickname into r,rname from tsafrir_private.clan_roster m where m.thread=t and m.accepted and md5(t::text||':'||m.uid::text)=p->>'member';
  if r is null or r=me then return jsonb_build_object('error','unavailable');end if;
  insert into tsafrir_private.friend_profiles(id,code,nickname)
  select v.id,upper(left(replace(pg_catalog.gen_random_uuid()::text,'-',''),16)),v.nickname
  from (values(me,nick),(r,rname)) v(id,nickname) order by v.id on conflict(id) do nothing;
  select f.code into fcode from tsafrir_private.friend_profiles f where f.id=r;
  return tsafrir_private.friends_action('request',fcode,null,nick);
 end if;
 return jsonb_build_object('error','invalid');
end $$;
revoke all on function tsafrir_private.clan_directory_action(text,jsonb) from public,anon,authenticated;
grant execute on function tsafrir_private.clan_directory_action(text,jsonb) to authenticated;
create or replace function public.tsafrir_clan_directory(op text,p jsonb default '{}'::jsonb) returns jsonb
language sql security invoker set search_path='' as $$select tsafrir_private.clan_directory_action(op,p)$$;
revoke all on function public.tsafrir_clan_directory(text,jsonb) from public,anon,authenticated;
grant execute on function public.tsafrir_clan_directory(text,jsonb) to authenticated;

create table if not exists tsafrir_private.clan_game_invites(
 feed_id bigint primary key references tsafrir_private.clan_feed on delete cascade,
 ranked text references tsafrir_private.duels(code) on delete cascade,
 casual uuid references tsafrir_private.group_rooms(code) on delete cascade,
 cap smallint not null,
 check ((ranked is not null and casual is null and cap=2) or (ranked is null and casual is not null and cap in (2,3,4)))
);
create unique index if not exists clan_game_one_ranked on tsafrir_private.clan_game_invites(ranked) where ranked is not null;
create unique index if not exists clan_game_one_casual on tsafrir_private.clan_game_invites(casual) where casual is not null;
alter table tsafrir_private.clan_game_invites enable row level security;
revoke all on tsafrir_private.clan_game_invites from public,anon,authenticated;

create or replace function tsafrir_private.clan_can_auto_start(ranked_code text, casual_code uuid, player uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select from tsafrir_private.clan_game_invites i join tsafrir_private.clan_feed f on f.id=i.feed_id
 join tsafrir_private.clan_roster m on m.thread=f.thread and m.uid=player and m.accepted
 where (i.ranked=ranked_code or i.casual=casual_code) and f.posted_at>now()-interval '3 minutes')
$$;
revoke all on function tsafrir_private.clan_can_auto_start(text,uuid,uuid) from public,anon,authenticated;

create or replace function public.tsafrir_clan_games(op text,tid uuid,payload jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 u uuid:=auth.uid(); kind text:=payload->>'kind'; cap_text text:=payload->>'cap';
 nick text:=left(coalesce(nullif(btrim(payload->>'name'),''),'שחקן'),16);
 game_row tsafrir_private.clan_game_invites%rowtype; room jsonb; started jsonb;
 feed_no bigint; group_id uuid; rank_id text; display_text text;
begin
 if u is null then return jsonb_build_object('error','auth');end if;
 if tid is null or jsonb_typeof(payload)<>'object' or pg_column_size(payload)>800 then return jsonb_build_object('error','invalid');end if;
 if op <> 'list' then perform 1 from tsafrir_private.clan_threads t where t.id=tid for update;end if;
 if not exists(select from tsafrir_private.clan_roster m where m.thread=tid and m.uid=u and m.accepted) then
  return jsonb_build_object('error','missing');
 end if;
 if op='list' then
  return coalesce((select jsonb_object_agg(z.id, z.attrs) from (
   select f.id::text, jsonb_build_object('game_kind',case when i.ranked is not null then 'ranked' else 'casual' end,'game_cap',i.cap,
    'active_invite',coalesce((d.state in ('waiting','ready') and d.made_at>clock_timestamp()-interval '3 minutes') or (g.phase='lobby' and g.made_at>clock_timestamp()-interval '3 minutes'),false)) attrs
   from tsafrir_private.clan_feed f join tsafrir_private.clan_game_invites i on i.feed_id=f.id
   left join tsafrir_private.duels d on d.code=i.ranked left join tsafrir_private.group_rooms g on g.code=i.casual
   where f.thread=tid and f.posted_at>now()-interval '7 days' order by f.id desc limit 40
  ) z),'{}'::jsonb);
 elsif op='create_game' then
  if kind is null or kind not in ('ranked','casual') or coalesce(cap_text,'') !~ '^[234]$' or (kind='ranked' and cap_text<>'2') then return jsonb_build_object('error','invalid');end if;
  if (select count(*) from tsafrir_private.clan_feed f where f.thread=tid and f.uid=u and f.posted_at>now()-interval '1 minute')>=6 then return jsonb_build_object('error','limit');end if;
  if kind='ranked' then
   room:=tsafrir_private.duel_action('v6_create_live',null,null,nick,payload);
   rank_id:=room->>'code';display_text:='הזמנה לראש בראש על גביעים';
  else
   room:=public.tsafrir_group_room('create',null,payload);
   group_id:=(room->>'code')::uuid;display_text:='הזמנה למשחק חברים · '||cap_text||' שחקנים';
  end if;
  if room ? 'error' then return room;end if;
  insert into tsafrir_private.clan_feed(thread,uid,body) values(tid,u,display_text) returning id into feed_no;
  insert into tsafrir_private.clan_game_invites(feed_id,ranked,casual,cap) values(feed_no,rank_id,group_id,cap_text::smallint);
 elsif op='join_game' then
  if coalesce(payload->>'invite_id','') !~ '^[1-9][0-9]{0,17}$' then return jsonb_build_object('error','missing');end if;
  select i.* into game_row from tsafrir_private.clan_game_invites i join tsafrir_private.clan_feed f on f.id=i.feed_id
   where f.thread=tid and f.id=(payload->>'invite_id')::bigint and f.posted_at>now()-interval '7 days';
  if not found then return jsonb_build_object('error','missing');end if;
  if game_row.ranked is not null then
   kind:='ranked';
   room:=tsafrir_private.duel_action('v6_join',game_row.ranked,null,nick,payload);
   if room->>'state'='ready' then
    started:=tsafrir_private.duel_action('v6_start',game_row.ranked,null,nick,payload);
   end if;
  else
   kind:='casual';
   room:=public.tsafrir_group_room('join',game_row.casual,payload);
   if room->>'phase'='lobby' and jsonb_array_length(room->'players')=game_row.cap then
    started:=public.tsafrir_group_room('start',game_row.casual,payload);
   end if;
  end if;
  if room ? 'error' then return room;end if;
  if started is not null then
   if started ? 'error' then return jsonb_build_object('game_kind',kind,'room',room,'start_error',started->>'error');end if;
   room:=started;
  end if;
 else return jsonb_build_object('error','invalid');
 end if;
 return jsonb_build_object('game_kind',kind,'room',room);
end $$;
revoke all on function public.tsafrir_clan_games(text,uuid,jsonb) from public,anon,authenticated;
grant execute on function public.tsafrir_clan_games(text,uuid,jsonb) to authenticated;

do $migration$
declare fun regprocedure:='tsafrir_private.group_action(text,uuid,jsonb)'::regprocedure;
  body text; definition text;
  needle constant text := $marker$if x.host<>u or x.phase<>'lobby' or count_members<2$marker$;
  patched constant text := $marker$if (x.host<>u and not (count_members=x.cap and tsafrir_private.clan_can_auto_start(null,x.code,u))) or x.phase<>'lobby' or count_members<2$marker$;
begin
 select prosrc into body from pg_catalog.pg_proc where oid=fun;
 if strpos(body,patched)>0 then return;end if;
 if (length(body)-length(replace(body,needle,'')))/length(needle)<>1 then raise exception 'Unexpected group_action start guard'; end if;
 definition:=pg_get_functiondef(fun);
 if strpos(definition,needle)=0 then raise exception 'Start guard missing from group_action';end if;
 execute replace(definition,needle,patched);
end $migration$;
do $migration$
declare fun regprocedure:='tsafrir_private.duel_action(text,text,uuid,text,jsonb)'::regprocedure;
  body text; definition text;
  needle constant text := $marker$if x.host<>u or x.state<>'ready'$marker$;
  patched constant text := $marker$if (x.host<>u and not tsafrir_private.clan_can_auto_start(x.code,null,u)) or x.state<>'ready'$marker$;
begin
 select prosrc into body from pg_catalog.pg_proc where oid=fun;
 if strpos(body,patched)>0 then return;end if;
 if (length(body)-length(replace(body,needle,'')))/length(needle)<>1 then raise exception 'Unexpected duel_action start guard'; end if;
 definition:=pg_get_functiondef(fun);
 if strpos(definition,needle)=0 then raise exception 'Start guard missing from duel_action';end if;
 execute replace(definition,needle,patched);
end $migration$;

-- A clan invitation's short code must not grant chat-only game access to outsiders.
do $migration$
declare f regprocedure:='tsafrir_private.group_action(text,uuid,jsonb)'::regprocedure;
 g text; before text; n text; r text;
begin
 g:=pg_get_functiondef(f);
 n:=$old$elsif op='join' and seat_found is null then$old$;
 r:=$new$elsif op='join' and seat_found is null then
  if exists(select from tsafrir_private.clan_game_invites i where i.casual=x.code) and not tsafrir_private.clan_can_auto_start(null,x.code,u) then return jsonb_build_object('error','missing');end if;$new$;
 before:=g;g:=replace(g,n,r);if before=g then raise exception 'Unexpected clan casual join guard';end if;
 n:=$old$or x.phase<>'lobby' or count_members<2 then return jsonb_build_object('error','not_ready');end if;$old$;
 r:=$new$or x.phase<>'lobby' or count_members<2 or (count_members<x.cap and exists (select from tsafrir_private.clan_game_invites i where i.casual=x.code)) then return jsonb_build_object('error','not_ready');end if;$new$;
 before:=g;g:=replace(g,n,r);if before=g then raise exception 'Unexpected clan casual capacity guard';end if;
 execute g;
 f:='tsafrir_private.duel_action(text,text,uuid,text,jsonb)'::regprocedure;g:=pg_get_functiondef(f);
 n:=$old$if p_action='join' and u<>x.host and u is distinct from x.guest then$old$;
 r:=$new$if p_action='join' and u<>x.host and u is distinct from x.guest then
   if exists(select from tsafrir_private.clan_game_invites i where i.ranked=x.code) and not tsafrir_private.clan_can_auto_start(x.code,null,u) then return jsonb_build_object('error','missing');end if;$new$;
 before:=g;g:=replace(g,n,r);if before=g then raise exception 'Unexpected clan ranked join guard';end if;
 execute g;
end $migration$;

do $migration$
declare
  d text;
  before text;
begin
  d := pg_get_functiondef('tsafrir_private.duel_action(text,text,uuid,text,jsonb)'::regprocedure);
  before:=d;
  d:=replace(d,$old$due_at=case when d.synced then clock_timestamp()+interval '35 seconds' end$old$,$new$due_at=case when d.synced then clock_timestamp()+interval '39.4 seconds' end$new$);
  if before=d then raise exception 'unexpected ranked start deadline';end if;
  before:=d;
  d:=replace(d,$old$if p_action='turn' and before_now<x.due_at and p_res->>'i'=ix::text$old$,$new$if p_action='turn' and before_now<x.due_at and (ix<>0 or x.due_at<=before_now+interval '35 seconds') and p_res->>'i'=ix::text$new$);
  if before=d then raise exception 'unexpected ranked turn guard';end if;
  execute d;
  d:=pg_get_functiondef('tsafrir_private.group_action(text,uuid,jsonb)'::regprocedure);
  before:=d;
  d:=replace(d,$old$set phase='play',deck=deck_found,due=clock_timestamp()+interval '30 seconds'$old$,$new$set phase='play',deck=deck_found,due=clock_timestamp()+interval '34.4 seconds'$new$);
  if before=d then raise exception 'unexpected friends start deadline';end if;
  before:=d;
  d:=replace(d,$old$if x.phase<>'play' or x.round<>i or clock_timestamp()>=x.due then$old$,$new$if x.phase='play' and x.round=0 and x.due>clock_timestamp()+interval '30 seconds' then return jsonb_build_object('error','not_ready');end if;
   if x.phase<>'play' or x.round<>i or clock_timestamp()>=x.due then$new$);
  if before=d then raise exception 'unexpected friends turn guard';end if;
  execute d;
end $migration$;

commit;
