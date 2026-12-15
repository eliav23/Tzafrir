create or replace function tsafrir_private.clan_unread_action()
returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('id',m.thread,'last',p.last_id::text)),'[]'::jsonb)
 from tsafrir_private.clan_roster m
 cross join lateral (
  select f.id as last_id from tsafrir_private.clan_feed f
  where f.thread=m.thread and f.uid<>m.uid and f.posted_at>now()-interval '7 days'
  order by f.id desc limit 1
 ) p
 where m.uid=(select auth.uid()) and m.accepted
$$;
revoke all on function tsafrir_private.clan_unread_action() from public,anon,authenticated;
grant execute on function tsafrir_private.clan_unread_action() to authenticated;
create or replace function public.tsafrir_clan_unread()
returns jsonb language sql stable security invoker set search_path='' as $$select tsafrir_private.clan_unread_action()$$;
revoke all on function public.tsafrir_clan_unread() from public,anon,authenticated;
grant execute on function public.tsafrir_clan_unread() to authenticated;
