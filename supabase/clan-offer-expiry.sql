create or replace function tsafrir_private.clan_offer_end(rank_code text, group_code uuid)
returns timestamptz language sql stable security definer set search_path='' as $$
 select f.posted_at+interval '90 seconds'
 from tsafrir_private.clan_game_invites i join tsafrir_private.clan_feed f on i.feed_id=f.id
 where i.ranked=rank_code or i.casual=group_code limit 1
$$;
revoke all on function tsafrir_private.clan_offer_end(text,uuid) from public,anon,authenticated;
create or replace function tsafrir_private.clan_can_auto_start(ranked_code text, casual_code uuid, player uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select from tsafrir_private.clan_game_invites i join tsafrir_private.clan_feed f on f.id=i.feed_id
 join tsafrir_private.clan_roster m on m.thread=f.thread and m.uid=player and m.accepted
 where (i.ranked=ranked_code or i.casual=casual_code) and f.posted_at>now()-interval '90 seconds')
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
    'expires_at',f.posted_at+interval '90 seconds','active_invite',f.posted_at>clock_timestamp()-interval '90 seconds' and coalesce((d.state in ('waiting','ready') and d.made_at>clock_timestamp()-interval '90 seconds') or (g.phase='lobby' and g.made_at>clock_timestamp()-interval '90 seconds'),false)) attrs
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
  room:=room||jsonb_build_object('clan_offer_end',tsafrir_private.clan_offer_end(rank_id,group_id));
 elsif op in ('join_game','cancel_game') then
  if coalesce(payload->>'invite_id','') !~ '^[1-9][0-9]{0,17}$' then return jsonb_build_object('error','missing');end if;
  select i.* into game_row from tsafrir_private.clan_game_invites i join tsafrir_private.clan_feed f on f.id=i.feed_id
   where f.thread=tid and f.id=(payload->>'invite_id')::bigint and f.posted_at>now()-interval '7 days';
  if not found then return jsonb_build_object('error','missing');end if;
  if op='cancel_game' then
   if not exists(select from tsafrir_private.clan_feed f where f.id=game_row.feed_id and f.uid=u) then
    return jsonb_build_object('error','owner');
   end if;
   if game_row.ranked is not null then
    room:=tsafrir_private.duel_action('v6_cancel',game_row.ranked,null,nick,payload);
    if room ? 'error' then return room;end if;
    return jsonb_build_object('ok',room->>'state'='cancelled');
   else
    return public.tsafrir_group_room('close',game_row.casual,payload);
   end if;
  end if;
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
do $migration$ declare fn regprocedure:='tsafrir_private.group_action(text,uuid,jsonb)'::regprocedure; d text; prev text; begin d:=pg_get_functiondef(fn);
prev:=d;d:=replace(d,$needle$g.phase='lobby' and g.made_at>now()-interval '3 minutes'$needle$,$patch$g.phase='lobby' and g.made_at>now()-interval '3 minutes' and coalesce(tsafrir_private.clan_offer_end(null,g.code)>clock_timestamp(),true)$patch$);if prev=d then raise exception 'Unexpected offer room function shape';end if;
prev:=d;d:=replace(d,$needle$  select m.seat into seat_found$needle$,$patch$  if x.phase='lobby' and tsafrir_private.clan_offer_end(null,x.code)<=clock_timestamp() then return jsonb_build_object('error','expired_offer');end if;
  select m.seat into seat_found$patch$);if prev=d then raise exception 'Unexpected offer room function shape';end if;
prev:=d;d:=replace(d,$needle$ return outcome;$needle$,$patch$ if x.phase='lobby' and tsafrir_private.clan_offer_end(null,x.code) is not null then
  outcome:=outcome||jsonb_build_object('clan_offer_end',tsafrir_private.clan_offer_end(null,x.code));
 end if;
 return outcome;$patch$);if prev=d then raise exception 'Unexpected offer room function shape';end if;
execute d;end $migration$;
do $migration$ declare fn regprocedure:='tsafrir_private.duel_action(text,text,uuid,text,jsonb)'::regprocedure; d text; prev text; begin d:=pg_get_functiondef(fn);
prev:=d;d:=replace(d,$needle$d.made_at>now()-interval '3 minutes'$needle$,$patch$d.made_at>now()-interval '3 minutes' and coalesce(tsafrir_private.clan_offer_end(d.code,null)>clock_timestamp(),true)$patch$);if prev=d then raise exception 'Unexpected offer room function shape';end if;
prev:=d;d:=replace(d,$needle$  if p_action='join' and x.state='finished'$needle$,$patch$  if x.state in ('waiting','ready') and tsafrir_private.clan_offer_end(x.code,null)<=clock_timestamp() then return jsonb_build_object('error','expired_offer');end if;
  if p_action='join' and x.state='finished'$patch$);if prev=d then raise exception 'Unexpected offer room function shape';end if;
prev:=d;d:=replace(d,$needle$  elsif p_action='cancel' then$needle$,$patch$  elsif p_action='cancel' then
   if tsafrir_private.clan_offer_end(x.code,null) is not null and (u<>x.host or x.state not in ('waiting','ready')) then return jsonb_build_object('error','unavailable');end if;$patch$);if prev=d then raise exception 'Unexpected offer room function shape';end if;
prev:=d;d:=replace(d,$needle$ return outcome;$needle$,$patch$ if x.state in ('waiting','ready') and tsafrir_private.clan_offer_end(x.code,null) is not null then
  outcome:=outcome||jsonb_build_object('clan_offer_end',tsafrir_private.clan_offer_end(x.code,null));
 end if;
 return outcome;$patch$);if prev=d then raise exception 'Unexpected offer room function shape';end if;
execute d;end $migration$;
