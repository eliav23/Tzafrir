-- Personal match summaries; no participant IDs, invite codes, chat, or answer text.
create or replace function tsafrir_private.personal_history(p_before timestamptz,p_key text)
returns jsonb language sql stable security definer set search_path='' as $$
with viewer as (select auth.uid() as uid),
entries as (
 select coalesce(d.revealed_at,d.made_at) as played_at,
  md5('duel:'||d.code) as page_key,
  case when d.series like 'v6:%' then 'ranked' else 'duel' end as kind,
  coalesce(to_jsonb(d)->>'technical_reason','') as technical_reason,
  case when to_jsonb(d)->>'technical_winner' is not null
    then to_jsonb(d)->>'technical_winner'=v.uid::text else null end as won,
  jsonb_build_array(
    jsonb_build_object('name',d.host_name,'score',d.host_result->'s','mine',d.host=v.uid),
    jsonb_build_object('name',d.guest_name,'score',d.guest_result->'s','mine',d.guest=v.uid)) as players
 from tsafrir_private.duels d cross join viewer v
 where (d.host=v.uid or d.guest=v.uid) and d.state='finished'
   and d.host_result is not null and d.guest_result is not null
 union all
 select coalesce(g.due,g.made_at),md5('group:'||g.code::text),'group','',null,
  (select jsonb_agg(jsonb_build_object('name',m.nickname,'mine',m.uid=v.uid,'score',
    (select coalesce(sum((array[0,10,15,30,60,85,100])[t.tier+2]),0)
       from tsafrir_private.group_turns t where t.code=g.code and t.uid=m.uid)) order by m.seat)
   from tsafrir_private.group_members m where m.code=g.code)
 from viewer v join tsafrir_private.group_members own on own.uid=v.uid
 join tsafrir_private.group_rooms g on g.code=own.code where g.phase='done'
), page as (
 select * from entries
 where p_before is null or (played_at,page_key)<(p_before,coalesce(p_key,''))
 order by played_at desc,page_key desc limit 21
)
select coalesce(jsonb_agg(to_jsonb(page) order by played_at desc,page_key desc),'[]'::jsonb) from page;
$$;
revoke all on function tsafrir_private.personal_history(timestamptz,text) from public, anon, authenticated;
grant execute on function tsafrir_private.personal_history(timestamptz,text) to authenticated;
create or replace function public.tsafrir_personal_history(p_before timestamptz default null,p_key text default null)
returns jsonb language sql stable security invoker set search_path='' as $$
 select tsafrir_private.personal_history(p_before,p_key);
$$;
revoke all on function public.tsafrir_personal_history(timestamptz,text) from public, anon, authenticated;
grant execute on function public.tsafrir_personal_history(timestamptz,text) to authenticated;
