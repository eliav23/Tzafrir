alter table tsafrir_private.duels
 drop constraint duels_code_check,
 add constraint duels_code_check check (code ~ '^([A-F0-9]{10}|[2-9A-HJ-NP-Z]{6})$'),
 add column synced boolean not null default false,
 add column question_no integer not null default 0 check (question_no between 0 and 6),
 add column due_at timestamptz,
 add column revealed_at timestamptz,
 add column host_turns jsonb not null default '[]',
 add column guest_turns jsonb not null default '[]',
 add column host_ready boolean not null default false,
 add column guest_ready boolean not null default false,
 add column rev integer not null default 0;
create function tsafrir_private.short_duel_code() returns text
language sql volatile security invoker set search_path='' as $$
 select string_agg(substr('23456789ABCDEFGHJKLMNPQRSTUVWXYZ',
                         1+get_byte(b.i,g.n)%32,1),'' order by g.n)
 from (select decode(left(replace(pg_catalog.gen_random_uuid()::text,'-',''),12),'hex') as i) b
 cross join generate_series(0,5) g(n);
$$;
revoke all on function tsafrir_private.short_duel_code() from public, anon, authenticated;
create or replace function tsafrir_private.duel_action(p_action text,p_code text,p_target uuid,p_name text,p_res jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 u uuid:=auth.uid(); x tsafrir_private.duels%rowtype;
 code_input text:=upper(trim(coalesce(p_code,'')));
 player_name text:=left(coalesce(nullif(trim(p_name),''),'מכניסט'),16);
 has_clan bool; played jsonb; score int; outcome jsonb;
 previous tsafrir_private.duels%rowtype; rival uuid;
 before_now timestamptz; t int; a text; same_rev integer;
 hs jsonb; gs jsonb; ix int; skipped jsonb:='{"t":-1,"a":""}'::jsonb;
begin
 if u is null then return jsonb_build_object('error','auth'); end if;
 if p_action='list' then
  return coalesce((select jsonb_agg(to_jsonb(z)) from (
   select d.code,d.host_name,d.guest_name,d.state,(d.invited=u and d.guest is null and d.host<>u) as invite
   from tsafrir_private.duels d where d.made_at>now()-interval '24 hours'
   and ((d.invited=u and d.state='waiting') or
        ((d.host=u or d.guest=u) and d.state in ('waiting','ready','playing','finished')))
   order by d.made_at desc limit 12) z),'[]'::jsonb);
 end if;
 if p_action in ('create','create_live') then
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(u::text,717));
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
     and d.state in ('waiting','ready','playing') and d.made_at>now()-interval '24 hours') then
    return jsonb_build_object('error','already_invited'); end if;
  end if;
  code_input:=case when p_action='create_live' then tsafrir_private.short_duel_code() else upper(left(replace(pg_catalog.gen_random_uuid()::text,'-',''),10)) end;
  insert into tsafrir_private.duels(code,series,host,invited,host_name,synced)
   values (code_input,code_input,u,p_target,player_name,p_action='create_live')
   returning * into x;
 else
  if code_input !~ '^([A-F0-9]{10}|[2-9A-HJ-NP-Z]{6})$' then return jsonb_build_object('error','missing'); end if;
  select * into x from tsafrir_private.duels d where d.code=code_input and d.made_at>now()-interval '24 hours' for update;
  if not found then return jsonb_build_object('error','missing'); end if;
  if p_action='join' and u<>x.host and u is distinct from x.guest then
   if x.state<>'waiting' or (x.invited is not null and x.invited<>u) then
    return jsonb_build_object('error','unavailable'); end if;
   if x.invited is not null and x.rematch_of is null and not exists(select 1 from public.scores m join public.scores t on
     m.data->'clan'->>'c'=t.data->'clan'->>'c'
     where m.id=x.host::text and t.id=u::text and coalesce(m.data->'clan'->>'c','')<>'') and
     not exists (select 1 from tsafrir_private.friendships f where f.state='accepted' and
       ((f.requester=u and f.recipient=x.host) or (f.recipient=u and f.requester=x.host))) then
    return jsonb_build_object('error','clan'); end if;
   update tsafrir_private.duels d set guest=u,guest_name=player_name,state='ready',rev=d.rev+1 where d.code=x.code returning * into x;
  elsif p_action='decline' and x.invited=u and x.state='waiting' then
   update tsafrir_private.duels d set state='declined',rev=d.rev+1 where d.code=x.code returning * into x;
  elsif u<>x.host and u is distinct from x.guest then return jsonb_build_object('error','unavailable');
  elsif p_action='start' then
   if x.host<>u or x.state<>'ready' then return jsonb_build_object('error','not_ready'); end if;
   update tsafrir_private.duels d set state='playing',due_at=case when d.synced then clock_timestamp()+interval '35 seconds' end,rev=d.rev+1 where d.code=x.code returning * into x;
  elsif p_action='rematch' then
   if x.state<>'finished' then return jsonb_build_object('error','not_ready'); end if;
   previous:=x;
   select * into x from tsafrir_private.duels d where d.rematch_of=previous.code;
   if not found then
    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(u::text,717));
    if (select count(*) from tsafrir_private.duels d where d.host=u and d.made_at>now()-interval '1 hour')>=12 then
     return jsonb_build_object('error','limit'); end if;
    rival:=case when u=previous.host then previous.guest else previous.host end;
    insert into tsafrir_private.duels(code,series,round_no,host,invited,host_name,rematch_of,synced)
     values (case when previous.synced then tsafrir_private.short_duel_code() else upper(left(replace(pg_catalog.gen_random_uuid()::text,'-',''),10)) end,previous.series,previous.round_no+1,u,rival,player_name,previous.code,previous.synced) returning * into x;
   elsif u<>x.host and x.guest is distinct from u then
    if x.state<>'waiting' or x.invited is distinct from u then return jsonb_build_object('error','unavailable'); end if;
    update tsafrir_private.duels d set guest=u,guest_name=player_name,state='ready',rev=d.rev+1 where d.code=x.code returning * into x;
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
  'guest_name',x.guest_name,'clan',x.invited is not null,'rematch_of',x.rematch_of,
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
$$;
revoke all on function tsafrir_private.duel_action(text,text,uuid,text,jsonb) from public, anon, authenticated;
grant execute on function tsafrir_private.duel_action(text,text,uuid,text,jsonb) to authenticated;
create or replace function public.tsafrir_duel(p_action text,p_code text default null,p_target uuid default null,p_name text default null,p_res jsonb default null)
returns jsonb language sql security invoker set search_path='' as $$
 select tsafrir_private.duel_action(p_action,p_code,p_target,p_name,p_res);
$$;
revoke all on function public.tsafrir_duel(text,text,uuid,text,jsonb) from public, anon, authenticated;
grant execute on function public.tsafrir_duel(text,text,uuid,text,jsonb) to authenticated;
