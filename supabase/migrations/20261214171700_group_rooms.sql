-- Additive online rooms. No changes to ranked duel, scores or existing clans.
create table tsafrir_private.group_rooms (
 code uuid primary key default gen_random_uuid(), host uuid not null references auth.users on delete cascade,
 cap smallint not null check(cap between 2 and 4), made_at timestamptz not null default now(),
 phase text not null default 'lobby' check(phase in ('lobby','play','reveal','done','closed')),
 round smallint not null default 0 check(round between 0 and 6), due timestamptz,
 deck smallint[], rev integer not null default 0
);
create table tsafrir_private.group_members (
 code uuid references tsafrir_private.group_rooms on delete cascade, uid uuid references auth.users on delete cascade,
 seat smallint not null check(seat between 1 and 4), nickname text not null, look text not null,
 primary key(code,uid), unique(code,seat)
);
create table tsafrir_private.group_turns (
 code uuid, uid uuid, round smallint not null check(round between 0 and 6),
 tier smallint not null check(tier between -1 and 5), answer text not null check(char_length(answer)<=60),
 primary key(code,uid,round), foreign key(code,uid) references tsafrir_private.group_members on delete cascade
);
create table tsafrir_private.group_invites (
 code uuid references tsafrir_private.group_rooms on delete cascade, uid uuid references auth.users on delete cascade,
 primary key(code,uid)
);
create table tsafrir_private.group_chat (
 id bigint generated always as identity primary key, code uuid, uid uuid,
 sent_at timestamptz not null default now(), body text not null check(char_length(body) between 1 and 180),
 foreign key(code,uid) references tsafrir_private.group_members on delete cascade
);
create index on tsafrir_private.group_invites(uid,code);
create index on tsafrir_private.group_members(uid,code);
create index on tsafrir_private.group_chat(code,id desc);
create index on tsafrir_private.group_rooms(host,made_at desc);
alter table tsafrir_private.group_rooms enable row level security;
alter table tsafrir_private.group_members enable row level security;
alter table tsafrir_private.group_turns enable row level security;
alter table tsafrir_private.group_invites enable row level security;
alter table tsafrir_private.group_chat enable row level security;
revoke all on tsafrir_private.group_rooms,tsafrir_private.group_members,tsafrir_private.group_turns,tsafrir_private.group_invites,tsafrir_private.group_chat from public,anon,authenticated;

