-- Run in the SQL Editor on the new Tsafrir project.
begin;

-- Shared rendering expects numeric scores, not player-supplied markup.
create or replace function public.tsafrir_score_shape(doc jsonb)
returns boolean
language plpgsql
immutable strict
set search_path = ''
as $$
declare
  section text;
  item record;
  score jsonb;
begin
  if pg_catalog.jsonb_typeof(doc) <> 'object' or
     (doc - array['d','du','clan']) <> '{}'::jsonb then return false; end if;
  if doc ? 'clan' then
    if pg_catalog.jsonb_typeof(doc -> 'clan') is distinct from 'object' or
       pg_catalog.jsonb_typeof(doc -> 'clan' -> 'c') is distinct from 'string' or
       pg_catalog.jsonb_typeof(doc -> 'clan' -> 'n') is distinct from 'string' or
       pg_catalog.char_length(doc -> 'clan' ->> 'n') > 20 or
       pg_catalog.char_length(doc -> 'clan' ->> 'c') not between 1 and 6 then return false; end if;
  end if;
  foreach section in array array['d','du'] loop
    if not (doc ? section) then continue; end if;
    if pg_catalog.jsonb_typeof(doc -> section) is distinct from 'object' then return false; end if;
    for item in select * from pg_catalog.jsonb_each(doc -> section) loop
      if section = 'd' and pg_catalog.jsonb_typeof(item.value) = 'number' then
        score := item.value;
      else
        if pg_catalog.jsonb_typeof(item.value) is distinct from 'object' then return false; end if;
        if item.value ? 'res' and pg_catalog.jsonb_typeof(item.value -> 'res') is distinct from 'array' then return false; end if;
        if item.value ? 'a' and pg_catalog.jsonb_typeof(item.value -> 'a') is distinct from 'array' then return false; end if;
        score := item.value -> 's';
      end if;
      if pg_catalog.jsonb_typeof(score) is distinct from 'number' then return false; end if;
      if score::numeric not between 0 and 1000000 then return false; end if;
    end loop;
  end loop;
  return true;
end;
$$;

create table if not exists public.scores (
  id text primary key,
  name text not null default 'מכניסט' check (char_length(name) between 1 and 16),
  data jsonb not null default '{}'::jsonb check (octet_length(data::text) <= 262144 and public.tsafrir_score_shape(data)),
  updated_at timestamptz not null default now()
);
alter table public.scores enable row level security;
revoke all on table public.scores from public, anon, authenticated;
grant select, insert, update on table public.scores to authenticated;
drop policy if exists "read all" on public.scores;
drop policy if exists "insert" on public.scores;
drop policy if exists "update" on public.scores;
drop policy if exists "tsafrir read scoreboard" on public.scores;
drop policy if exists "tsafrir insert own score" on public.scores;
drop policy if exists "tsafrir update own score" on public.scores;
create policy "tsafrir read scoreboard" on public.scores for select to authenticated using (true);
create policy "tsafrir insert own score" on public.scores for insert to authenticated
  with check (id = (select auth.uid())::text);
create policy "tsafrir update own score" on public.scores for update to authenticated
  using (id = (select auth.uid())::text) with check (id = (select auth.uid())::text);

create table if not exists public.answers_log (
  id bigserial primary key,
  q text not null check (char_length(q) between 1 and 200),
  a text not null check (char_length(a) between 1 and 60),
  ok boolean,
  name text check (char_length(name) <= 40),
  created_at timestamptz not null default now()
);
alter table public.answers_log enable row level security;
revoke all on table public.answers_log from public, anon, authenticated;
grant insert (q, a, ok, name) on public.answers_log to authenticated;
revoke all on sequence public.answers_log_id_seq from public, anon, authenticated;
grant usage on sequence public.answers_log_id_seq to authenticated;
drop policy if exists "log insert" on public.answers_log;
create policy "log insert" on public.answers_log for insert to authenticated with check (true);

-- The singleton row serializes allowance across all geographic Edge workers.
-- Its fixed windows are UTC (15 calls/minute, 300 calls/day, and 50 calls/player/day).
create table if not exists public.tsafrir_judge_budget (
  singleton boolean primary key check (singleton),
  minute_start timestamptz not null default '-infinity',
  minute_count integer not null default 0,
  day_start timestamptz not null default '-infinity',
  day_count integer not null default 0,
  per_player jsonb not null default '{}'::jsonb
);
alter table public.tsafrir_judge_budget enable row level security;
revoke all on table public.tsafrir_judge_budget from public, anon, authenticated;
grant select, update on table public.tsafrir_judge_budget to service_role;
insert into public.tsafrir_judge_budget (singleton) values (true) on conflict do nothing;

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
  if state.minute_count >= 15 or state.day_count >= 300 or player_count >= 50 then return false; end if;
  update public.tsafrir_judge_budget
    set minute_start = minute_utc, minute_count = state.minute_count + 1,
        day_start = day_utc, day_count = state.day_count + 1,
        per_player = pg_catalog.jsonb_set(state.per_player, array[player::text], pg_catalog.to_jsonb(player_count + 1))
    where singleton;
  return true;
end;
$$;
revoke all on function public.tsafrir_take_judge_slot(uuid) from public, anon, authenticated;
grant execute on function public.tsafrir_take_judge_slot(uuid) to service_role;
commit;
