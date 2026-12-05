-- شغّل هذا الملف كاملًا في Supabase > SQL Editor
create table profiles(
  id uuid primary key references auth.users on delete cascade,
  username text unique not null check (username ~ '^[a-z0-9_]{3,20}$'),
  coins int not null default 0 check (coins >= 0),
  is_admin bool not null default false,
  banned bool not null default false,
  invited_by uuid,
  last_daily date,
  created_at timestamptz default now());
create table tx(id bigserial primary key, user_id uuid references profiles on delete cascade, amount int not null, reason text not null, created_at timestamptz default now());
create table campaigns(id bigserial primary key, owner uuid references profiles on delete cascade, handle text not null, kind text not null check (kind in ('follow','like')), url text not null, units int not null, done int not null default 0, active bool not null default true, created_at timestamptz default now());
create table claims(user_id uuid references profiles on delete cascade, campaign_id bigint references campaigns on delete cascade, created_at timestamptz default now(), primary key(user_id, campaign_id));
create table codes(code text primary key, coins int not null check (coins > 0), max_uses int not null default 1, used int not null default 0, expires_at timestamptz, active bool not null default true, created_at timestamptz default now());
create table code_uses(code text references codes on delete cascade, user_id uuid references profiles on delete cascade, primary key(code, user_id));
create table announcements(id bigserial primary key, body text not null, created_at timestamptz default now());

alter table profiles enable row level security;
alter table tx enable row level security;
alter table campaigns enable row level security;
alter table claims enable row level security;
alter table codes enable row level security;
alter table code_uses enable row level security;
alter table announcements enable row level security;
create policy own_profile on profiles for select using (auth.uid() = id);
create policy own_tx on tx for select using (auth.uid() = user_id);
create policy own_campaigns on campaigns for select using (auth.uid() = owner);
create policy read_ann on announcements for select using (true);

create function _me() returns profiles language plpgsql security definer set search_path = public as $$
declare p profiles; begin
  select * into p from profiles where id = auth.uid();
  if not found then raise exception 'سجّل الدخول أولاً'; end if;
  if p.banned then raise exception 'الحساب محظور'; end if;
  return p; end $$;

create function _admin() returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists(select 1 from profiles where id = auth.uid() and is_admin and not banned) then raise exception 'غير مصرّح'; end if;
end $$;

create function handle_new_user() returns trigger language plpgsql security definer set search_path = public as $$
declare u text := lower(new.raw_user_meta_data->>'username'); inv text := lower(coalesce(new.raw_user_meta_data->>'invite','')); inviter uuid;
begin
  insert into profiles(id, username) values (new.id, u);
  if inv <> '' and inv <> u then
    select id into inviter from profiles where username = inv;
    if inviter is not null and (select count(*) from profiles where invited_by = inviter) < 20 then
      update profiles set invited_by = inviter where id = new.id;
      update profiles set coins = coins + 50 where id = inviter;
      insert into tx(user_id, amount, reason) values (inviter, 50, 'invite');
    end if;
  end if;
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users for each row execute function handle_new_user();

create function username_exists(p_u text) returns bool language sql security definer set search_path = public as $$
  select exists(select 1 from profiles where username = lower(p_u)) $$;

create function claim_daily() returns int language plpgsql security definer set search_path = public as $$
declare p profiles; begin
  p := _me();
  if p.last_daily = current_date then raise exception 'استلمت مكافأة اليوم بالفعل'; end if;
  update profiles set coins = coins + 3, last_daily = current_date where id = p.id;
  insert into tx(user_id, amount, reason) values (p.id, 3, 'daily');
  return 3; end $$;

create function open_tasks() returns table(id bigint, handle text, kind text, url text, reward int) language sql security definer set search_path = public stable as $$
  select c.id, c.handle, c.kind, c.url, case c.kind when 'follow' then 5 else 3 end
  from campaigns c
  where c.active and c.done < c.units and c.owner <> auth.uid()
    and not exists(select 1 from claims x where x.campaign_id = c.id and x.user_id = auth.uid())
    and exists(select 1 from profiles where id = auth.uid() and not banned)
  order by c.created_at limit 30 $$;

create function claim_task(p_cid bigint) returns int language plpgsql security definer set search_path = public as $$
declare p profiles; c campaigns; r int; n int; last timestamptz; begin
  p := _me();
  select * into c from campaigns where id = p_cid and active and done < units for update;
  if not found then raise exception 'المهمة غير متاحة'; end if;
  if c.owner = p.id then raise exception 'لا يمكنك تنفيذ مهمة حملتك'; end if;
  if exists(select 1 from claims where user_id = p.id and campaign_id = p_cid) then raise exception 'نفّذت هذه المهمة من قبل'; end if;
  select max(created_at), count(*) filter (where created_at::date = current_date) into last, n from claims where user_id = p.id;
  if last is not null and now() - last < interval '6 seconds' then raise exception 'انتظر قليلاً قبل المهمة التالية'; end if;
  if n >= 30 then raise exception 'وصلت للحد اليومي للمهام'; end if;
  r := case c.kind when 'follow' then 5 else 3 end;
  insert into claims(user_id, campaign_id) values (p.id, p_cid);
  update campaigns set done = done + 1, active = (done + 1 < units) where id = p_cid;
  update profiles set coins = coins + r where id = p.id;
  insert into tx(user_id, amount, reason) values (p.id, r, 'task');
  if n + 1 = 5 then
    update profiles set coins = coins + 10 where id = p.id;
    insert into tx(user_id, amount, reason) values (p.id, 10, 'daily_tasks');
  end if;
  return r; end $$;

