-- CodeStart: арена вне Claude. Выполните целиком в Supabase: SQL Editor -> New query -> Run.

create table if not exists public.arena (
  id text primary key,
  week int not null,
  br text not null,
  weekpoints int not null default 0,
  d jsonb not null,
  updated_at timestamptz not null default now()
);
create index if not exists arena_week_br_points on public.arena (week, br, weekpoints desc);

-- секреты игроков: к таблице нет ни одной политики, анонимный ключ её не видит
create table if not exists public.arena_tokens (
  id text primary key,
  token_hash text not null
);

alter table public.arena enable row level security;
alter table public.arena_tokens enable row level security;

drop policy if exists arena_read on public.arena;
create policy arena_read on public.arena for select to anon using (true);

-- запись только через функцию, которая проверяет секрет игрока и границы значений
create or replace function public.arena_upsert(p_id text, p_token text, p_doc jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_hash text := md5(p_token);
  v_old text;
  v_nick text := p_doc->>'n';
  v_week int := (p_doc->>'week')::int;
  v_br text := p_doc->>'br';
  v_wp int := (p_doc->>'weekPoints')::int;
  v_rating int := (p_doc->>'rating')::int;
begin
  if p_id is null or p_id !~ '^w[0-9a-f]{32}$' then raise exception 'bad id'; end if;
  if p_token is null or p_token !~ '^[0-9a-f]{32}$' then raise exception 'bad token'; end if;
  if jsonb_typeof(p_doc) <> 'object' or length(p_doc::text) > 4000 then raise exception 'bad doc'; end if;
  if v_nick is null or char_length(v_nick) not between 2 and 16 then raise exception 'bad nick'; end if;
  if v_br not in ('jr', 'md') then raise exception 'bad bracket'; end if;
  if v_week is null or v_week not between 0 and 100000 then raise exception 'bad week'; end if;
  if v_wp is null or v_wp not between 0 and 10500 then raise exception 'bad points'; end if;
  if v_rating is null or v_rating not between 0 and 100000 then raise exception 'bad rating'; end if;

  select token_hash into v_old from arena_tokens where id = p_id;
  if v_old is null then
    insert into arena_tokens (id, token_hash) values (p_id, v_hash);
  elsif v_old <> v_hash then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  insert into arena (id, week, br, weekpoints, d, updated_at)
  values (p_id, v_week, v_br, v_wp, p_doc, now())
  on conflict (id) do update
    set week = excluded.week, br = excluded.br, weekpoints = excluded.weekpoints, d = excluded.d, updated_at = now();
end;
$$;

revoke all on function public.arena_upsert(text, text, jsonb) from public;
grant execute on function public.arena_upsert(text, text, jsonb) to anon;
grant select on public.arena to anon;
