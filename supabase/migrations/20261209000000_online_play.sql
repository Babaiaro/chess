-- Online play, accounts and saved games for "Inside the Chess Engine".
--
-- Players never write to `games` directly while a game is live: every change goes
-- through a SECURITY DEFINER function below, which checks that the caller is a
-- player in that game and that it is their turn. Finished games against the
-- engine are inserted directly (see the insert policy).

-- ---------------------------------------------------------------- profiles

create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  username text not null check (username ~ '^[A-Za-z0-9_]{3,20}$'),
  created_at timestamptz not null default now()
);
create unique index profiles_username_lower on public.profiles (lower(username));

alter table public.profiles enable row level security;

create policy "Signed-in users can read profiles"
  on public.profiles for select to authenticated using (true);

-- A profile is created for every new user (including guests). The wanted name comes
-- from the sign-up metadata; if it is missing, invalid or taken, a suffix is added.
create function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  wanted text := regexp_replace(coalesce(new.raw_user_meta_data ->> 'username', ''), '[^A-Za-z0-9_]', '', 'g');
  v_name text;
begin
  if char_length(wanted) < 3 then
    wanted := 'player';
  end if;
  v_name := left(wanted, 20);
  while exists (select 1 from public.profiles p where lower(p.username) = lower(v_name)) loop
    v_name := left(wanted, 15) || '_' || substr(md5(random()::text), 1, 4);
  end loop;
  insert into public.profiles (id, username) values (new.id, v_name);
  return new;
end;
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- Lets the sign-up form check a name before creating the account.
create function public.username_available(p_username text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_username ~ '^[A-Za-z0-9_]{3,20}$'
     and not exists (select 1 from public.profiles where lower(username) = lower(p_username));
$$;

-- ---------------------------------------------------------------- games

create table public.games (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('online', 'engine')),
  created_by uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  white_id uuid references public.profiles (id) on delete set null,
  black_id uuid references public.profiles (id) on delete set null,
  start_fen text not null,
  moves text[] not null default '{}',
  status text not null default 'waiting' check (status in ('waiting', 'active', 'finished')),
  result text check (result in ('1-0', '0-1', '1/2-1/2')),
  reason text,
  draw_offer uuid references public.profiles (id) on delete set null,
  -- Bumped on every change, so clients can ignore out-of-order realtime messages.
  version integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (status <> 'finished' or result is not null)
);
create index games_white_id on public.games (white_id);
create index games_black_id on public.games (black_id);
create index games_created_by on public.games (created_by);
create index games_updated_at on public.games (updated_at desc);

alter table public.games enable row level security;

-- Players see their own games; open online games are visible so they can be joined.
create policy "Players can read their games"
  on public.games for select to authenticated
  using (
    (select auth.uid()) in (white_id, black_id, created_by)
    or (kind = 'online' and status = 'waiting')
  );

-- A finished game against the engine is saved by the player who played it.
create policy "Players can save finished engine games"
  on public.games for insert to authenticated
  with check (
    kind = 'engine'
    and status = 'finished'
    and created_by = (select auth.uid())
    and (white_id is null or white_id = (select auth.uid()))
    and (black_id is null or black_id = (select auth.uid()))
    and (white_id is not null or black_id is not null)
  );

create policy "Players can delete their engine games"
  on public.games for delete to authenticated
  using (kind = 'engine' and created_by = (select auth.uid()));

-- Realtime: both players receive every change to their game.
alter publication supabase_realtime add table public.games;

-- ---------------------------------------------------------------- online game functions

create function public.create_online_game(
  p_color text default 'random',
  p_start_fen text default 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1'
)
returns public.games
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  as_white boolean;
  g public.games;
begin
  if uid is null then
    raise exception 'Sign in first';
  end if;
  if p_color not in ('white', 'black', 'random') then
    raise exception 'Colour must be white, black or random';
  end if;
  if split_part(p_start_fen, ' ', 2) not in ('w', 'b') then
    raise exception 'Invalid starting position';
  end if;
  as_white := case p_color when 'white' then true when 'black' then false else random() < 0.5 end;
  insert into public.games (kind, created_by, white_id, black_id, start_fen)
  values ('online', uid, case when as_white then uid end, case when as_white then null else uid end, p_start_fen)
  returning * into g;
  return g;
end;
$$;

-- Opens a game: returns it if the caller already plays in it, otherwise takes the free seat.
create function public.join_online_game(p_game uuid)
returns public.games
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  g public.games;
begin
  if uid is null then
    raise exception 'Sign in first';
  end if;
  select * into g from public.games where id = p_game and kind = 'online' for update;
  if not found then
    raise exception 'Game not found';
  end if;
  if uid = g.white_id or uid = g.black_id then
    return g;
  end if;
  if g.status <> 'waiting' then
    raise exception 'This game already has two players';
  end if;
  update public.games
     set white_id = coalesce(white_id, uid),
         black_id = coalesce(black_id, uid),
         status = 'active',
         version = version + 1,
         updated_at = now()
   where id = p_game
  returning * into g;
  return g;
