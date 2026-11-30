create table if not exists public.profiles (
    id uuid primary key references auth.users (id) on delete cascade,
    name text not null,
    email text not null,
    gender text not null default '',
    country text not null default '',
    city text not null default '',
    address text not null default '',
    phone text not null default '',
    photo_path text,
    is_public boolean not null default false,
    created_at timestamptz not null default now()
);

create table if not exists public.student_academic_records (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references auth.users (id) on delete cascade,
    level text not null check (level in ('junior', 'graduation')),
    event_type text not null,
    created_at timestamptz not null default now(),
    stream text,
    standard text,
    admission_year integer,
    academic_year text,
    annual_fees numeric,
    course text,
    semesters_per_year integer,
    course_years integer,
    current_course_year integer,
    current_semester integer,
    total_semesters integer,
    percentage_11 numeric,
    passing_year_11 integer,
    percentage_12 numeric,
    passing_year_12 integer
);

alter table public.student_academic_records
    add column if not exists stream text,
    add column if not exists standard text,
    add column if not exists admission_year integer,
    add column if not exists academic_year text,
    add column if not exists annual_fees numeric,
    add column if not exists course text,
    add column if not exists semesters_per_year integer,
    add column if not exists course_years integer,
    add column if not exists current_course_year integer,
    add column if not exists current_semester integer,
    add column if not exists total_semesters integer,
    add column if not exists percentage_11 numeric,
    add column if not exists passing_year_11 integer,
    add column if not exists percentage_12 numeric,
    add column if not exists passing_year_12 integer;

create table if not exists public.student_academic_semesters (
    record_id uuid not null references public.student_academic_records (id) on delete cascade,
    semester_number integer not null,
    cgpa numeric,
    primary key (record_id, semester_number)
);

create table if not exists public.student_academic_subjects (
    id uuid primary key default gen_random_uuid(),
    record_id uuid not null references public.student_academic_records (id) on delete cascade,
    semester_number integer,
    subject_name text not null,
    credits numeric,
    sort_order integer not null
);

create table if not exists public.student_academic_year_results (
    id uuid primary key default gen_random_uuid(),
    record_id uuid not null references public.student_academic_records (id) on delete cascade,
    standard text not null,
    marks numeric not null,
    academic_year text not null,
    sort_order integer not null
);

create index if not exists student_academic_semesters_record_idx
    on public.student_academic_semesters (record_id, semester_number);
create index if not exists student_academic_subjects_record_idx
    on public.student_academic_subjects (record_id, semester_number, sort_order);
create index if not exists student_academic_year_results_record_idx
    on public.student_academic_year_results (record_id, sort_order);
create unique index if not exists student_academic_subjects_record_order_idx
    on public.student_academic_subjects (record_id, (coalesce(semester_number, 0)), sort_order);
create unique index if not exists student_academic_year_results_record_order_idx
    on public.student_academic_year_results (record_id, sort_order);

