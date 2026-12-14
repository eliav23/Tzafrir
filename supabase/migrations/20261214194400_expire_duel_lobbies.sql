-- Keep expired lobbies out of both inboxes; preserve running games and history.
create or replace function tsafrir_private.group_action(op text, room uuid, payload jsonb)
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
    (((g.phase in ('play','reveal') or (g.phase='lobby' and g.made_at>now()-interval '3 minutes')) and exists(select 1 from tsafrir_private.group_members m where m.code=g.code and m.uid=u)) or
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
CREATE OR REPLACE FUNCTION tsafrir_private.duel_action(p_action text, p_code text, p_target uuid, p_name text, p_res jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
 u uuid:=auth.uid(); x tsafrir_private.duels%rowtype;
 code_input text:=upper(trim(coalesce(p_code,'')));
 player_name text:=left(coalesce(nullif(trim(p_name),''),'מכניסט'),16);
 has_clan bool; played jsonb; score int; outcome jsonb;
 previous tsafrir_private.duels%rowtype; rival uuid; rival_code text;
 before_now timestamptz; t int; a text; same_rev integer;
 future_deck boolean:=left(p_action,3)='v6_';
 upgraded boolean:=left(p_action,3) in ('v5_','v6_');
 modern boolean:=left(p_action,3) in ('v4_','v5_','v6_');
 selected_ids smallint[];
 player_look text:='starter';
 hs jsonb; gs jsonb; ix int; skipped jsonb:='{"t":-1,"a":""}'::jsonb;
begin
 if modern then p_action:=substring(p_action from 4); end if;
 if u is null then return jsonb_build_object('error','auth'); end if;
 if upgraded and p_res->>'look' in ('starter','fox','penguin','gurion','astronaut','capybara','axolotl','owl','dragon','shrimp') then
   player_look:=p_res->>'look';
 end if;
 if p_action='history' then
  return coalesce((select jsonb_agg(to_jsonb(z) order by z.played_at desc, z.match_id desc) from (
   select d.code as match_id, coalesce(d.revealed_at,d.made_at) as played_at,
    case when d.host=u then d.guest_name else d.host_name end as opponent,
    (case when d.host=u then d.host_result else d.guest_result end->>'s')::int as mine,
    (case when d.host=u then d.guest_result else d.host_result end->>'s')::int as theirs
   from tsafrir_private.duels d where (d.host=u or d.guest=u) and d.state='finished'
    and d.host_result is not null and d.guest_result is not null
   order by played_at desc, d.code desc limit 50) z),'[]'::jsonb);
 end if;
 if p_action='list' then
  return coalesce((select jsonb_agg(to_jsonb(z)) from (
   select d.code,d.host_name,d.guest_name,d.state,(d.invited=u and d.guest is null and d.host<>u) as invite
   from tsafrir_private.duels d where d.made_at>now()-interval '24 hours'
   and (d.state not in ('waiting','ready') or d.made_at>now()-interval '3 minutes')
   and (modern or left(d.series,3)<>'v4:') and (upgraded or left(d.series,3)<>'v5:') and (future_deck or left(d.series,3)<>'v6:')
   and ((d.invited=u and d.state='waiting') or
        ((d.host=u or d.guest=u) and d.state in ('waiting','ready','playing')))
   order by d.made_at desc limit 12) z),'[]'::jsonb);
 end if;
 if p_action in ('create','create_live') then
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(u::text,717));
   if exists(select 1 from tsafrir_private.duels d
    where (d.host=u or d.guest=u) and d.state in ('waiting','ready')
      and d.made_at>now()-interval '3 minutes') then return jsonb_build_object('error','already_room');end if;
  if (select count(*) from tsafrir_private.duels d where d.host=u and d.made_at>now()-interval '1 hour')>=12 then
   return jsonb_build_object('error','limit'); end if;
  if p_target is not null then
   if p_target=u then return jsonb_build_object('error','self'); end if;
   select exists(select 1 from public.scores m join public.scores t on
     m.data->'clan'->>'c'=t.data->'clan'->>'c'
     where m.id=u::text and t.id=p_target::text and coalesce(m.data->'clan'->>'c','')<>'') or
     exists (select 1 from tsafrir_private.friendships f where f.state='accepted' and
       ((f.requester=u and f.recipient=p_target) or (f.recipient=u and f.requester=p_target))) into has_clan;
   if not has_clan then return jsonb_build_object('error','clan'); end if;
   if exists(select 1 from tsafrir_private.duels d where d.host=u and d.invited=p_target
     and ((d.state in ('waiting','ready') and d.made_at>now()-interval '3 minutes') or
       (d.state='playing' and d.made_at>now()-interval '24 hours'))) then
    return jsonb_build_object('error','already_invited'); end if;
  end if;
  code_input:=case when p_action='create_live' then tsafrir_private.short_duel_code() else upper(left(replace(pg_catalog.gen_random_uuid()::text,'-',''),10)) end;
  insert into tsafrir_private.duels(code,series,host,invited,host_name,synced,host_look)
   values (code_input,case when future_deck and p_action='create_live' then 'v6:'||code_input when upgraded and p_action='create_live' then 'v5:'||code_input when modern and p_action='create_live' then 'v4:'||code_input else code_input end,u,p_target,player_name,p_action='create_live',player_look)
   returning * into x;
 else
  if code_input !~ '^([A-F0-9]{10}|[2-9A-HJ-NP-Z]{6})$' then return jsonb_build_object('error','missing'); end if;
  if p_action in ('join','rematch') then perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(u::text,717));end if;
  select * into x from tsafrir_private.duels d where d.code=code_input and d.made_at>now()-interval '24 hours' for update;
  if not found then return jsonb_build_object('error','missing'); end if;
  if x.state in ('waiting','ready') and x.made_at<=now()-interval '3 minutes' then
   return jsonb_build_object('error','expired'); end if;
  if p_action='join' and x.state='finished' then return jsonb_build_object('error','unavailable'); end if;
  if not future_deck and left(x.series,3)='v6:' then return jsonb_build_object('error','update_required'); end if;
  if not upgraded and left(x.series,3)='v5:' then return jsonb_build_object('error','update_required'); end if;
  if not modern and left(x.series,3)='v4:' then return jsonb_build_object('error','unavailable'); end if;
  if p_action='join' and u<>x.host and u is distinct from x.guest then
   if exists(select 1 from tsafrir_private.duels d
    where (d.host=u or d.guest=u) and d.state in ('waiting','ready')
      and d.made_at>now()-interval '3 minutes' and d.code<>x.code) then return jsonb_build_object('error','already_room');end if;
   if x.state<>'waiting' or (x.invited is not null and x.invited<>u) then
    return jsonb_build_object('error','unavailable'); end if;
   if x.invited is not null and x.rematch_of is null and not exists(select 1 from public.scores m join public.scores t on
     m.data->'clan'->>'c'=t.data->'clan'->>'c'
     where m.id=x.host::text and t.id=u::text and coalesce(m.data->'clan'->>'c','')<>'') and
     not exists (select 1 from tsafrir_private.friendships f where f.state='accepted' and
       ((f.requester=u and f.recipient=x.host) or (f.recipient=u and f.requester=x.host))) then
    return jsonb_build_object('error','clan'); end if;
   update tsafrir_private.duels d set guest=u,guest_name=player_name,guest_look=player_look,state='ready',rev=d.rev+1 where d.code=x.code returning * into x;
  elsif p_action='decline' and x.invited=u and x.state='waiting' then
   update tsafrir_private.duels d set state='declined',rev=d.rev+1 where d.code=x.code returning * into x;
  elsif u<>x.host and u is distinct from x.guest then return jsonb_build_object('error','unavailable');
  elsif p_action='friend_request' then
   -- Only the two participants of a completed game may request each other.
   if x.state<>'finished' or x.guest is null or x.host_result is null or x.guest_result is null then
    return jsonb_build_object('error','unavailable'); end if;
   rival:=case when u=x.host then x.guest else x.host end;
   -- Ensure both auth identities still exist; existing profiles and codes remain untouched.
   if not exists(select 1 from auth.users where id=rival) or not exists(select 1 from auth.users where id=u) then
    return jsonb_build_object('error','unavailable'); end if;
   insert into tsafrir_private.friend_profiles(id,code,nickname)
    select p.id,upper(left(replace(pg_catalog.gen_random_uuid()::text,'-',''),16)),
     left(coalesce(nullif(btrim(p.nickname),''),'מכניסט'),16)
    from (values (x.host,x.host_name),(x.guest,x.guest_name)) p(id,nickname)
    where not exists(select 1 from tsafrir_private.friend_profiles q where q.id=p.id)
    order by p.id on conflict(id) do nothing;
   select p.code into rival_code from tsafrir_private.friend_profiles p where p.id=rival;
   -- Reuse the existing consent flow, per-sender quota, and decline cooldown.
   return tsafrir_private.friends_action('request',rival_code,null,player_name);
  elsif p_action='start' then
   if x.host<>u or x.state<>'ready' then return jsonb_build_object('error','not_ready'); end if;
   if left(x.series,3) in ('v5:','v6:') then
    -- Serialize starts that share a participant, in stable order.
    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(least(x.host,x.guest)::text,819));
    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(greatest(x.host,x.guest)::text,819));
    select array_agg(chosen.question_id::smallint order by chosen.roll) into selected_ids from (
      with recent as materialized (
       (select d.deck_indices from tsafrir_private.duels d
        where d.deck_started_at is not null and (d.host=x.host or d.guest=x.host)
        order by d.deck_started_at desc,d.code desc limit case when left(x.series,3)='v6:' then 15 else 10 end)
       union all
       (select d.deck_indices from tsafrir_private.duels d
        where d.deck_started_at is not null and (d.host=x.guest or d.guest=x.guest)
        order by d.deck_started_at desc,d.code desc limit case when left(x.series,3)='v6:' then 15 else 10 end)
      ), eligible as (
       select item.question_id,item.family,random() as roll
       from (
        select v.question_id,v.family::text as family
        from unnest(array[9,9,9,4,4,4,4,1,1,1,7,3,8,6,3,2,10,11,11,11,6,6,9,3,3,11,5,11,11,9,10,4,7,11,11,9,8,8,11,5,6,10,4,2,5,2,2,6,4,4,3,3,1,1,1,10,11,6,7,7,7,1,1,1,1,4,4,4,4,4,9,9,9,6,6,6,6,8,8,8,3,3,11,11,10,5,2,2,2,3,11,10,1,1,1,1,1,1,1,1,1,1,1,1,7,7,7,7,7,4,4,4,4,4,4,4,4,4,4,9,9,9,9,9,9,9,9,6,6,6,6,6,8,8,8,8,8,3,3,11,11,11,11,11,11,11,11,11,10,10,10,10,10,10,5,5,5,2,2,2,2,2,1,9,6,7,8,1,1,1,1,1,1,1,1,1,4,4,4,4,4,4,4,4,9,9,9,9,9,9,6,6,6,6,6,8,8,8,8,8,11,11,11,11,11,3,3,3,3,3,10,10,10,10,5,5,5,5,2,2,2,2,2]::smallint[]) with ordinality as v(family,question_id)
        where left(x.series,3)='v5:'
        union all
        select q.question_id::bigint,q.family from tsafrir_private.duel_question_registry_v6 q
        where left(x.series,3)='v6:' and q.enabled
       ) item
       where not exists (select 1 from recent r where item.question_id = any(r.deck_indices))
      ), diversified as (
       select *,row_number() over (partition by family order by roll) as family_pick from eligible
      )
      select question_id,roll from diversified order by family_pick,roll limit 7
    ) chosen;
    if coalesce(cardinality(selected_ids),0) <> 7 then return jsonb_build_object('error','network'); end if;
   end if;
   update tsafrir_private.duels d set state='playing',deck_indices=selected_ids,
       deck_started_at=case when selected_ids is not null then clock_timestamp() end,due_at=case when d.synced then clock_timestamp()+interval '35 seconds' end,rev=d.rev+1 where d.code=x.code returning * into x;
  elsif p_action='rematch' then
   if x.state<>'finished' then return jsonb_build_object('error','not_ready'); end if;
   previous:=x;
   select * into x from tsafrir_private.duels d where d.rematch_of=previous.code;
   if not found then
    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(u::text,717));
   if exists(select 1 from tsafrir_private.duels d
    where (d.host=u or d.guest=u) and d.state in ('waiting','ready')
      and d.made_at>now()-interval '3 minutes') then return jsonb_build_object('error','already_room');end if;
    if (select count(*) from tsafrir_private.duels d where d.host=u and d.made_at>now()-interval '1 hour')>=12 then
     return jsonb_build_object('error','limit'); end if;
    rival:=case when u=previous.host then previous.guest else previous.host end;
    insert into tsafrir_private.duels(code,series,round_no,host,invited,host_name,rematch_of,synced,host_look)
     values (case when previous.synced then tsafrir_private.short_duel_code() else upper(left(replace(pg_catalog.gen_random_uuid()::text,'-',''),10)) end,previous.series,previous.round_no+1,u,rival,player_name,previous.code,previous.synced,player_look) returning * into x;
   elsif not future_deck and left(x.series,3)='v6:' then return jsonb_build_object('error','update_required');
   elsif not upgraded and left(x.series,3)='v5:' then return jsonb_build_object('error','update_required');
   elsif x.state in ('waiting','ready') and x.made_at<=now()-interval '3 minutes' then
    return jsonb_build_object('error','expired');
   elsif x.state not in ('waiting','ready','playing') then
    return jsonb_build_object('error','unavailable');
   elsif u<>x.host and x.guest is distinct from u then
    if x.state<>'waiting' or x.invited is distinct from u then return jsonb_build_object('error','unavailable'); end if;
    if exists(select 1 from tsafrir_private.duels d
    where (d.host=u or d.guest=u) and d.state in ('waiting','ready')
      and d.made_at>now()-interval '3 minutes' and d.code<>x.code) then return jsonb_build_object('error','already_room');end if;
    update tsafrir_private.duels d set guest=u,guest_name=player_name,guest_look=player_look,state='ready',rev=d.rev+1 where d.code=x.code returning * into x;
   end if;
  elsif p_action='cancel' then
   if (x.host<>u and u is distinct from x.guest) or x.state not in ('waiting','ready','playing') then
    return jsonb_build_object('error','unavailable'); end if;
   update tsafrir_private.duels d set state='cancelled',rev=d.rev+1 where d.code=x.code returning * into x;
  elsif x.synced and p_action in ('state','turn','next') then
   if x.state='playing' then
    before_now:=clock_timestamp(); same_rev:=x.rev; ix:=x.question_no;
    if x.revealed_at is null then
     if p_action='turn' and before_now<x.due_at and p_res->>'i'=ix::text
       and ((u=x.host and jsonb_array_length(x.host_turns)=ix) or
            (u=x.guest and jsonb_array_length(x.guest_turns)=ix)) then
       if jsonb_typeof(p_res->'t') is distinct from 'number' or p_res->>'t' !~ '^(-1|[0-5])$'
          or jsonb_typeof(p_res->'a') is distinct from 'string'
          or length(p_res->>'a')>60 or (p_res->>'t'<>'-1' and btrim(p_res->>'a')='') then
         return jsonb_build_object('error','bad_score');
       end if;
       t:=(p_res->>'t')::int; a:=case when t=-1 then '' else btrim(p_res->>'a') end;
       played:=jsonb_build_array(jsonb_build_object('t',t,'a',a));
       if u=x.host then x.host_turns:=x.host_turns||played; else x.guest_turns:=x.guest_turns||played; end if;
       x.rev:=x.rev+1;
     end if;
     if before_now>=x.due_at or (jsonb_array_length(x.host_turns)>ix and jsonb_array_length(x.guest_turns)>ix) then
      if jsonb_array_length(x.host_turns)=ix then x.host_turns:=x.host_turns||jsonb_build_array(skipped); end if;
      if jsonb_array_length(x.guest_turns)=ix then x.guest_turns:=x.guest_turns||jsonb_build_array(skipped); end if;
      x.revealed_at:=before_now; x.rev:=x.rev+1;
      if ix=6 then
       select jsonb_build_object('s',sum((array[0,10,15,30,60,85,100])[(j->>'t')::int+2]),'res',jsonb_agg(j->'t' order by n)) into hs from jsonb_array_elements(x.host_turns) with ordinality k(j,n);
       select jsonb_build_object('s',sum((array[0,10,15,30,60,85,100])[(j->>'t')::int+2]),'res',jsonb_agg(j->'t' order by n)) into gs from jsonb_array_elements(x.guest_turns) with ordinality k(j,n);
       x.host_result:=hs; x.guest_result:=gs; x.state:='finished';
      end if;
     end if;
    elsif p_action='next' and p_res->>'i'=ix::text then
     if u=x.host and not x.host_ready then x.host_ready:=true; x.rev:=x.rev+1; end if;
     if u=x.guest and not x.guest_ready then x.guest_ready:=true; x.rev:=x.rev+1; end if;
     if x.host_ready and x.guest_ready then
      x.question_no:=ix+1; x.due_at:=before_now+interval '35 seconds'; x.revealed_at:=null; x.host_ready:=false; x.guest_ready:=false;
      x.rev:=x.rev+1;
     end if;
    end if;
    if x.rev<>same_rev then
     update tsafrir_private.duels set question_no=x.question_no,due_at=x.due_at,revealed_at=x.revealed_at,
      host_turns=x.host_turns,guest_turns=x.guest_turns,host_ready=x.host_ready,guest_ready=x.guest_ready,
      rev=x.rev,host_result=x.host_result,guest_result=x.guest_result,state=x.state where code=x.code;
    end if;
   end if;
  elsif p_action='finish' and not x.synced then
   if x.state not in ('playing','finished') then return jsonb_build_object('error','not_ready'); end if;
   if (u=x.host and x.host_result is null) or (u=x.guest and x.guest_result is null) then
    if jsonb_typeof(p_res) is distinct from 'array' then
      return jsonb_build_object('error','bad_score'); end if;
    if jsonb_array_length(p_res)<>7 then
      return jsonb_build_object('error','bad_score'); end if;
    if exists (select 1 from jsonb_array_elements(p_res) as e(v)
               where jsonb_typeof(e.v)<>'number' or e.v::text !~ '^(-1|[0-5])$') then
      return jsonb_build_object('error','bad_score'); end if;
    select sum((array[0,10,15,30,60,85,100])[value::int+2])::int into score
      from jsonb_array_elements_text(p_res);
    played:=jsonb_build_object('s',score,'res',p_res);
    update tsafrir_private.duels d set
     host_result=case when u=x.host then played else d.host_result end,
     guest_result=case when u=x.guest then played else d.guest_result end,
     state=case when (u=x.host and d.guest_result is not null) or (u=x.guest and d.host_result is not null) then 'finished' else d.state end
     where d.code=x.code returning * into x;
   end if;
  elsif p_action not in ('join','state') then
   return jsonb_build_object('error','unavailable');
  end if;
 end if;
 outcome:=jsonb_build_object('code',x.code,'series',x.series,'round_no',x.round_no,'state',x.state,'host',u=x.host,'host_name',x.host_name,
  'guest_name',x.guest_name,'host_look',x.host_look,'guest_look',x.guest_look,'deck',x.deck_indices,'clan',x.invited is not null,'rematch_of',x.rematch_of,
  'mine',case when u=x.host then x.host_result else x.guest_result end,
  'other_finished',case when u=x.host then x.guest_result is not null else x.host_result is not null end);
 if x.synced then
  ix:=x.question_no;
  outcome:=outcome||jsonb_build_object('synced',true,'rev',x.rev,'i',ix,'reveal',x.revealed_at is not null,
   'ms_left',greatest(0,ceil(extract(epoch from (x.due_at-clock_timestamp()))*1000)),
   'host_sent',jsonb_array_length(x.host_turns)>ix,'guest_sent',jsonb_array_length(x.guest_turns)>ix,
   'host_ready',x.host_ready,'guest_ready',x.guest_ready,
   'host_turns',case when x.revealed_at is null then x.host_turns-ix else x.host_turns end,
   'guest_turns',case when x.revealed_at is null then x.guest_turns-ix else x.guest_turns end);
 end if;
 if x.state='finished' then outcome:=outcome||jsonb_build_object('host_result',x.host_result,'guest_result',x.guest_result); end if;
 return outcome;
end;
$function$;