end;
$$;

-- Side to move after the moves played so far: 'w' or 'b'.
create function public.side_to_move(g public.games)
returns text
language sql
immutable
set search_path = ''
as $$
  select case
    when (cardinality(g.moves) % 2 = 0) = (split_part(g.start_fen, ' ', 2) = 'w') then 'w'
    else 'b'
  end;
$$;

-- Plays one move. p_ply must equal the number of moves already played, so a stale
-- client cannot play twice. The mover's app checks legality and reports the result
-- if this move ends the game; it can only claim a win for itself or a draw.
create function public.make_move(
  p_game uuid,
  p_ply integer,
  p_uci text,
  p_result text default null,
  p_reason text default null
)
returns public.games
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  g public.games;
  mover text;
begin
  select * into g from public.games where id = p_game and kind = 'online' for update;
  if not found then
    raise exception 'Game not found';
  end if;
  if g.status <> 'active' then
    raise exception 'This game is not in progress';
  end if;
  mover := public.side_to_move(g);
  if uid is distinct from (case mover when 'w' then g.white_id else g.black_id end) then
    raise exception 'It is not your turn';
  end if;
  if p_ply <> cardinality(g.moves) then
    raise exception 'The game has moved on; reloading';
  end if;
  if p_uci !~ '^[a-h][1-8][a-h][1-8][qrbn]?$' then
    raise exception 'Invalid move';
  end if;
  if p_result is not null and p_result not in (case mover when 'w' then '1-0' else '0-1' end, '1/2-1/2') then
    raise exception 'Invalid result';
  end if;
  update public.games
     set moves = moves || p_uci,
         draw_offer = null,
         status = case when p_result is null then 'active' else 'finished' end,
         result = p_result,
         reason = case when p_result is null then null else left(p_reason, 40) end,
         version = version + 1,
         updated_at = now()
   where id = p_game
  returning * into g;
  return g;
end;
$$;

create function public.resign_game(p_game uuid)
returns public.games
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  g public.games;
begin
  select * into g from public.games where id = p_game and kind = 'online' for update;
  if not found or uid is null or (uid is distinct from g.white_id and uid is distinct from g.black_id) then
    raise exception 'Game not found';
  end if;
  if g.status <> 'active' then
    raise exception 'This game is not in progress';
  end if;
  update public.games
     set status = 'finished',
         result = case when uid = g.white_id then '0-1' else '1-0' end,
         reason = 'resignation',
         draw_offer = null,
         version = version + 1,
         updated_at = now()
   where id = p_game
  returning * into g;
  return g;
end;
$$;

-- Offers a draw, or accepts the opponent's offer if there is one.
create function public.offer_draw(p_game uuid)
returns public.games
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  g public.games;
begin
  select * into g from public.games where id = p_game and kind = 'online' for update;
  if not found or uid is null or (uid is distinct from g.white_id and uid is distinct from g.black_id) then
    raise exception 'Game not found';
  end if;
  if g.status <> 'active' then
    raise exception 'This game is not in progress';
  end if;
  if g.draw_offer is not null and g.draw_offer <> uid then
    update public.games
       set status = 'finished', result = '1/2-1/2', reason = 'agreement', draw_offer = null,
           version = version + 1, updated_at = now()
     where id = p_game
    returning * into g;
  else
    update public.games
       set draw_offer = uid, version = version + 1, updated_at = now()
     where id = p_game
    returning * into g;
  end if;
  return g;
end;
$$;

create function public.decline_draw(p_game uuid)
returns public.games
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  g public.games;
begin
  select * into g from public.games where id = p_game and kind = 'online' for update;
  if not found or uid is null or (uid is distinct from g.white_id and uid is distinct from g.black_id) then
    raise exception 'Game not found';
  end if;
  update public.games
     set draw_offer = null, version = version + 1, updated_at = now()
   where id = p_game and draw_offer is not null;
  select * into g from public.games where id = p_game;
  return g;
end;
$$;

-- The creator can cancel a game nobody has joined yet.
create function public.cancel_online_game(p_game uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.games
   where id = p_game and kind = 'online' and status = 'waiting' and created_by = auth.uid();
  if not found then
    raise exception 'Only a game nobody has joined can be cancelled';
  end if;
end;
$$;

-- Only signed-in users (accounts and guests) may call the game functions.
revoke execute on function
  public.create_online_game(text, text),
  public.join_online_game(uuid),
  public.make_move(uuid, integer, text, text, text),
  public.resign_game(uuid),
  public.offer_draw(uuid),
  public.decline_draw(uuid),
  public.cancel_online_game(uuid),
  public.side_to_move(public.games)
from public, anon;
grant execute on function
  public.create_online_game(text, text),
  public.join_online_game(uuid),
  public.make_move(uuid, integer, text, text, text),
  public.resign_game(uuid),
  public.offer_draw(uuid),
  public.decline_draw(uuid),
  public.cancel_online_game(uuid)
to authenticated;
grant execute on function public.username_available(text) to anon, authenticated;
revoke execute on function public.handle_new_user() from public, anon, authenticated;
