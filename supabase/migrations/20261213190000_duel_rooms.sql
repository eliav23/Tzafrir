create schema if not exists tsafrir_private;
revoke all on schema tsafrir_private from public, anon, authenticated;
grant usage on schema tsafrir_private to authenticated;
create table if not exists tsafrir_private.duels (
 code text primary key check (code ~ '^[A-F0-9]{10}$'),
 series text not null, round_no integer not null default 1 check(round_no>0),
 host uuid not null, invited uuid, guest uuid,
 host_name text not null, guest_name text,
 state text not null default 'waiting' check (state in ('waiting','ready','playing','finished','cancelled','declined')),
 made_at timestamptz not null default now(),
 host_result jsonb, guest_result jsonb,
 rematch_of text unique references tsafrir_private.duels(code) on delete set null,
 check (host is distinct from guest and host is distinct from invited)
);
alter table tsafrir_private.duels enable row level security;
revoke all on tsafrir_private.duels from public, anon, authenticated;
create index if not exists tsafrir_duel_host on tsafrir_private.duels(host,made_at desc);
create index if not exists tsafrir_duel_guest on tsafrir_private.duels(guest,made_at desc);
create index if not exists tsafrir_duel_invited on tsafrir_private.duels(invited,made_at desc);
create or replace function tsafrir_private.duel_action(p_action text,p_code text,p_target uuid,p_name text,p_res jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 u uuid:=auth.uid(); x tsafrir_private.duels%rowtype;
 code_input text:=upper(trim(coalesce(p_code,'')));
 player_name text:=left(coalesce(nullif(trim(p_name),''),'מכניסט'),16);
 has_clan bool; played jsonb; score int; outcome jsonb;
 previous tsafrir_private.duels%rowtype; rival uuid;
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
 if p_action='create' then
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
  code_input:=upper(left(replace(pg_catalog.gen_random_uuid()::text,'-',''),10));
  insert into tsafrir_private.duels(code,series,host,invited,host_name)
   values (code_input,code_input,u,p_target,player_name)
   returning * into x;
 else
  if code_input !~ '^[A-F0-9]{10}$' then return jsonb_build_object('error','missing'); end if;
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
   update tsafrir_private.duels d set guest=u,guest_name=player_name,state='ready' where d.code=x.code returning * into x;
  elsif p_action='decline' and x.invited=u and x.state='waiting' then
   update tsafrir_private.duels d set state='declined' where d.code=x.code returning * into x;
  elsif u<>x.host and u is distinct from x.guest then return jsonb_build_object('error','unavailable');
  elsif p_action='start' then
   if x.host<>u or x.state<>'ready' then return jsonb_build_object('error','not_ready'); end if;
   update tsafrir_private.duels d set state='playing' where d.code=x.code returning * into x;
  elsif p_action='rematch' then
   if x.state<>'finished' then return jsonb_build_object('error','not_ready'); end if;
   previous:=x;
   select * into x from tsafrir_private.duels d where d.rematch_of=previous.code;
   if not found then
    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(u::text,717));
    if (select count(*) from tsafrir_private.duels d where d.host=u and d.made_at>now()-interval '1 hour')>=12 then
     return jsonb_build_object('error','limit'); end if;
    rival:=case when u=previous.host then previous.guest else previous.host end;
    insert into tsafrir_private.duels(code,series,round_no,host,invited,host_name,rematch_of)
     values (upper(left(replace(pg_catalog.gen_random_uuid()::text,'-',''),10)),previous.series,previous.round_no+1,u,rival,player_name,previous.code) returning * into x;
   elsif u<>x.host and x.guest is distinct from u then
    if x.state<>'waiting' or x.invited is distinct from u then return jsonb_build_object('error','unavailable'); end if;
    update tsafrir_private.duels d set guest=u,guest_name=player_name,state='ready' where d.code=x.code returning * into x;
   end if;
  elsif p_action='cancel' then
   if (x.host<>u and u is distinct from x.guest) or x.state not in ('waiting','ready','playing') then
    return jsonb_build_object('error','unavailable'); end if;
   update tsafrir_private.duels d set state='cancelled' where d.code=x.code returning * into x;
  elsif p_action='finish' then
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