do $$
begin
    if exists (
        select 1 from information_schema.columns
        where table_schema = 'public'
          and table_name = 'student_academic_records'
          and column_name = 'details'
    ) then
        execute $migration$
            update public.student_academic_records
            set stream = nullif(details->>'stream', ''),
                standard = nullif(details->>'standard', ''),
                admission_year = nullif(details->>'admissionYear', '')::integer,
                academic_year = nullif(details->>'academicYear', ''),
                annual_fees = nullif(details->>'annualFees', '')::numeric,
                course = nullif(details->>'course', ''),
                semesters_per_year = nullif(details->>'semestersPerYear', '')::integer,
                course_years = nullif(details->>'courseYears', '')::integer,
                current_course_year = nullif(details->>'currentCourseYear', '')::integer,
                current_semester = nullif(details->>'currentSemester', '')::integer,
                total_semesters = nullif(details->>'totalSemesters', '')::integer,
                percentage_11 = nullif(details->>'percentage11', '')::numeric,
                passing_year_11 = nullif(details->>'passingYear11', '')::integer,
                percentage_12 = nullif(details->>'percentage12', '')::numeric,
                passing_year_12 = nullif(details->>'passingYear12', '')::integer
            where details <> '{}'::jsonb
        $migration$;

        execute $migration$
            insert into public.student_academic_semesters (record_id, semester_number, cgpa)
            select r.id, (s.item->>'number')::integer, nullif(s.item->>'cgpa', '')::numeric
            from public.student_academic_records r
            cross join lateral jsonb_array_elements(coalesce(r.details->'semesters', '[]'::jsonb)) as s(item)
            where r.details <> '{}'::jsonb
            on conflict (record_id, semester_number) do nothing
        $migration$;

        execute $migration$
            insert into public.student_academic_subjects (record_id, semester_number, subject_name, credits, sort_order)
            select r.id, null, s.item, null, s.ordinality::integer
            from public.student_academic_records r
            cross join lateral jsonb_array_elements_text(coalesce(r.details->'subjects', '[]'::jsonb))
                with ordinality as s(item, ordinality)
            where r.level = 'junior' and r.details <> '{}'::jsonb
            on conflict do nothing
        $migration$;

        execute $migration$
            insert into public.student_academic_subjects (record_id, semester_number, subject_name, credits, sort_order)
            select r.id, (sem.item->>'number')::integer, sub.item->>'name',
                   nullif(sub.item->>'credits', '')::numeric, sub.ordinality::integer
            from public.student_academic_records r
            cross join lateral jsonb_array_elements(coalesce(r.details->'semesters', '[]'::jsonb)) as sem(item)
            cross join lateral jsonb_array_elements(coalesce(sem.item->'subjects', '[]'::jsonb))
                with ordinality as sub(item, ordinality)
            where r.level = 'graduation' and r.details <> '{}'::jsonb
            on conflict do nothing
        $migration$;

        execute $migration$
            insert into public.student_academic_year_results (record_id, standard, marks, academic_year, sort_order)
            select r.id, y.item->>'standard', (y.item->>'marks')::numeric,
                   y.item->>'academicYear', y.ordinality::integer
            from public.student_academic_records r
            cross join lateral jsonb_array_elements(coalesce(r.details->'yearResults', '[]'::jsonb))
                with ordinality as y(item, ordinality)
            where r.details <> '{}'::jsonb
            on conflict do nothing
        $migration$;

        execute 'alter table public.student_academic_records drop column details';
    end if;
end;
$$;

create index if not exists student_academic_records_user_created_idx
    on public.student_academic_records (user_id, created_at desc);

alter table public.profiles
    add column if not exists phone text not null default '';

create table if not exists public.admin_users (
    user_id uuid primary key references auth.users (id) on delete cascade
);

alter table public.profiles enable row level security;
alter table public.admin_users enable row level security;
alter table public.student_academic_records enable row level security;
alter table public.student_academic_semesters enable row level security;
alter table public.student_academic_subjects enable row level security;
alter table public.student_academic_year_results enable row level security;

grant select, insert, update, delete on public.profiles to authenticated;
grant select on public.admin_users to authenticated;
revoke all on public.student_academic_records from anon, public, authenticated;
grant select, insert, delete on public.student_academic_records to authenticated;
revoke all on public.student_academic_semesters, public.student_academic_subjects,
    public.student_academic_year_results from anon, public, authenticated;
grant select, insert, delete on public.student_academic_semesters, public.student_academic_subjects,
    public.student_academic_year_results to authenticated;

drop policy if exists "Owners read own academic records" on public.student_academic_records;
create policy "Owners read own academic records"
    on public.student_academic_records for select
    to authenticated
    using (user_id = (select auth.uid()));

drop policy if exists "Owners insert own academic records" on public.student_academic_records;
create policy "Owners insert own academic records"
    on public.student_academic_records for insert
    to authenticated
    with check (user_id = (select auth.uid()));

drop policy if exists "Owners delete own academic records" on public.student_academic_records;
create policy "Owners delete own academic records"
    on public.student_academic_records for delete
    to authenticated
    using (user_id = (select auth.uid()));

drop policy if exists "Owners read own academic semesters" on public.student_academic_semesters;
create policy "Owners read own academic semesters"
    on public.student_academic_semesters for select
    to authenticated
    using (exists (
        select 1 from public.student_academic_records r
        where r.id = record_id and r.user_id = (select auth.uid())
    ));

