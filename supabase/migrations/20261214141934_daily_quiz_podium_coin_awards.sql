-- Existing client score checks are structural, not proof of play. This ledger prevents
-- changing ranked scores after receipt and does not change existing scoreboard uploads.
create table tsafrir_private.daily_podium_entries (
  day date not null,
  player uuid not null,
  score smallint not null check (score between 0 and 700),
  primary key(day,player)
);
alter table tsafrir_private.daily_podium_entries enable row level security;
revoke all on tsafrir_private.daily_podium_entries from public, anon, authenticated;
create index daily_podium_ranked on tsafrir_private.daily_podium_entries(day,score desc,player);
create index daily_podium_player_history on tsafrir_private.daily_podium_entries(player,day desc) include(score);

create function tsafrir_private.capture_daily_podium()
returns trigger language plpgsql security definer set search_path='' as $$
declare
  game_day date:=(pg_catalog.clock_timestamp() at time zone 'Asia/Jerusalem')::date;
  player_id uuid:=auth.uid();
  item jsonb;
  picks jsonb;
  points integer;
begin
  if player_id is null or new.id<>player_id::text then return new; end if;
  if game_day<date '2026-12-15' then return new; end if; -- first full Israeli day
  item:=new.data->'d'->(game_day::text);
  if pg_catalog.jsonb_typeof(item) is distinct from 'object' then return new; end if;
  if tg_op='UPDATE' and old.data->'d'->(game_day::text) is not distinct from item then return new; end if;
  picks:=item->'res';
  if pg_catalog.jsonb_typeof(picks) is distinct from 'array' then return new; end if;
  if pg_catalog.jsonb_array_length(picks)<>7 then return new; end if;
  if exists(select 1 from pg_catalog.jsonb_array_elements(picks) e(v)
    where pg_catalog.jsonb_typeof(v)<>'number' or v::text !~ '^(-1|[0-5])$') then return new; end if;
  select sum((array[0,10,15,30,60,85,100])[v::text::int+2])
    into points from pg_catalog.jsonb_array_elements(picks) e(v);
  if item->'s' is distinct from pg_catalog.to_jsonb(points) or points<=0 then return new; end if;
  -- Wait for concurrent writes before the closed day's podium can be awarded.
  perform pg_catalog.pg_advisory_xact_lock(15231,game_day-date '2026-01-01');
  if game_day<>(pg_catalog.clock_timestamp() at time zone 'Asia/Jerusalem')::date then return new; end if;
  insert into tsafrir_private.daily_podium_entries(day,player,score)
    values(game_day,player_id,points) on conflict (day,player) do nothing;
  return new;
end;
$$;
revoke all on function tsafrir_private.capture_daily_podium() from public, anon, authenticated;
create trigger capture_daily_podium after insert or update of data on public.scores
for each row execute function tsafrir_private.capture_daily_podium();

-- The server returns only the requesting user's completed-day prizes.
create function public.tsafrir_daily_podium_awards()
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  game_day date:=(pg_catalog.clock_timestamp() at time zone 'Asia/Jerusalem')::date;
  player_id uuid:=auth.uid();
  awards jsonb;
begin
  if player_id is null then return '[]'::jsonb; end if;
  -- The only cutoff with a possible overlap is midnight, so join the previous day's lock.
  perform pg_catalog.pg_advisory_xact_lock(15231,(game_day-1)-date '2026-01-01');
  select coalesce(jsonb_agg(jsonb_build_object('day',x.day,'place',x.place,'coins',6-x.place)
      order by x.day desc),'[]'::jsonb) into awards
  from (
    select me.day,1+(select count(*) from (
      select 1 from tsafrir_private.daily_podium_entries rival
      where rival.day=me.day and (rival.score>me.score or (rival.score=me.score and rival.player<me.player))
      limit 5
    ) outranked) as place
    from tsafrir_private.daily_podium_entries me where me.player=player_id and me.day<game_day
  ) x where x.place<=5;
  return awards;
end;
$$;
revoke all on function public.tsafrir_daily_podium_awards() from public, anon, authenticated;
grant execute on function public.tsafrir_daily_podium_awards() to authenticated;
