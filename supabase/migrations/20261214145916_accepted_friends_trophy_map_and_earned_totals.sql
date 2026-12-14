-- Social trophy previews use counted game results, not arbitrary client totals.
create table tsafrir_private.trophy_map_profiles(
 player uuid primary key references auth.users(id) on delete cascade,
 legacy_seed smallint not null check(legacy_seed in (0,100,250,500,900)),
 appearance text not null check(appearance in ('starter','fox','penguin','gurion','astronaut','capybara','axolotl','owl','dragon','shrimp')),
 visible boolean not null default true
);
alter table tsafrir_private.trophy_map_profiles enable row level security;
revoke all on tsafrir_private.trophy_map_profiles from public,anon,authenticated;
create table tsafrir_private.trophy_daily_credits(
 player uuid references auth.users(id) on delete cascade,
 day date,
 amount smallint not null check(amount between 9 and 15),
 primary key(player,day)
);
alter table tsafrir_private.trophy_daily_credits enable row level security;
revoke all on tsafrir_private.trophy_daily_credits from public,anon,authenticated;

-- Add the exact number correct to the existing daily podium capture, rather than
-- parsing mutable leaderboard rows or counting a separate guest submission.
-- scores arrive from current player only; tally same seven answer tiers as the existing trigger.
create function tsafrir_private.capture_trophy_credit()
returns trigger language plpgsql security definer set search_path='' as $$
declare payload jsonb; valid_count integer;
begin
 if auth.uid() is distinct from new.player or new.day<date '2026-12-15' then return new; end if;
 select s.data->'d'->new.day::text->'res' into payload from public.scores s where s.id=new.player::text;
 if pg_catalog.jsonb_typeof(payload) is distinct from 'array' then return new; end if;
 select count(*) into valid_count from pg_catalog.jsonb_array_elements(payload) e(v) where v::text ~ '^[0-5]$';
 if valid_count between 1 and 7 then
  insert into tsafrir_private.trophy_daily_credits(player,day,amount)
  values(new.player,new.day,8+valid_count) on conflict(player,day) do nothing;
 end if;
 return new;
end;
$$;
revoke all on function tsafrir_private.capture_trophy_credit() from public,anon,authenticated;
create trigger tally_trophies_from_podium after insert on tsafrir_private.daily_podium_entries
for each row execute function tsafrir_private.capture_trophy_credit();

create function tsafrir_private.count_earned_trophies(p_player uuid)
returns integer language sql stable set search_path='' as $$
 select (
  coalesce((select m.legacy_seed from tsafrir_private.trophy_map_profiles m where m.player=p_player),0)
  +coalesce((select sum(c.amount) from tsafrir_private.trophy_daily_credits c where c.player=p_player),0)
  +coalesce((select sum(case when game.mine<=0 then 0 when game.mine>game.theirs then 14 when game.mine=game.theirs then 8 else 4 end)
   from (select (d.host_result->>'s')::int as mine,(d.guest_result->>'s')::int as theirs
     from tsafrir_private.duels d where d.host=p_player and d.state='finished'
       and d.host_result is not null and d.guest_result is not null
       and coalesce(d.revealed_at,d.made_at)>=timestamptz '2026-12-14T14:21:00Z'
     union all
     select (d.guest_result->>'s')::int,(d.host_result->>'s')::int
     from tsafrir_private.duels d where d.guest=p_player and d.state='finished'
       and d.host_result is not null and d.guest_result is not null
       and coalesce(d.revealed_at,d.made_at)>=timestamptz '2026-12-14T14:21:00Z') game),0)
 )::integer
$$;
revoke all on function tsafrir_private.count_earned_trophies(uuid) from public,anon,authenticated;

create function public.tsafrir_trophy_map(p_seed integer default null,p_look text default null,p_visible boolean default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare me uuid:=auth.uid(); items jsonb; fixed_seed smallint:=0; my_visible boolean;
begin
 if me is null then return jsonb_build_object('error','auth'); end if;
 if p_seed in (0,100,250,500,900) and exists(
  select 1 from auth.users u where u.id=me and u.created_at < timestamptz '2026-12-14T14:24:00Z'
 ) then fixed_seed:=p_seed::smallint; end if;
 if p_look is not null and p_look not in ('starter','fox','penguin','gurion','astronaut','capybara','axolotl','owl','dragon','shrimp')
 then p_look:=null; end if;
 if p_seed is not null or p_look is not null or p_visible is not null then
  insert into tsafrir_private.trophy_map_profiles as m(player,legacy_seed,appearance,visible)
  values(me,fixed_seed,coalesce(p_look,'starter'),coalesce(p_visible,true))
  on conflict(player) do update set appearance=coalesce(p_look,m.appearance),visible=coalesce(p_visible,m.visible)
  where (p_look is not null and p_look is distinct from m.appearance) or (p_visible is not null and p_visible is distinct from m.visible);
 end if;
 select m.visible into my_visible from tsafrir_private.trophy_map_profiles m where m.player=me;
 select coalesce(jsonb_agg(jsonb_build_object(
   'name',x.nickname,'look',x.appearance,'trophies',x.total) order by x.total desc,x.nickname),'[]'::jsonb)
 into items from (
  with accepted as (
   select f.recipient as id from tsafrir_private.friendships f where f.requester=me and f.state='accepted'
   union
   select f.requester from tsafrir_private.friendships f where f.recipient=me and f.state='accepted'
  )
  select left(coalesce(nullif(p.nickname,''),'חבר'),16) as nickname,
   coalesce(m.appearance,'starter') as appearance,
   tsafrir_private.count_earned_trophies(a.id) as total
  from accepted a join tsafrir_private.friend_profiles p on p.id=a.id
  left join tsafrir_private.trophy_map_profiles m on m.player=a.id
  where m.visible is distinct from false
 ) x;
 return jsonb_build_object('mine',tsafrir_private.count_earned_trophies(me),'visible',coalesce(my_visible,true),'friends',items);
end;
$$;
revoke all on function public.tsafrir_trophy_map(integer,text,boolean) from public,anon,authenticated;
grant execute on function public.tsafrir_trophy_map(integer,text,boolean) to authenticated;