drop policy if exists "Owners insert own academic semesters" on public.student_academic_semesters;
create policy "Owners insert own academic semesters"
    on public.student_academic_semesters for insert
    to authenticated
    with check (exists (
        select 1 from public.student_academic_records r
        where r.id = record_id and r.user_id = (select auth.uid())
    ));

drop policy if exists "Owners delete own academic semesters" on public.student_academic_semesters;
create policy "Owners delete own academic semesters"
    on public.student_academic_semesters for delete
    to authenticated
    using (exists (
        select 1 from public.student_academic_records r
        where r.id = record_id and r.user_id = (select auth.uid())
    ));

drop policy if exists "Owners read own academic subjects" on public.student_academic_subjects;
create policy "Owners read own academic subjects"
    on public.student_academic_subjects for select
    to authenticated
    using (exists (
        select 1 from public.student_academic_records r
        where r.id = record_id and r.user_id = (select auth.uid())
    ));

drop policy if exists "Owners insert own academic subjects" on public.student_academic_subjects;
create policy "Owners insert own academic subjects"
    on public.student_academic_subjects for insert
    to authenticated
    with check (exists (
        select 1 from public.student_academic_records r
        where r.id = record_id and r.user_id = (select auth.uid())
    ));

drop policy if exists "Owners delete own academic subjects" on public.student_academic_subjects;
create policy "Owners delete own academic subjects"
    on public.student_academic_subjects for delete
    to authenticated
    using (exists (
        select 1 from public.student_academic_records r
        where r.id = record_id and r.user_id = (select auth.uid())
    ));

drop policy if exists "Owners read own academic year results" on public.student_academic_year_results;
create policy "Owners read own academic year results"
    on public.student_academic_year_results for select
    to authenticated
    using (exists (
        select 1 from public.student_academic_records r
        where r.id = record_id and r.user_id = (select auth.uid())
    ));

drop policy if exists "Owners insert own academic year results" on public.student_academic_year_results;
create policy "Owners insert own academic year results"
    on public.student_academic_year_results for insert
    to authenticated
    with check (exists (
        select 1 from public.student_academic_records r
        where r.id = record_id and r.user_id = (select auth.uid())
    ));

drop policy if exists "Owners delete own academic year results" on public.student_academic_year_results;
create policy "Owners delete own academic year results"
    on public.student_academic_year_results for delete
    to authenticated
    using (exists (
        select 1 from public.student_academic_records r
        where r.id = record_id and r.user_id = (select auth.uid())
    ));

create or replace function public.save_student_academic_record(record_data jsonb)
returns setof public.student_academic_records
language plpgsql
security invoker
set search_path = ''
as $$
declare
    v_user_id uuid := (select auth.uid());
    v_record public.student_academic_records%rowtype;
    v_semester jsonb;
    v_subject jsonb;
    v_year_result jsonb;
    v_semester_number integer;
    v_order integer;
