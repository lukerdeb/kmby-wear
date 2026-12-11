-- KMBY WEAR: Supabase setup. Paste all of this into Supabase > SQL Editor > New query > Run.

create table if not exists products(
  id int primary key,
  name text not null,
  brand text,
  cat text not null,
  type text,
  price int not null,
  sizes text[] not null,
  tags text[] not null default '{}',
  bundle int[],
  badge text,
  descr text,
  cond text not null default 'Pre-loved, good condition',
  sold boolean not null default false,
  created_at timestamptz not null default now()
);

-- one row per claimed piece. unique(product_id) = a one-of-a-kind piece can only be claimed once
create table if not exists claims(
  id bigserial primary key,
  product_id int not null unique references products(id),
  order_ref text not null,
  customer_name text,
  phone text,
  created_at timestamptz not null default now()
);

alter table products enable row level security;
alter table claims enable row level security;
drop policy if exists "anyone can read products" on products;
create policy "anyone can read products" on products for select using (true);
-- claims has NO public policy, so customers' names and phone numbers stay private

-- public list of taken pieces (ids only)
create or replace function get_claimed() returns json
language sql security definer set search_path=public as $$
  select json_build_object('claimed', coalesce(
    (select array_agg(distinct x) from (
       select product_id as x from claims
       union select id from products where sold) t), '{}'));
$$;

-- atomic claim: all pieces or nothing
create or replace function claim_pieces(p_ids int[], p_ref text, p_name text, p_phone text) returns json
language plpgsql security definer set search_path=public as $$
declare taken int[];
begin
  if p_ids is null or array_length(p_ids,1) is null then return json_build_object('ok',false,'error','empty'); end if;
  select coalesce(array_agg(id),'{}') into taken from products
    where id = any(p_ids) and (sold or id in (select product_id from claims));
  if array_length(taken,1) is not null then return json_build_object('ok',false,'taken',taken); end if;
  begin
    insert into claims(product_id,order_ref,customer_name,phone)
      select unnest(p_ids),p_ref,left(p_name,80),left(p_phone,30);
  exception when unique_violation then
    select coalesce(array_agg(product_id),'{}') into taken from claims where product_id = any(p_ids);
    return json_build_object('ok',false,'taken',taken);
  end;
  return json_build_object('ok',true);
end $$;

grant execute on function get_claimed() to anon;
grant execute on function claim_pieces(int[],text,text,text) to anon;

insert into products(id,name,brand,cat,type,price,sizes,tags,bundle,badge,descr) values
(1,$q$Plaid Blouse$q$,$q$SHEIN$q$,$q$Tops$q$,$q$top$q$,180,array[$q$S-M$q$]::text[],array[$q$new$q$]::text[],null,null,$q$Pink plaid short-sleeve blouse with a cute tie-front bow. Soft, textured weave with a pink inner lining.$q$),
(2,$q$Zara Top$q$,$q$ZARA$q$,$q$Tops$q$,$q$top$q$,80,array[$q$S$q$]::text[],array[$q$new$q$]::text[],null,null,$q$Cream white ribbed tank with a square neckline. Stretchy and easy to style with anything.$q$),
(3,$q$Plaid Blouse + Zara Top Set$q$,$q$SHEIN + ZARA$q$,$q$Tops$q$,$q$top$q$,250,array[$q$S-M & S$q$]::text[],array[$q$best$q$]::text[],'{1,2}',$q$Take all ₱250$q$,$q$Get both the SHEIN plaid blouse and the ZARA ribbed top together for only ₱250 (save ₱10).$q$),
(4,$q$Red Floral Crop Top$q$,$q$SHEIN$q$,$q$Tops$q$,$q$top$q$,120,array[$q$S$q$]::text[],array[$q$new$q$]::text[],null,null,$q$Red daisy-print crop top with puff sleeves and a tie-front neckline.$q$),
(5,$q$Blue Floral Crop Top$q$,$q$SHEIN$q$,$q$Tops$q$,$q$top$q$,120,array[$q$S$q$]::text[],array[$q$new$q$]::text[],null,null,$q$Baby blue daisy-print crop top with puff sleeves and a tie-front neckline.$q$),
(6,$q$Floral Crop Top Set$q$,$q$SHEIN$q$,$q$Tops$q$,$q$top$q$,220,array[$q$S & S$q$]::text[],array[$q$best$q$]::text[],'{4,5}',$q$Take all ₱220$q$,$q$Take both the red and blue SHEIN floral crop tops for only ₱220 (save ₱20).$q$),
(7,$q$LA Raglan Baby Tee$q$,$q$Y2K DIVIDED$q$,$q$Tops$q$,$q$top$q$,150,array[$q$S-M$q$]::text[],array[$q$new$q$]::text[],null,null,$q$Cream raglan baby tee with navy short sleeves and a red and navy California LA 1986 Los Angeles collegiate print. Fitted Y2K style, still has its tag.$q$),
(8,$q$Brown Ribbed Long Sleeve$q$,$q$SHEIN$q$,$q$Tops$q$,$q$top$q$,100,array[$q$M$q$]::text[],array[$q$new$q$]::text[],null,null,$q$Tan ribbed long sleeve top with a twisted front detail and a wide scoop neckline. Soft, stretchy knit with cute scalloped cuffs.$q$),
(9,$q$Brown Bodysuit$q$,$q$SHEIN$q$,$q$Tops$q$,$q$top$q$,120,array[$q$S$q$]::text[],array[$q$new$q$]::text[],null,null,$q$Chocolate brown strapless bodysuit with a smooth, fitted look and a straight neckline.$q$),
(10,$q$Black Frayed Denim Shorts$q$,null,$q$Bottoms$q$,$q$pants$q$,120,array[$q$S (25-26)$q$]::text[],array[$q$new$q$]::text[],null,null,$q$High-waisted faded black denim shorts with frayed hems, front pockets and a gold button.$q$),
(11,$q$Bodysuit + Denim Shorts Set$q$,$q$SHEIN$q$,$q$Tops$q$,$q$top$q$,220,array[$q$S & S (25-26)$q$]::text[],array[$q$best$q$]::text[],'{9,10}',$q$Take all ₱220$q$,$q$Get both the SHEIN brown bodysuit and the black frayed denim shorts together for only ₱220 (save ₱20).$q$)
on conflict (id) do update set name=excluded.name,brand=excluded.brand,cat=excluded.cat,type=excluded.type,
  price=excluded.price,sizes=excluded.sizes,tags=excluded.tags,bundle=excluded.bundle,badge=excluded.badge,descr=excluded.descr;

-- Handy later:
--   see orders:        select c.*, p.name from claims c join products p on p.id=c.product_id order by c.created_at desc;
--   mark piece sold:   update products set sold=true where id=4;
--   free a piece again (cancelled order): delete from claims where order_ref='KMBY-XXXXX';