create function tsafrir_private.group_action(op text, room uuid, payload jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 u uuid:=auth.uid(); x tsafrir_private.group_rooms%rowtype; seat_found smallint;
 nick text:=left(coalesce(nullif(btrim(payload->>'name'),''),'מכניסט'),16);
 skin text:=left(coalesce(payload->>'look','starter'),24);
 count_members integer; outcome jsonb; target uuid; message_body text;
 i smallint; t smallint; a text; deck_found smallint[]; reciprocal uuid;
begin
 if u is null then return jsonb_build_object('error','auth'); end if;
 if payload is not null and (jsonb_typeof(payload)<>'object' or pg_column_size(payload)>1800) then return jsonb_build_object('error','invalid'); end if;
 if skin !~ '^[a-z0-9_]+$' then skin:='starter'; end if;
 if op='create' and payload ? 'target' then
  begin target:=(payload->>'target')::uuid;exception when invalid_text_representation then return jsonb_build_object('error','invalid');end;
  if target is null or not exists(select 1 from tsafrir_private.friendships f where f.state='accepted' and
    least(f.requester,f.recipient)=least(u,target) and greatest(f.requester,f.recipient)=greatest(u,target))
    then return jsonb_build_object('error','friends');end if;
  perform pg_advisory_xact_lock(hashtextextended(least(u,target)::text||greatest(u,target)::text,4445));
  select g.code into reciprocal from tsafrir_private.group_invites gi join tsafrir_private.group_rooms g on g.code=gi.code
   where gi.uid=u and g.host=target and g.phase='lobby' and g.made_at>now()-interval '3 minutes' limit 1;
  if reciprocal is not null then op:='join';room:=reciprocal;end if;
 end if;
 if op in ('create','join') then
  perform pg_advisory_xact_lock(hashtextextended(u::text,4444));
  if exists(select 1 from tsafrir_private.group_members m join tsafrir_private.group_rooms g on g.code=m.code
    where m.uid=u and g.code is distinct from room and g.made_at>now()-interval '45 minutes'
    and (g.phase in ('play','reveal') or (g.phase='lobby' and g.made_at>now()-interval '3 minutes')))
  then return jsonb_build_object('error','already_room');end if;
 end if;

 if op='inbox' then
  return coalesce((select jsonb_agg(to_jsonb(z)) from (
   select g.code,g.cap,g.phase,g.made_at,h.nickname as host,
   exists(select 1 from tsafrir_private.group_invites gi where gi.code=g.code and gi.uid=u) as invited
   from tsafrir_private.group_rooms g join tsafrir_private.group_members h on h.code=g.code and h.uid=g.host
   where g.made_at>now()-interval '45 minutes' and
    ((g.phase in ('lobby','play','reveal') and exists(select 1 from tsafrir_private.group_members m where m.code=g.code and m.uid=u)) or
     (g.phase='lobby' and g.made_at>now()-interval '3 minutes' and exists(select 1 from tsafrir_private.group_invites gi where gi.code=g.code and gi.uid=u)))
   order by g.made_at desc limit 20) z),'[]'::jsonb);
 end if;
 if op='create' then
  if coalesce(payload->>'cap','') !~ '^[234]$' then return jsonb_build_object('error','invalid');end if;
  if (select count(*) from tsafrir_private.group_rooms g where g.host=u and g.made_at>now()-interval '1 hour')>=7 then return jsonb_build_object('error','limit');end if;
  insert into tsafrir_private.group_rooms(host,cap) values(u,(payload->>'cap')::smallint) returning * into x;
  insert into tsafrir_private.group_members values(x.code,u,1,nick,skin);
  if target is not null then insert into tsafrir_private.group_invites values(x.code,target);end if;
 else
  select * into x from tsafrir_private.group_rooms g where g.code=room and g.made_at>now()-interval '45 minutes' for update;
  if not found then return jsonb_build_object('error','missing'); end if;
  if x.phase='closed' or (x.phase='lobby' and x.made_at<=now()-interval '3 minutes') then return jsonb_build_object('error','expired');end if;
  select m.seat into seat_found from tsafrir_private.group_members m where m.code=x.code and m.uid=u;
  if op='decline' then
   delete from tsafrir_private.group_invites gi where gi.code=x.code and gi.uid=u;
   return jsonb_build_object('ok',true);
  elsif op='join' and seat_found is null then
   if x.phase<>'lobby' then return jsonb_build_object('error','started');end if;
   select s into seat_found from generate_series(1,x.cap) s
    where not exists(select 1 from tsafrir_private.group_members m where m.code=x.code and m.seat=s)
    order by s limit 1;
   if seat_found is null then return jsonb_build_object('error','full');end if;
   insert into tsafrir_private.group_members values(x.code,u,seat_found,nick,skin);
   delete from tsafrir_private.group_invites gi where gi.code=x.code and gi.uid=u;
   update tsafrir_private.group_rooms set rev=rev+1 where code=x.code returning * into x;
  elsif seat_found is null then return jsonb_build_object('error','missing');
  end if;

  select count(*) into count_members from tsafrir_private.group_members m where m.code=x.code;
  -- Server time controls transitions; never reveal unfinished players' input early.
  if x.phase='play' and x.due<=clock_timestamp() then
   update tsafrir_private.group_rooms set phase='reveal',due=clock_timestamp()+interval '7 seconds',rev=rev+1 where code=x.code returning * into x;
  elsif x.phase='reveal' and x.due<=clock_timestamp() then
   update tsafrir_private.group_rooms set phase=case when x.round=6 then 'done' else 'play' end,round=least(x.round+1,6),
    due=case when x.round=6 then null else clock_timestamp()+interval '30 seconds' end,rev=rev+1 where code=x.code returning * into x;
  end if;

  if op='start' then
   if x.host<>u or x.phase<>'lobby' or count_members<2 then return jsonb_build_object('error','not_ready');end if;
   select array_agg(qid order by ord,roll) into deck_found from (
    select a.question_id as qid,row_number() over(partition by a.family order by a.r) as ord,a.r as roll from (
     select d.question_id,d.family,random() as r from tsafrir_private.duel_question_registry_v6 d
     where d.enabled and d.question_id<=306 and not exists(
      select 1 from (select g.deck from tsafrir_private.group_rooms g where g.host=x.host and g.code<>x.code and g.deck is not null order by g.made_at desc limit 7) recent where d.question_id=any(recent.deck))
    ) a
   order by ord,roll limit 7) selected;
   if cardinality(deck_found) is distinct from 7 then return jsonb_build_object('error','not_ready');end if;
   update tsafrir_private.group_rooms set phase='play',deck=deck_found,due=clock_timestamp()+interval '30 seconds',rev=rev+1 where code=x.code returning * into x;
  elsif op='turn' then
   if coalesce(payload->>'round','') !~ '^[0-6]$' or coalesce(payload->>'tier','') !~ '^(-1|[0-5])$' then return jsonb_build_object('error','invalid');end if;
   i:=(payload->>'round')::smallint;t:=(payload->>'tier')::smallint;a:=btrim(coalesce(payload->>'answer',''));
   if x.phase<>'play' or x.round<>i or clock_timestamp()>=x.due then return jsonb_build_object('error','late');end if;
   if char_length(a)>60 or (t>=0 and a='') then return jsonb_build_object('error','invalid');end if;
   insert into tsafrir_private.group_turns values(x.code,u,i,t,case when t<0 then '' else a end) on conflict do nothing;
   if (select count(*) from tsafrir_private.group_turns z where z.code=x.code and z.round=i)=count_members then
    update tsafrir_private.group_rooms set phase='reveal',due=clock_timestamp()+interval '7 seconds',rev=rev+1 where code=x.code returning * into x;
   end if;
  elsif op='invite' then
   if x.host<>u or x.phase<>'lobby' or coalesce(payload->>'target','') !~ '^[0-9a-fA-F-]{36}$' then return jsonb_build_object('error','invalid');end if;
   begin target:=(payload->>'target')::uuid;exception when invalid_text_representation then return jsonb_build_object('error','invalid');end;
   if not exists(select 1 from tsafrir_private.friendships f where f.state='accepted' and
        least(f.requester,f.recipient)=least(u,target) and greatest(f.requester,f.recipient)=greatest(u,target)) then return jsonb_build_object('error','friends');end if;
   if (select count(*) from tsafrir_private.group_invites gi where gi.code=x.code)>=12 then return jsonb_build_object('error','limit');end if;
   insert into tsafrir_private.group_invites values(x.code,target) on conflict do nothing;
  elsif op='close' then
   if x.host<>u or x.phase<>'lobby' then return jsonb_build_object('error','invalid');end if;
   update tsafrir_private.group_rooms set phase='closed',rev=rev+1 where code=x.code;
   return jsonb_build_object('ok',true);
  elsif op='leave' then
   if x.phase<>'lobby' or x.host=u then return jsonb_build_object('error','invalid');end if;
   delete from tsafrir_private.group_members m where m.code=x.code and m.uid=u;
   update tsafrir_private.group_rooms set rev=rev+1 where code=x.code;
   return jsonb_build_object('ok',true);
  elsif op='chat' then
   if x.phase<>'lobby' then return jsonb_build_object('error','started');end if;
   message_body:=btrim(coalesce(payload->>'body',''));
   if char_length(message_body) not between 1 and 180 or message_body~'[[:cntrl:]]' then return jsonb_build_object('error','invalid');end if;
   if (select count(*) from tsafrir_private.group_chat c where c.code=x.code and c.uid=u and c.sent_at>now()-interval '1 minute')>=7 then return jsonb_build_object('error','limit');end if;
   insert into tsafrir_private.group_chat(code,uid,body) values(x.code,u,message_body);
  elsif op not in ('state','join') then return jsonb_build_object('error','invalid');
  end if;
 end if;
 select jsonb_build_object('code',x.code,'cap',x.cap,'host',x.host=u,'phase',x.phase,'round',x.round,'question',x.deck[x.round+1],
  'remaining',greatest(0,extract(epoch from x.due-clock_timestamp())*1000)::int,'rev',x.rev,
  'players',coalesce((select jsonb_agg(jsonb_build_object('seat',m.seat,'me',m.uid=u,'name',m.nickname,'look',m.look,
    'sent',exists(select 1 from tsafrir_private.group_turns gt where gt.code=m.code and gt.uid=m.uid and gt.round=x.round),
    'points',coalesce((select sum((array[0,10,15,30,60,85,100])[gt.tier+2]) from tsafrir_private.group_turns gt where gt.code=m.code and gt.uid=m.uid and (gt.round<x.round or (gt.round=x.round and x.phase in ('reveal','done')))),0),
    'answer',case when x.phase in ('reveal','done') then a.answer end,'tier',case when x.phase in ('reveal','done') then a.tier end) order by m.seat)
    from tsafrir_private.group_members m left join tsafrir_private.group_turns a on a.code=m.code and a.uid=m.uid and a.round=x.round where m.code=x.code),'[]'::jsonb),
  'chat',coalesce((select jsonb_agg(to_jsonb(z) order by z.id) from (select c.id,m.nickname,c.uid=u as mine,c.body from tsafrir_private.group_chat c join tsafrir_private.group_members m on m.code=c.code and m.uid=c.uid where c.code=x.code order by c.id desc limit 25) z),'[]'::jsonb)) into outcome;
 return outcome;
end $$;
revoke all on function tsafrir_private.group_action(text,uuid,jsonb) from public,anon,authenticated;
grant execute on function tsafrir_private.group_action(text,uuid,jsonb) to authenticated;
create function public.tsafrir_group_room(op text, room uuid default null, payload jsonb default '{}'::jsonb)
returns jsonb language sql security invoker set search_path='' as $$
 select tsafrir_private.group_action(op,room,payload)
$$;
revoke all on function public.tsafrir_group_room(text,uuid,jsonb) from public,anon,authenticated;
grant execute on function public.tsafrir_group_room(text,uuid,jsonb) to authenticated;
