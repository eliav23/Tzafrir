create table if not exists public.tsafrir_profile_gifts (
  player uuid primary key references auth.users(id) on delete cascade,
  gift text not null check (gift = 'phoenix-trio-v1')
);
alter table public.tsafrir_profile_gifts enable row level security;
revoke all privileges on public.tsafrir_profile_gifts from public, anon, authenticated;
grant select on public.tsafrir_profile_gifts to authenticated;
drop policy if exists profile_reads_own_gift on public.tsafrir_profile_gifts;
create policy profile_reads_own_gift on public.tsafrir_profile_gifts for select to authenticated
  using (player = (select auth.uid()));
