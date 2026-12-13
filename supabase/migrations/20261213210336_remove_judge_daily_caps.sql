-- Daily totals remain available for monitoring. Only the 15-per-minute burst protection gates requests.
create or replace function public.tsafrir_take_judge_slot(player uuid)
returns boolean
language plpgsql
security invoker
set search_path = ''
as $$
declare
  state public.tsafrir_judge_budget%rowtype;
  current_time_utc timestamptz;
  minute_utc timestamptz;
  day_utc timestamptz;
  player_count integer;
begin
  if player is null then return false; end if;
  select * into strict state from public.tsafrir_judge_budget where singleton for update;
  current_time_utc := pg_catalog.clock_timestamp();
  minute_utc := pg_catalog.date_trunc('minute', current_time_utc, 'UTC');
  day_utc := pg_catalog.date_trunc('day', current_time_utc, 'UTC');
  if state.minute_start <> minute_utc then state.minute_count := 0; end if;
  if state.day_start <> day_utc then
    state.day_count := 0;
    state.per_player := '{}'::jsonb;
  end if;
  player_count := coalesce((state.per_player ->> player::text)::integer, 0);
  if state.minute_count >= 15 then return false; end if;
  update public.tsafrir_judge_budget
    set minute_start = minute_utc, minute_count = state.minute_count + 1,
        day_start = day_utc, day_count = state.day_count + 1,
        per_player = pg_catalog.jsonb_set(state.per_player, array[player::text], pg_catalog.to_jsonb(player_count + 1))
    where singleton;
  return true;
end;
$$;
