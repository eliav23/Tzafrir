create table if not exists tsafrir_private.group_pending_turn(
 code uuid not null references tsafrir_private.group_rooms(code) on delete cascade,
 uid uuid not null, round smallint not null check(round between 0 and 6),
 answer_hash text not null, expires_at timestamptz not null,
 primary key(code,uid,round)
);
alter table tsafrir_private.group_pending_turn enable row level security;
revoke all on tsafrir_private.group_pending_turn from public, anon, authenticated;
CREATE OR REPLACE FUNCTION tsafrir_private.group_action(op text, room uuid, payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 u uuid:=auth.uid(); x tsafrir_private.group_rooms%rowtype; seat_found smallint;
 nick text:=left(coalesce(nullif(btrim(payload->>'name'),''),'מכניסט'),16);
 skin text:=left(coalesce(payload->>'look','starter'),24);
 count_members integer; outcome jsonb; target uuid; message_body text;
 i smallint; t smallint; a text; deck_found smallint[]; reciprocal uuid; existing uuid;
 accepted_direct boolean:=false; origin uuid; targets uuid[]; stamp timestamptz; winner uuid; quitter boolean; reason text; presence_validity jsonb;
begin
 if u is null then return jsonb_build_object('error','auth'); end if;
 if payload is not null and (jsonb_typeof(payload)<>'object' or pg_column_size(payload)>1800) then return jsonb_build_object('error','invalid'); end if;
 if skin !~ '^[a-z0-9_]+$' or (skin='phoenix' and not exists(select 1 from public.tsafrir_profile_gifts g where g.player=u and g.gift='phoenix-trio-v1')) then skin:='starter'; end if;
 if op in ('presence_inbox','presence_offline') then
  if payload ? 'tab' then
   if coalesce(payload->>'tab','') !~* '^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$'
      or coalesce(payload->>'seq','') !~ '^[0-9]{1,9}$' then return jsonb_build_object('error','invalid'); end if;
   insert into tsafrir_private.friend_presence_tabs(uid,tab,seq,active,seen_at)
    values(u,(payload->>'tab')::uuid,(payload->>'seq')::int,op='presence_inbox',clock_timestamp())
    on conflict(uid,tab) do update set seq=excluded.seq,active=excluded.active,seen_at=excluded.seen_at
      where friend_presence_tabs.seq<excluded.seq;
   if random()<0.02 then
    delete from tsafrir_private.friend_presence_tabs t where (t.uid,t.tab) in
      (select old.uid,old.tab from tsafrir_private.friend_presence_tabs old where old.seen_at<clock_timestamp()-interval '1 hour'
        order by old.seen_at limit 128 for update skip locked);
   end if;
  elsif op='presence_inbox' then
   insert into tsafrir_private.friend_presence(uid,seen_at) values(u,clock_timestamp())
    on conflict(uid) do update set seen_at=excluded.seen_at
    where friend_presence.seen_at<excluded.seen_at-interval '4 seconds';
  else return jsonb_build_object('error','invalid');
  end if;
  if op='presence_offline' then return jsonb_build_object('ok',true);end if;
  stamp:=clock_timestamp();
  select coalesce(jsonb_agg(p.uid),'[]'::jsonb),coalesce(jsonb_object_agg(p.uid,
    floor(extract(epoch from (p.until_at-stamp))*1000)::int),'{}'::jsonb)
  into outcome,presence_validity
  from (select distinct case when requester=u then recipient else requester end as uid
    from tsafrir_private.friendships
    where state='accepted' and (requester=u or recipient=u)) f
  cross join lateral (select f.uid,tsafrir_private.friend_present_until(f.uid) as until_at offset 0) p
  where p.until_at>stamp;
  return jsonb_build_object('rooms',tsafrir_private.group_action('inbox',null,'{}'::jsonb),'online',outcome,'online_ttl',presence_validity);
 end if;
 if op='invite_visible' then
  update tsafrir_private.group_invites i set delivered_at=clock_timestamp()
   from tsafrir_private.group_rooms q where i.code=room and i.uid=u and i.delivered_at is null
    and q.code=i.code and q.phase='lobby' and q.made_at>clock_timestamp()-interval '3 minutes';
  return jsonb_build_object('ok',true);
 end if;
 if op='rematch' then
  select old.code into origin from tsafrir_private.group_rooms old
   join tsafrir_private.group_members member on member.code=old.code and member.uid=u
   where old.code=room and old.phase='done' and old.made_at>clock_timestamp()-interval '45 minutes';
  if origin is null then return jsonb_build_object('error','missing'); end if;
  perform pg_advisory_xact_lock(hashtextextended(origin::text,4446));
  select pending.code into existing from tsafrir_private.group_rooms pending
   where pending.rematch_of=origin and ((pending.phase='lobby' and pending.made_at>clock_timestamp()-interval '3 minutes')
     or (pending.phase in ('play','reveal') and exists(select 1 from tsafrir_private.group_members p where p.code=pending.code and not p.departed and p.seen_at>clock_timestamp()-interval '45 seconds')))
   order by pending.made_at desc limit 1;
  if existing is not null then
   if exists(select 1 from tsafrir_private.group_members m where m.code=existing and m.uid=u and not m.departed)
     then return tsafrir_private.group_action('state',existing,payload); end if;
   if not exists(select 1 from tsafrir_private.group_invites i where i.code=existing and i.uid=u)
     then return jsonb_build_object('error','started');end if;
   return tsafrir_private.group_action('join',existing,payload);
  end if;
  select array_agg(m.uid order by m.seat) into targets from tsafrir_private.group_members m
   where m.code=origin and m.uid<>u and tsafrir_private.friend_present_until(m.uid)>clock_timestamp();
  if coalesce(cardinality(targets),0)=0 then return jsonb_build_object('error','no_rematch_peer');end if;
  payload:=jsonb_build_object('cap',1+cardinality(targets));
  op:='create'; room:=null;
 end if;
 if op='create' and payload ? 'target' then
  begin target:=(payload->>'target')::uuid;exception when invalid_text_representation then return jsonb_build_object('error','invalid');end;
  if target is null or not exists(select 1 from tsafrir_private.friendships f where f.state='accepted' and
    least(f.requester,f.recipient)=least(u,target) and greatest(f.requester,f.recipient)=greatest(u,target))
    then return jsonb_build_object('error','friends');end if;
  perform pg_advisory_xact_lock(hashtextextended(least(u,target)::text||greatest(u,target)::text,4445));
  select g.code into reciprocal from tsafrir_private.group_invites gi join tsafrir_private.group_rooms g on g.code=gi.code
   where gi.uid=u and g.host=target and g.phase='lobby' and g.made_at>now()-interval '3 minutes' and coalesce(tsafrir_private.clan_offer_end(null,g.code)>clock_timestamp(),true) limit 1;
  if reciprocal is not null then op:='join';room:=reciprocal;
  elsif not coalesce(tsafrir_private.friend_present_until(target)>clock_timestamp(),false)
   then return jsonb_build_object('error','offline_friend');end if;
 end if;
 if op in ('create','join') then
  perform pg_advisory_xact_lock(hashtextextended(u::text,4444));
  if op='create' and target is not null then
   select q.code into existing from tsafrir_private.group_rooms q
    where q.host=u and q.phase='lobby' and q.made_at>now()-interval '3 minutes'
    and tsafrir_private.clan_offer_end(null,q.code) is null order by q.made_at desc limit 1;
   if existing is not null then
    return tsafrir_private.group_action('invite',existing,payload);
   end if;
  end if;
  if exists(select 1 from tsafrir_private.group_members m join tsafrir_private.group_rooms g on g.code=m.code
    where m.uid=u and not m.departed and g.code is distinct from room and g.made_at>now()-interval '45 minutes'
    and ((g.phase in ('play','reveal') and exists(select 1 from tsafrir_private.group_members p where p.code=g.code and not p.departed and p.seen_at>clock_timestamp()-interval '45 seconds')) or (g.phase='lobby' and g.made_at>now()-interval '3 minutes' and coalesce(tsafrir_private.clan_offer_end(null,g.code)>clock_timestamp(),true))))
  then return jsonb_build_object('error','already_room');end if;
 end if;

 if op='inbox' then
  return coalesce((select jsonb_agg(to_jsonb(z)) from (
   select g.code,g.cap,g.phase,g.made_at,(g.rematch_of is not null) as rematch,h.nickname as host,
   exists(select 1 from tsafrir_private.group_invites gi where gi.code=g.code and gi.uid=u) as invited
   from tsafrir_private.group_rooms g join tsafrir_private.group_members h on h.code=g.code and h.uid=g.host
   where g.made_at>now()-interval '45 minutes' and
    ((((g.phase in ('play','reveal') and exists(select 1 from tsafrir_private.group_members p where p.code=g.code and not p.departed and p.seen_at>clock_timestamp()-interval '45 seconds')) or (g.phase='lobby' and g.made_at>now()-interval '3 minutes' and coalesce(tsafrir_private.clan_offer_end(null,g.code)>clock_timestamp(),true))) and exists(select 1 from tsafrir_private.group_members m where m.code=g.code and m.uid=u and not m.departed)) or
     (g.phase='lobby' and g.made_at>now()-interval '3 minutes' and coalesce(tsafrir_private.clan_offer_end(null,g.code)>clock_timestamp(),true) and exists(select 1 from tsafrir_private.group_invites gi where gi.code=g.code and gi.uid=u)))
   order by g.made_at desc limit 20) z),'[]'::jsonb);
 end if;
 if op='create' then
  if coalesce(payload->>'cap','') !~ '^[234]$' then return jsonb_build_object('error','invalid');end if;
  if (select count(*) from tsafrir_private.group_rooms g where g.host=u and g.made_at>now()-interval '1 hour')>=7 then return jsonb_build_object('error','limit');end if;
  insert into tsafrir_private.group_rooms(host,cap,private_pair,rematch_of) values(u,(payload->>'cap')::smallint,target is not null and payload->>'cap'='2',origin) returning * into x;
  insert into tsafrir_private.group_members values(x.code,u,1,nick,skin);
  if target is not null then insert into tsafrir_private.group_invites values(x.code,target);end if;
  if origin is not null then insert into tsafrir_private.group_invites(code,uid) select x.code,chosen.uid from unnest(targets) as chosen(uid);end if;
 else
  select * into x from tsafrir_private.group_rooms g where g.code=room and g.made_at>now()-interval '45 minutes' for update;
  if not found then return jsonb_build_object('error','missing'); end if;
  if (x.phase='closed' and x.technical_reason is null) or (x.phase='lobby' and x.made_at<=now()-interval '3 minutes') then return jsonb_build_object('error','expired');end if;
  if x.phase='lobby' and tsafrir_private.clan_offer_end(null,x.code)<=clock_timestamp() then return jsonb_build_object('error','expired_offer');end if;
  select m.seat into seat_found from tsafrir_private.group_members m where m.code=x.code and m.uid=u;
  if op='decline' then
   delete from tsafrir_private.group_invites gi where gi.code=x.code and gi.uid=u;
   return jsonb_build_object('ok',true);
  elsif op='join' and seat_found is null then
   if x.rematch_of is not null and not exists(select 1 from tsafrir_private.group_invites i where i.code=x.code and i.uid=u)
    then return jsonb_build_object('error','missing');end if;
  if exists(select from tsafrir_private.clan_game_invites i where i.casual=x.code) and not tsafrir_private.clan_can_auto_start(null,x.code,u) then return jsonb_build_object('error','missing');end if;
   if x.phase<>'lobby' then return jsonb_build_object('error','started');end if;
   select s into seat_found from generate_series(1,x.cap) s
    where not exists(select 1 from tsafrir_private.group_members m where m.code=x.code and m.seat=s)
    order by s limit 1;
   if seat_found is null then return jsonb_build_object('error','full');end if;
   accepted_direct:=(x.private_pair or x.rematch_of is not null) and exists(select 1 from tsafrir_private.group_invites gi where gi.code=x.code and gi.uid=u);
   insert into tsafrir_private.group_members values(x.code,u,seat_found,nick,skin);
   delete from tsafrir_private.group_invites gi where gi.code=x.code and gi.uid=u;
   update tsafrir_private.group_rooms set rev=rev+1 where code=x.code returning * into x;
  elsif seat_found is null then return jsonb_build_object('error','missing');
  end if;

  if x.phase in ('play','reveal') and op in ('state','join','turn','leave_play','reserve_turn','release_turn') then
   stamp:=clock_timestamp();
   update tsafrir_private.group_members m set seen_at=stamp where m.code=x.code and m.seen_at is null and not m.departed;
   if op='leave_play' then
    update tsafrir_private.group_members m set departed=true where m.code=x.code and m.uid=u and not m.departed;
    if found then reason:='left'; end if;
   end if;
   update tsafrir_private.group_members m set departed=true
    where m.code=x.code and not m.departed and m.seen_at<=stamp-interval '45 seconds';
   if found and reason is null then reason:='disconnected';end if;
   update tsafrir_private.group_members m set seen_at=stamp
    where m.code=x.code and m.uid=u and not m.departed and (m.seen_at is null or m.seen_at<=stamp-interval '5 seconds');
   select count(*) into count_members from tsafrir_private.group_members m where m.code=x.code and not m.departed;
   if count_members<2 then
    select m.uid into winner from tsafrir_private.group_members m where m.code=x.code and not m.departed;
    update tsafrir_private.group_rooms g set phase=case when winner is null then 'closed' else 'done' end,
     technical_winner=winner,technical_reason=coalesce(reason,'disconnected'),
     technical_visible=x.round+case when x.phase='reveal' then 1 else 0 end,due=stamp,rev=g.rev+1 where g.code=x.code returning * into x;
   elsif reason is not null then
    update tsafrir_private.group_rooms g set rev=g.rev+1 where g.code=x.code returning * into x;
   end if;
   select m.departed into quitter from tsafrir_private.group_members m where m.code=x.code and m.uid=u;
   if quitter and op in ('turn','reserve_turn','release_turn') then return jsonb_build_object('error','left');end if;
  end if;
  select count(*) into count_members from tsafrir_private.group_members m where m.code=x.code and not m.departed;
  if op in ('reserve_turn','release_turn') then
   if coalesce(payload->>'round','') !~ '^[0-6]$' then return jsonb_build_object('error','invalid');end if;
   i:=(payload->>'round')::smallint;a:=btrim(coalesce(payload->>'answer',''));
   if char_length(a) not between 1 and 60 then return jsonb_build_object('error','invalid');end if;
   if x.phase<>'play' or x.round<>i then return jsonb_build_object('error','late');end if;
   if op='release_turn' then
    delete from tsafrir_private.group_pending_turn p where p.code=x.code and p.uid=u and p.round=i and p.answer_hash=md5(a);
    return jsonb_build_object('ok',true);
   end if;
   stamp:=clock_timestamp();
   if stamp>=x.due then return jsonb_build_object('error','late');end if;
   if i=0 and x.due>stamp+interval '30 seconds' then return jsonb_build_object('error','not_ready');end if;
   if exists(select 1 from tsafrir_private.group_turns gt where gt.code=x.code and gt.uid=u and gt.round=i)
    then return jsonb_build_object('error','already_sent');end if;
   insert into tsafrir_private.group_pending_turn(code,uid,round,answer_hash,expires_at)
    values(x.code,u,i,md5(a),least(x.due+interval '12 seconds',stamp+interval '24 seconds'))
    on conflict(code,uid,round) do nothing;
   if not exists(select 1 from tsafrir_private.group_pending_turn p where p.code=x.code and p.uid=u and p.round=i and p.answer_hash=md5(a) and p.expires_at>stamp)
    then return jsonb_build_object('error','checking');end if;
   return jsonb_build_object('ok',true);
  end if;
  -- A timely answer can finish checking; no further typing time is added.
  if x.phase='play' and x.due<=clock_timestamp() and not exists(
   select 1 from tsafrir_private.group_pending_turn p join tsafrir_private.group_members m on m.code=p.code and m.uid=p.uid
   where p.code=x.code and p.round=x.round and not m.departed and p.expires_at>clock_timestamp()
  ) then
   delete from tsafrir_private.group_pending_turn p where p.code=x.code and p.round=x.round;
   update tsafrir_private.group_rooms set phase='reveal',due=clock_timestamp()+interval '7 seconds',rev=rev+1 where code=x.code returning * into x;
  elsif x.phase='reveal' and x.due<=clock_timestamp() then
   update tsafrir_private.group_rooms set phase=case when x.round=6 then 'done' else 'play' end,round=least(x.round+1,6),
    due=case when x.round=6 then null else clock_timestamp()+interval '30 seconds' end,rev=rev+1 where code=x.code returning * into x;
  end if;

  if op='start' or (accepted_direct and count_members=x.cap) then
   if (not accepted_direct and x.host<>u and not (count_members=x.cap and tsafrir_private.clan_can_auto_start(null,x.code,u))) or x.phase<>'lobby' or count_members<2 or (count_members<x.cap and exists (select from tsafrir_private.clan_game_invites i where i.casual=x.code)) then return jsonb_build_object('error','not_ready');end if;
   deck_found:=tsafrir_private.group_fresh_questions(x.code);
   if cardinality(deck_found) is distinct from 7 then return jsonb_build_object('error','not_ready');end if;
   update tsafrir_private.group_members m set seen_at=clock_timestamp() where m.code=x.code;
   update tsafrir_private.group_rooms set phase='play',deck=deck_found,due=clock_timestamp()+interval '34.4 seconds',rev=rev+1 where code=x.code returning * into x;
  elsif op='turn' then
   if coalesce(payload->>'round','') !~ '^[0-6]$' or coalesce(payload->>'tier','') !~ '^(-1|[0-5])$' then return jsonb_build_object('error','invalid');end if;
   i:=(payload->>'round')::smallint;t:=(payload->>'tier')::smallint;a:=btrim(coalesce(payload->>'answer',''));
   if x.phase='play' and x.round=0 and x.due>clock_timestamp()+interval '30 seconds' then return jsonb_build_object('error','not_ready');end if;
   if x.phase<>'play' or x.round<>i or (clock_timestamp()>=x.due and not (t>=0 and exists(
    select 1 from tsafrir_private.group_pending_turn p where p.code=x.code and p.uid=u and p.round=i and p.answer_hash=md5(a)
      and p.expires_at>clock_timestamp()
   ))) then return jsonb_build_object('error','late');end if;
   if char_length(a)>60 or (t>=0 and a='') then return jsonb_build_object('error','invalid');end if;
   insert into tsafrir_private.group_turns values(x.code,u,i,t,case when t<0 then '' else a end) on conflict do nothing;
   delete from tsafrir_private.group_pending_turn p where p.code=x.code and p.uid=u and p.round=i;
   if (select count(*) from tsafrir_private.group_turns z join tsafrir_private.group_members m on m.code=z.code and m.uid=z.uid
    where z.code=x.code and z.round=i and not m.departed)=count_members then
    update tsafrir_private.group_rooms set phase='reveal',due=clock_timestamp()+interval '7 seconds',rev=rev+1 where code=x.code returning * into x;
   end if;
  elsif op='invite' then
   if x.host<>u or x.phase<>'lobby' or coalesce(payload->>'target','') !~ '^[0-9a-fA-F-]{36}$' then return jsonb_build_object('error','invalid');end if;
   begin target:=(payload->>'target')::uuid;exception when invalid_text_representation then return jsonb_build_object('error','invalid');end;
   if not exists(select 1 from tsafrir_private.friendships f where f.state='accepted' and
        least(f.requester,f.recipient)=least(u,target) and greatest(f.requester,f.recipient)=greatest(u,target)) then return jsonb_build_object('error','friends');end if;
   if target=u or x.rematch_of is not null then return jsonb_build_object('error','invalid');end if;
   if not coalesce(tsafrir_private.friend_present_until(target)>clock_timestamp(),false)
    then return jsonb_build_object('error','offline_friend');end if;
   if exists(select 1 from tsafrir_private.group_members m where m.code=x.code and m.uid=target) then return jsonb_build_object('error','already_joined');end if;
   if count_members>=x.cap then return jsonb_build_object('error','full');end if;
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
  elsif op not in ('state','join','leave_play') then return jsonb_build_object('error','invalid');
  end if;
 end if;
 select jsonb_build_object('code',x.code,'cap',x.cap,'host',x.host=u,'rematch',x.rematch_of is not null,'phase',x.phase,'round',x.round,'question',x.deck[x.round+1],
  'invite_delivered',case when x.host=u and x.phase='lobby' then exists(select 1 from tsafrir_private.group_invites i
   where i.code=x.code and i.delivered_at is not null) end,
  'technical_reason',x.technical_reason,'won',case when x.technical_winner is not null then x.technical_winner=u end,
  'judging',x.phase='play' and x.due<=clock_timestamp() and exists(select 1 from tsafrir_private.group_pending_turn p
    join tsafrir_private.group_members m on m.code=p.code and m.uid=p.uid
    where p.code=x.code and p.round=x.round and not m.departed and p.expires_at>clock_timestamp()),
  'remaining',greatest(0,extract(epoch from x.due-clock_timestamp())*1000)::int,'rev',x.rev,
  'players',coalesce((select jsonb_agg(jsonb_build_object('seat',m.seat,'me',m.uid=u,'name',m.nickname,'look',m.look,'departed',m.departed,
    'sent',exists(select 1 from tsafrir_private.group_turns gt where gt.code=m.code and gt.uid=m.uid and gt.round=x.round),
    'points',coalesce((select sum((array[0,10,15,30,60,85,100])[gt.tier+2]) from tsafrir_private.group_turns gt where gt.code=m.code and gt.uid=m.uid and (case when x.technical_visible is not null then gt.round<x.technical_visible else gt.round<x.round or (gt.round=x.round and x.phase in ('reveal','done')) end)),0),
    'answer',case when x.technical_visible is null and x.phase in ('reveal','done') then a.answer end,'tier',case when x.technical_visible is null and x.phase in ('reveal','done') then a.tier end) order by m.seat)
    from tsafrir_private.group_members m left join tsafrir_private.group_turns a on a.code=m.code and a.uid=m.uid and a.round=x.round where m.code=x.code),'[]'::jsonb),
  'chat',coalesce((select jsonb_agg(to_jsonb(z) order by z.id) from (select c.id,m.nickname,c.uid=u as mine,c.body from tsafrir_private.group_chat c join tsafrir_private.group_members m on m.code=c.code and m.uid=c.uid where c.code=x.code order by c.id desc limit 25) z),'[]'::jsonb)) into outcome;
 if x.phase='lobby' and tsafrir_private.clan_offer_end(null,x.code) is not null then
  outcome:=outcome||jsonb_build_object('clan_offer_end',tsafrir_private.clan_offer_end(null,x.code));
 end if;
 return outcome;
end $function$
;
