-- BERDUA: skema database Supabase. Jalankan sekali di Supabase > SQL Editor > New query > Run.
create table public.couples (
  id uuid primary key default gen_random_uuid(),
  code text unique not null,
  created_at timestamptz not null default now()
);
create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  name text not null default 'Aku',
  couple_id uuid references public.couples(id) on delete set null
);
create table public.shopping_items (
  id uuid primary key default gen_random_uuid(),
  couple_id uuid not null references public.couples(id) on delete cascade,
  month text not null,
  name text not null,
  qty text not null default '',
  done boolean not null default false,
  done_by uuid references auth.users(id) on delete set null,
  created_by uuid not null default auth.uid() references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);
create table public.places (
  id uuid primary key default gen_random_uuid(),
  couple_id uuid not null references public.couples(id) on delete cascade,
  name text not null,
  note text not null default '',
  lat double precision,
  lng double precision,
  created_by uuid not null default auth.uid() references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);
create table public.status (
  user_id uuid primary key references auth.users(id) on delete cascade,
  couple_id uuid not null references public.couples(id) on delete cascade,
  battery int,
  charging boolean,
  lat double precision,
  lng double precision,
  acc double precision,
  updated_at timestamptz not null default now()
);

alter table public.couples enable row level security;
alter table public.profiles enable row level security;
alter table public.shopping_items enable row level security;
alter table public.places enable row level security;
alter table public.status enable row level security;

create function public.my_couple() returns uuid
language sql stable security definer set search_path = public as
$$ select couple_id from public.profiles where id = auth.uid() $$;

-- Hanya anggota pasangan yang sama yang bisa membaca atau mengubah data pasangan itu.
create policy "profil: diri sendiri dan pasangan" on public.profiles for select
  using (id = auth.uid() or couple_id = public.my_couple());
create policy "pasangan: milik sendiri" on public.couples for select
  using (id = public.my_couple());
create policy "belanja: satu pasangan" on public.shopping_items for all
  using (couple_id = public.my_couple()) with check (couple_id = public.my_couple());
create policy "tempat: satu pasangan" on public.places for all
  using (couple_id = public.my_couple()) with check (couple_id = public.my_couple());
create policy "status: lihat pasangan" on public.status for select
  using (couple_id = public.my_couple());
create policy "status: tulis milik sendiri" on public.status for insert
  with check (user_id = auth.uid() and couple_id = public.my_couple());
create policy "status: ubah milik sendiri" on public.status for update
  using (user_id = auth.uid()) with check (user_id = auth.uid() and couple_id = public.my_couple());
create policy "status: hapus milik sendiri" on public.status for delete
  using (user_id = auth.uid());

-- Profil dibuat otomatis saat akun dibuat.
create function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles(id, name)
  values (new.id, left(coalesce(nullif(trim(new.raw_user_meta_data->>'name'), ''), 'Aku'), 30));
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- Menghubungkan, memutus, dan mengganti nama hanya lewat fungsi ini.
create function public.create_couple() returns text
language plpgsql security definer set search_path = public as $$
declare c uuid; k text;
begin
  if auth.uid() is null then raise exception 'Silakan masuk dulu'; end if;
  if (select couple_id from public.profiles where id = auth.uid()) is not null then
    raise exception 'Kamu sudah terhubung dengan pasangan';
  end if;
  k := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 12));
  insert into public.couples(code) values (k) returning id into c;
  update public.profiles set couple_id = c where id = auth.uid();
  return k;
end $$;

create function public.join_couple(k text) returns void
language plpgsql security definer set search_path = public as $$
declare c uuid;
begin
  if auth.uid() is null then raise exception 'Silakan masuk dulu'; end if;
  if (select couple_id from public.profiles where id = auth.uid()) is not null then
    raise exception 'Kamu sudah terhubung dengan pasangan';
  end if;
  select id into c from public.couples where code = upper(replace(trim(k), '-', ''));
  if c is null then raise exception 'Kode tidak ditemukan'; end if;
  if (select count(*) from public.profiles where couple_id = c) >= 2 then
    raise exception 'Pasangan ini sudah lengkap';
  end if;
  update public.profiles set couple_id = c where id = auth.uid();
end $$;

create function public.leave_couple() returns void
language plpgsql security definer set search_path = public as $$
declare c uuid;
begin
  select couple_id into c from public.profiles where id = auth.uid();
  if c is null then return; end if;
  delete from public.status where user_id = auth.uid();
  update public.profiles set couple_id = null where id = auth.uid();
  if not exists (select 1 from public.profiles where couple_id = c) then
    delete from public.couples where id = c;
  end if;
end $$;

create function public.set_name(n text) returns void
language sql security definer set search_path = public as $$
  update public.profiles set name = left(coalesce(nullif(trim(n), ''), 'Aku'), 30) where id = auth.uid()
$$;

revoke execute on function public.create_couple(), public.join_couple(text), public.leave_couple(), public.set_name(text) from public, anon;
grant execute on function public.create_couple(), public.join_couple(text), public.leave_couple(), public.set_name(text) to authenticated;
revoke execute on function public.my_couple() from public, anon;
grant execute on function public.my_couple() to authenticated;

-- Agar daftar belanja dan status muncul langsung di HP pasangan.
alter publication supabase_realtime add table public.shopping_items, public.places, public.status;
