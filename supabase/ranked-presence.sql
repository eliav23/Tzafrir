alter table tsafrir_private.duels
 add column if not exists host_seen timestamptz,
 add column if not exists guest_seen timestamptz,
 add column if not exists technical_winner uuid,
 add column if not exists technical_reason text check(technical_reason in ('left','disconnected'));

create or replace function tsafrir_private.duel_presence(c text, player uuid, op text)
returns tsafrir_private.duels language plpgsql security invoker set search_path='' as $$
declare x tsafrir_private.duels%rowtype; clock_now timestamptz:=clock_timestamp();
 host_here bool; guest_here bool; initializing bool; win uuid; reason text; visible_rounds int; h jsonb; g jsonb; hs jsonb; gs jsonb;
begin
 select * into x from tsafrir_private.duels where code=c for update;
 if x.state is distinct from 'playing' or not x.synced or x.guest is null or (player is distinct from x.host and player is distinct from x.guest)
  or op not in ('leave_play','state','turn','next') then return x;end if;
 host_here:=coalesce(x.host_seen,x.deck_started_at,clock_now)>clock_now-interval '45 seconds';
 guest_here:=coalesce(x.guest_seen,x.deck_started_at,clock_now)>clock_now-interval '45 seconds';
 -- A match that was in progress during migration gets a fresh starting window.
 initializing:=x.host_seen is null and x.guest_seen is null;
 if initializing then
  x.host_seen:=clock_now;x.guest_seen:=clock_now;host_here:=true;guest_here:=true;
 end if;
 if op='leave_play' then
  win:=case when player=x.host and guest_here then x.guest when player=x.guest and host_here then x.host end;
  reason:=case when win is not null then 'left' end;
 elsif host_here and not guest_here and player=x.host then win:=x.host;reason:='disconnected';
 elsif guest_here and not host_here and player=x.guest then win:=x.guest;reason:='disconnected';
 end if;
 if win is null and op<>'leave_play' and (host_here or guest_here) then
  if not initializing and (case when player=x.host then x.host_seen else x.guest_seen end)>clock_now-interval '5 seconds' then return x;end if;
  update tsafrir_private.duels d set host_seen=case when player=x.host then clock_now else x.host_seen end,
   guest_seen=case when player=x.guest then clock_now else x.guest_seen end where d.code=c returning * into x;
  return x;
 end if;
 -- Do not publish the hidden current round or synthesize answers. Keep already shared scores.
 visible_rounds:=x.question_no+case when x.revealed_at is null then 0 else 1 end;
 select coalesce(jsonb_agg(j order by n),'[]') into h from jsonb_array_elements(x.host_turns) with ordinality a(j,n) where n<=visible_rounds;
 select coalesce(jsonb_agg(j order by n),'[]') into g from jsonb_array_elements(x.guest_turns) with ordinality a(j,n) where n<=visible_rounds;
 select jsonb_build_object('s',coalesce(sum((array[0,10,15,30,60,85,100])[(j->>'t')::int+2]),0),'res',coalesce(jsonb_agg(j->'t' order by n),'[]')) into hs from jsonb_array_elements(h) with ordinality a(j,n);
 select jsonb_build_object('s',coalesce(sum((array[0,10,15,30,60,85,100])[(j->>'t')::int+2]),0),'res',coalesce(jsonb_agg(j->'t' order by n),'[]')) into gs from jsonb_array_elements(g) with ordinality a(j,n);
 update tsafrir_private.duels d set state=case when win is null then 'cancelled' else 'finished' end,
  technical_winner=win,technical_reason=reason,rev=d.rev+1,
  revealed_at=case when win is not null then clock_now else d.revealed_at end,
  host_turns=h,guest_turns=g,host_result=case when win is not null then hs end,guest_result=case when win is not null then gs end
 where d.code=c returning * into x;
 return x;
end $$;
revoke all on function tsafrir_private.duel_presence(text,uuid,text) from public,anon,authenticated;
do $m$ declare fn regprocedure:='tsafrir_private.duel_action(text,text,uuid,text,jsonb)'::regprocedure;d text;prev text;begin d:=pg_get_functiondef(fn);
prev:=d;d:=replace(d,$needle$(case when d.host=u then d.guest_result else d.host_result end->>'s')::int as theirs$needle$,$patch$(case when d.host=u then d.guest_result else d.host_result end->>'s')::int as theirs, d.technical_winner is not null as technical, case when d.technical_winner is not null then d.technical_winner=u end as won, d.technical_reason$patch$);if prev=d then raise exception 'Unexpected technical match function shape';end if;
prev:=d;d:=replace(d,$needle$  if p_action='join' and x.state='finished'$needle$,$patch$  if x.state='playing' and x.synced and (u=x.host or u=x.guest) and p_action in ('state','turn','next','leave_play') then
   x:=tsafrir_private.duel_presence(x.code,u,p_action);
   if x.state<>'playing' then p_action:='state';end if;
  end if;
  if p_action='join' and x.state='finished'$patch$);if prev=d then raise exception 'Unexpected technical match function shape';end if;
prev:=d;d:=replace(d,$needle$set state='playing',deck_indices=selected_ids,$needle$,$patch$set state='playing',host_seen=clock_timestamp(),guest_seen=clock_timestamp(),deck_indices=selected_ids,$patch$);if prev=d then raise exception 'Unexpected technical match function shape';end if;
prev:=d;d:=replace(d,$needle$  elsif p_action='cancel' then$needle$,$patch$  elsif p_action='leave_play' and x.state in ('finished','cancelled') and (u=x.host or u=x.guest) then
   null; -- idempotent repeat of a leave after settlement
  elsif p_action='cancel' then$patch$);if prev=d then raise exception 'Unexpected technical match function shape';end if;
prev:=d;d:=replace(d,$needle$'host_result',x.host_result,'guest_result',x.guest_result); end if;$needle$,$patch$'host_result',x.host_result,'guest_result',x.guest_result,'technical',x.technical_winner is not null,'won',case when x.technical_winner is not null then x.technical_winner=u end,'technical_reason',x.technical_reason); end if;$patch$);if prev=d then raise exception 'Unexpected technical match function shape';end if;
execute d;end $m$;
do $m$ declare fn regprocedure:='tsafrir_private.count_earned_trophies(uuid)'::regprocedure;d text;prev text;begin d:=pg_get_functiondef(fn);
prev:=d;d:=replace(d,$needle$d.state='finished'$needle$,$patch$d.state='finished' and d.technical_winner is null$patch$);if prev=d then raise exception 'Unexpected technical match function shape';end if;
execute d;end $m$;
