-- Izdanja desktop aplikacije: koja je zadnja verzija, odakle se skida i kako se provjerava.
--
-- Aplikacija na računaru pita app_release() pri pokretanju i svakih nekoliko sati. Kad ima
-- novija verzija, skine instaler, uporedi SHA-256 i ponudi „Ažuriraj”. Zbir stoji ovdje, a
-- instaler na GitHubu, pa zamijenjen fajl na jednom mjestu nije dovoljan da se instalira.
--
-- Izdanje se objavljuje redom koji ispiše tool/izdanje_windows.py. Loše izdanje se povlači
-- brisanjem reda: ko ga nije instalirao, više ga neće dobiti.
--
-- Samo dodaje tabelu i funkciju; stare aplikacije ih ne zovu. Ne može se pokrenuti ponovo.

create table private.app_releases (
  platform text not null check (platform in ('windows')),
  version text not null check (version ~ '^[0-9]{1,5}\.[0-9]{1,5}\.[0-9]{1,5}$'),
  -- Starije verzije od ove moraju na ažuriranje prije nastavka rada. null: ažuriranje se samo nudi.
  min_version text check (min_version ~ '^[0-9]{1,5}\.[0-9]{1,5}\.[0-9]{1,5}$'),
  url text not null check (url ~ '^https://'),
  sha256 text not null check (sha256 ~ '^[0-9a-f]{64}$'),
  notes text not null default '',
  published_at timestamptz not null default now(),
  primary key (platform, version)
);

-- Zadnje izdanje po broju verzije; null dok nijedno nije objavljeno. Zove se i bez prijave.
create function public.app_release(p_platform text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'version', r.version,
    'min_version', r.min_version,
    'url', r.url,
    'sha256', r.sha256,
    'notes', r.notes
  )
  from private.app_releases r
  where r.platform = p_platform
  order by string_to_array(r.version, '.')::int[] desc
  limit 1;
$$;

revoke execute on function public.app_release(text) from public;
grant execute on function public.app_release(text) to anon, authenticated;
