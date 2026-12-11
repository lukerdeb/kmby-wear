-- KMBY WEAR: customer accounts. Run AFTER kmby-supabase.sql.
-- Supabase > SQL Editor > New query > paste all > Run.

-- 1) each customer's own saved data (private to them)
create table if not exists profiles(
  user_id uuid primary key references auth.users(id) on delete cascade,
  name text,
  stamps int not null default 0,          -- streak: 8 items = 40% off next order
  cart jsonb not null default '[]',
  wishlist jsonb not null default '[]',
  updated_at timestamptz not null default now()
);
alter table profiles enable row level security;
drop policy if exists "own profile read" on profiles;
drop policy if exists "own profile update" on profiles;
create policy "own profile read" on profiles for select to authenticated using (auth.uid()=user_id);
create policy "own profile update" on profiles for update to authenticated using (auth.uid()=user_id) with check (auth.uid()=user_id);
-- customers can edit their name/cart/wishlist but NOT their own stamps
revoke all on profiles from anon, authenticated;
grant select on profiles to authenticated;
grant update(name,cart,wishlist,updated_at) on profiles to authenticated;

-- 2) auto-create a profile whenever someone signs up
create or replace function handle_new_user() returns trigger
language plpgsql security definer set search_path=public as $$
begin
  insert into profiles(user_id,name)
  values(new.id, coalesce(new.raw_user_meta_data->>'name', split_part(new.email,'@',1)))
  on conflict do nothing;
  return new;
end $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function handle_new_user();

-- 3) orders belong to an account; customers can see only their own
alter table claims add column if not exists user_id uuid references auth.users(id);
drop policy if exists "own orders" on claims;
create policy "own orders" on claims for select to authenticated using (auth.uid()=user_id);
revoke all on claims from anon, authenticated;
grant select on claims to authenticated;

-- 4) checkout now requires a logged-in account and updates the streak on the server
drop function if exists claim_pieces(int[],text,text,text);
create or replace function claim_pieces(p_ids int[], p_ref text, p_name text, p_phone text, p_reward boolean default false)
returns json language plpgsql security definer set search_path=public as $$
declare uid uuid := auth.uid(); taken int[]; n int; cur int; nxt int;
begin
  if uid is null then return json_build_object('ok',false,'error','login'); end if;
  if p_ids is null or array_length(p_ids,1) is null then return json_build_object('ok',false,'error','empty'); end if;
  select coalesce(array_agg(id),'{}') into taken from products
    where id = any(p_ids) and (sold or id in (select product_id from claims));
  if array_length(taken,1) is not null then return json_build_object('ok',false,'taken',taken); end if;
  begin
    insert into claims(product_id,order_ref,customer_name,phone,user_id)
      select unnest(p_ids),p_ref,left(p_name,80),left(p_phone,30),uid;
  exception when unique_violation then
    select coalesce(array_agg(product_id),'{}') into taken from claims where product_id = any(p_ids);
    return json_build_object('ok',false,'taken',taken);
  end;
  select count(*) into n from products where id = any(p_ids) and bundle is null;
  select stamps into cur from profiles where user_id=uid;
  cur := coalesce(cur,0);
  nxt := case when p_reward and cur>=8 then 0 else least(8,cur+n) end;
  insert into profiles(user_id,stamps) values(uid,nxt)
    on conflict (user_id) do update set stamps=excluded.stamps;
  return json_build_object('ok',true,'stamps',nxt);
end $$;
revoke execute on function claim_pieces(int[],text,text,text,boolean) from public, anon;
grant execute on function claim_pieces(int[],text,text,text,boolean) to authenticated;