create function create_campaign(p_handle text, p_kind text, p_url text, p_units int) returns bigint language plpgsql security definer set search_path = public as $$
declare p profiles; cost int; cid bigint; begin
  p := _me();
  if p_kind not in ('follow','like') then raise exception 'نوع غير صحيح'; end if;
  if p_units < 100 or p_units > 1000 or p_units % 100 <> 0 then raise exception 'باقة غير صحيحة'; end if;
  if p_url !~* '^https://(www\.)?instagram\.com/' then raise exception 'رابط إنستغرام غير صحيح'; end if;
  cost := p_units * 8;
  if p.coins < cost then raise exception 'رصيدك غير كافٍ'; end if;
  update profiles set coins = coins - cost where id = p.id;
  insert into tx(user_id, amount, reason) values (p.id, -cost, 'campaign');
  insert into campaigns(owner, handle, kind, url, units) values (p.id, p_handle, p_kind, p_url, p_units) returning id into cid;
  return cid; end $$;

create function toggle_campaign(p_id bigint, p_active bool) returns void language plpgsql security definer set search_path = public as $$
declare p profiles; begin
  p := _me();
  update campaigns set active = p_active and done < units where id = p_id and owner = p.id; end $$;

create function redeem_code(p_code text) returns int language plpgsql security definer set search_path = public as $$
declare p profiles; cd codes; begin
  p := _me();
  select * into cd from codes where code = upper(trim(p_code)) for update;
  if not found or not cd.active or (cd.expires_at is not null and cd.expires_at < now()) or cd.used >= cd.max_uses then raise exception 'الكود غير صالح أو منتهي'; end if;
  if exists(select 1 from code_uses where code = cd.code and user_id = p.id) then raise exception 'استخدمت هذا الكود من قبل'; end if;
  insert into code_uses(code, user_id) values (cd.code, p.id);
  update codes set used = used + 1 where code = cd.code;
  update profiles set coins = coins + cd.coins where id = p.id;
  insert into tx(user_id, amount, reason) values (p.id, cd.coins, 'code');
  return cd.coins; end $$;

create function admin_create_code(p_code text, p_coins int, p_max int, p_days int) returns void language plpgsql security definer set search_path = public as $$
begin
  perform _admin();
  insert into codes(code, coins, max_uses, expires_at) values (upper(trim(p_code)), p_coins, greatest(p_max,1), case when p_days > 0 then now() + p_days * interval '1 day' end); end $$;

create function admin_codes() returns setof codes language plpgsql security definer set search_path = public as $$
begin perform _admin(); return query select * from codes order by created_at desc limit 100; end $$;

create function admin_toggle_code(p_code text, p_active bool) returns void language plpgsql security definer set search_path = public as $$
begin perform _admin(); update codes set active = p_active where code = p_code; end $$;

create function admin_stats() returns json language plpgsql security definer set search_path = public as $$
begin perform _admin();
  return json_build_object(
    'users', (select count(*) from profiles),
    'active_today', (select count(distinct user_id) from tx where created_at > now() - interval '1 day'),
    'coins_in_wallets', (select coalesce(sum(coins),0) from profiles),
    'active_campaigns', (select count(*) from campaigns where active),
    'tasks_today', (select count(*) from claims where created_at > now() - interval '1 day')); end $$;

create function admin_users(p_q text) returns table(id uuid, username text, coins int, banned bool, claims_1h int) language plpgsql security definer set search_path = public as $$
begin perform _admin();
  return query select p.id, p.username, p.coins, p.banned, (select count(*)::int from claims c where c.user_id = p.id and c.created_at > now() - interval '1 hour')
  from profiles p where p.username like lower(p_q) || '%' order by 5 desc, p.created_at desc limit 50; end $$;

create function admin_ban(p_id uuid, p_ban bool) returns void language plpgsql security definer set search_path = public as $$
begin perform _admin(); update profiles set banned = p_ban where id = p_id and not is_admin; end $$;

create function admin_post(p_body text) returns void language plpgsql security definer set search_path = public as $$
begin perform _admin(); insert into announcements(body) values (trim(p_body)); end $$;

-- بعد إنشاء حسابك داخل التطبيق، اجعل نفسك مالكًا (غيّر الاسم):
-- update profiles set is_admin = true where username = 'اسمك_بالإنجليزي';