begin
    if v_user_id is null then
        raise exception 'Sign in is required to save education details.';
    end if;
    if record_data->>'level' is null or record_data->>'level' not in ('junior', 'graduation') then
        raise exception 'Invalid education level.';
    end if;

    if record_data->>'eventType' = 'details-updated' then
        delete from public.student_academic_records where user_id = v_user_id;
    end if;

    insert into public.student_academic_records (
        user_id, level, event_type, stream, standard, admission_year, academic_year, annual_fees,
        course, semesters_per_year, course_years, current_course_year, current_semester,
        total_semesters, percentage_11, passing_year_11, percentage_12, passing_year_12
    ) values (
        v_user_id, record_data->>'level', record_data->>'eventType',
        nullif(record_data->>'stream', ''), nullif(record_data->>'standard', ''),
        nullif(record_data->>'admissionYear', '')::integer, nullif(record_data->>'academicYear', ''),
        nullif(record_data->>'annualFees', '')::numeric, nullif(record_data->>'course', ''),
        nullif(record_data->>'semestersPerYear', '')::integer, nullif(record_data->>'courseYears', '')::integer,
        nullif(record_data->>'currentCourseYear', '')::integer, nullif(record_data->>'currentSemester', '')::integer,
        nullif(record_data->>'totalSemesters', '')::integer, nullif(record_data->>'percentage11', '')::numeric,
        nullif(record_data->>'passingYear11', '')::integer, nullif(record_data->>'percentage12', '')::numeric,
        nullif(record_data->>'passingYear12', '')::integer
    ) returning * into v_record;

    if v_record.level = 'junior' then
        v_order := 0;
        for v_subject in select value from jsonb_array_elements(coalesce(record_data->'subjects', '[]'::jsonb))
        loop
            v_order := v_order + 1;
            insert into public.student_academic_subjects (record_id, semester_number, subject_name, credits, sort_order)
            values (v_record.id, null, v_subject #>> '{}', null, v_order);
        end loop;
    else
        for v_semester in select value from jsonb_array_elements(coalesce(record_data->'semesters', '[]'::jsonb))
        loop
            v_semester_number := (v_semester->>'number')::integer;
            insert into public.student_academic_semesters (record_id, semester_number, cgpa)
            values (v_record.id, v_semester_number, nullif(v_semester->>'cgpa', '')::numeric);
            v_order := 0;
            for v_subject in select value from jsonb_array_elements(coalesce(v_semester->'subjects', '[]'::jsonb))
            loop
                v_order := v_order + 1;
                insert into public.student_academic_subjects (record_id, semester_number, subject_name, credits, sort_order)
                values (v_record.id, v_semester_number, v_subject->>'name', nullif(v_subject->>'credits', '')::numeric, v_order);
            end loop;
        end loop;
    end if;

    v_order := 0;
    for v_year_result in select value from jsonb_array_elements(coalesce(record_data->'yearResults', '[]'::jsonb))
    loop
        v_order := v_order + 1;
        insert into public.student_academic_year_results (record_id, standard, marks, academic_year, sort_order)
        values (v_record.id, v_year_result->>'standard', (v_year_result->>'marks')::numeric,
                v_year_result->>'academicYear', v_order);
    end loop;

    return next v_record;
end;
$$;

revoke all on function public.save_student_academic_record(jsonb) from public;
grant execute on function public.save_student_academic_record(jsonb) to authenticated;

create or replace function public.is_site_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (
        select 1
        from public.admin_users
        where user_id = (select auth.uid())
    );
$$;

revoke all on function public.is_site_admin() from public;
grant execute on function public.is_site_admin() to authenticated;

drop policy if exists "Owners and admins read profiles" on public.profiles;
create policy "Owners and admins read profiles"
    on public.profiles for select
    to authenticated
    using (id = (select auth.uid()) or (select public.is_site_admin()));

drop policy if exists "Owners insert own profile" on public.profiles;
create policy "Owners insert own profile"
    on public.profiles for insert
    to authenticated
    with check (id = (select auth.uid()));

drop policy if exists "Owners update own profile" on public.profiles;
create policy "Owners update own profile"
    on public.profiles for update
    to authenticated
    using (id = (select auth.uid()))
    with check (id = (select auth.uid()));

drop policy if exists "Owners and admins remove profiles" on public.profiles;
create policy "Owners and admins remove profiles"
    on public.profiles for delete
    to authenticated
    using (id = (select auth.uid()) or (select public.is_site_admin()));

drop policy if exists "Users read own admin status" on public.admin_users;
create policy "Users read own admin status"
    on public.admin_users for select
    to authenticated
    using (user_id = (select auth.uid()));

create or replace function public.get_public_profile(profile_id uuid)
returns table (
    id uuid,
    name text,
    email text,
    gender text,
    country text,
    city text,
    address text,
    photo_path text
)
language sql
stable
security definer
set search_path = ''
as $$
    select p.id, p.name, p.email, p.gender, p.country, p.city, p.address, p.photo_path
    from public.profiles as p
    where p.id = profile_id and p.is_public;
$$;

revoke all on function public.get_public_profile(uuid) from public;
grant execute on function public.get_public_profile(uuid) to anon, authenticated;

create or replace function public.list_public_profiles_for_admin()
returns table (id uuid, name text)
language sql
stable
security invoker
set search_path = ''
as $$
    select p.id, p.name
    from public.profiles as p
    where p.is_public and (select public.is_site_admin())
    order by p.name;
$$;

revoke all on function public.list_public_profiles_for_admin() from public;
grant execute on function public.list_public_profiles_for_admin() to authenticated;

create or replace function public.delete_own_account()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    delete from auth.users where id = (select auth.uid());
end;
$$;

create or replace function public.delete_account_as_admin(target_user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if not (select public.is_site_admin()) then
        raise exception 'Administrator access is required.';
    end if;
    delete from auth.users where id = target_user_id;
end;
$$;

revoke all on function public.delete_own_account() from public;
revoke all on function public.delete_account_as_admin(uuid) from public;
grant execute on function public.delete_own_account() to authenticated;
grant execute on function public.delete_account_as_admin(uuid) to authenticated;

create or replace function public.sync_auth_profile()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    insert into public.profiles (
        id, name, email, gender, country, city, address, phone, is_public
    )
    values (
        new.id,
        coalesce(new.raw_user_meta_data ->> 'name', ''),
        coalesce(new.email, ''),
        coalesce(new.raw_user_meta_data ->> 'gender', ''),
        coalesce(new.raw_user_meta_data ->> 'country', ''),
        coalesce(new.raw_user_meta_data ->> 'city', ''),
        coalesce(new.raw_user_meta_data ->> 'address', ''),
        coalesce(new.raw_user_meta_data ->> 'phone', ''),
        new.email_confirmed_at is not null
    )
    on conflict (id) do update set
        name = excluded.name,
        email = excluded.email,
        gender = excluded.gender,
        country = excluded.country,
        city = excluded.city,
        address = excluded.address,
        phone = excluded.phone,
        is_public = excluded.is_public;
    return new;
end;
$$;

drop trigger if exists sync_auth_profile on auth.users;
create trigger sync_auth_profile
    after insert or update on auth.users
    for each row execute function public.sync_auth_profile();

insert into public.profiles (
    id, name, email, gender, country, city, address, phone, is_public
)
select
    u.id,
    coalesce(u.raw_user_meta_data ->> 'name', ''),
    coalesce(u.email, ''),
    coalesce(u.raw_user_meta_data ->> 'gender', ''),
    coalesce(u.raw_user_meta_data ->> 'country', ''),
    coalesce(u.raw_user_meta_data ->> 'city', ''),
    coalesce(u.raw_user_meta_data ->> 'address', ''),
    coalesce(u.raw_user_meta_data ->> 'phone', ''),
    u.email_confirmed_at is not null
from auth.users as u
on conflict (id) do nothing;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
    'profile-photos',
    'profile-photos',
    true,
    1572864,
    array['image/jpeg', 'image/png', 'image/webp']
)
on conflict (id) do update set
    public = excluded.public,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "Public can view profile photos" on storage.objects;
create policy "Public can view profile photos"
    on storage.objects for select
    to anon, authenticated
    using (bucket_id = 'profile-photos');

drop policy if exists "Users upload own profile photos" on storage.objects;
create policy "Users upload own profile photos"
    on storage.objects for insert
    to authenticated
    with check (
        bucket_id = 'profile-photos'
        and (storage.foldername(name))[1] = (select auth.uid())::text
    );

drop policy if exists "Users update own profile photos" on storage.objects;
create policy "Users update own profile photos"
    on storage.objects for update
    to authenticated
    using (
        bucket_id = 'profile-photos'
        and (storage.foldername(name))[1] = (select auth.uid())::text
    )
    with check (
        bucket_id = 'profile-photos'
        and (storage.foldername(name))[1] = (select auth.uid())::text
    );

drop policy if exists "Users delete own profile photos" on storage.objects;
create policy "Users delete own profile photos"
    on storage.objects for delete
    to authenticated
    using (
        bucket_id = 'profile-photos'
        and (storage.foldername(name))[1] = (select auth.uid())::text
    );

drop policy if exists "Admins delete profile photos" on storage.objects;
create policy "Admins delete profile photos"
    on storage.objects for delete
    to authenticated
    using (
        bucket_id = 'profile-photos'
        and (select public.is_site_admin())
    );

-- After registering and confirming the administrator account, run this separately:
-- insert into public.admin_users (user_id)
-- select id from auth.users where email = 'ADMIN_EMAIL';

