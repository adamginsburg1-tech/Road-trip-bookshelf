-- Road Trip Bookshelf v4: private bearer-link rooms. Run in Supabase SQL Editor.
create schema if not exists bookshelf_private;
revoke all on schema bookshelf_private from public, anon, authenticated;
create table if not exists bookshelf_private.v4_rooms(id uuid primary key, created_at timestamptz not null default now());
create table if not exists bookshelf_private.v4_items(
 room_id uuid not null references bookshelf_private.v4_rooms(id) on delete cascade,
 item_key text not null check(length(item_key) between 1 and 160),
 payload jsonb not null check(octet_length(payload::text) <= 100000),
 stamp bigint not null, writer text not null check(length(writer) <= 64),
 primary key(room_id,item_key));
create or replace function public.bookshelf_v4_create(p_room uuid) returns boolean language plpgsql security definer set search_path='' as $$
begin insert into bookshelf_private.v4_rooms(id) values(p_room) on conflict do nothing; return true; end; $$;
create or replace function public.bookshelf_v4_exchange(p_room uuid,p_items jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if not exists(select 1 from bookshelf_private.v4_rooms where id=p_room) then raise exception 'Room not found'; end if;
 if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items)>500 then raise exception 'Invalid batch'; end if;
 insert into bookshelf_private.v4_items(room_id,item_key,payload,stamp,writer)
 select p_room,x.item_key,x.payload,x.stamp,x.writer from jsonb_to_recordset(p_items) as x(item_key text,payload jsonb,stamp bigint,writer text)
 on conflict(room_id,item_key) do update set payload=excluded.payload,stamp=excluded.stamp,writer=excluded.writer
 where (excluded.stamp,excluded.writer)>(bookshelf_private.v4_items.stamp,bookshelf_private.v4_items.writer);
 return coalesce((select jsonb_agg(jsonb_build_object('item_key',item_key,'payload',payload,'stamp',stamp,'writer',writer)) from bookshelf_private.v4_items where room_id=p_room),'[]'::jsonb);
end; $$;
revoke all on function public.bookshelf_v4_create(uuid) from public;
revoke all on function public.bookshelf_v4_exchange(uuid,jsonb) from public;
grant execute on function public.bookshelf_v4_create(uuid) to anon,authenticated;
grant execute on function public.bookshelf_v4_exchange(uuid,jsonb) to anon,authenticated;
