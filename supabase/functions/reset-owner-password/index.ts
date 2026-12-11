// Prodavac gazdi koji je zaboravio lozinku postavlja novu privremenu lozinku.
// Lozinku tuđeg naloga može promijeniti samo ključ servera, zato ovo ne radi aplikacija.
// Poziva se samo uz prijavu prodavca; ko nije prodavac dobija grešku 403.
// Mijenja se samo lozinka naloga koji je gazda nekog lokala, nikad prodavca.

import { createClient } from 'npm:@supabase/supabase-js@2';

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

function reply(status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, 'Content-Type': 'application/json' },
  });
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });

  const url = Deno.env.get('SUPABASE_URL')!;
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY')!;
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;

  // Klijent sa prijavom pozivaoca: baza sama provjerava da je prodavac.
  const caller = createClient(url, anonKey, {
    global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } },
  });
  const { data: isVendor } = await caller.rpc('vendor_whoami');
  if (isVendor !== true) return reply(403, { error: 'Samo za prodavca.' });
  const { data: me } = await caller.auth.getUser();

  const body = await req.json().catch(() => null);
  const email = String(body?.email ?? '').trim().toLowerCase();
  const password = String(body?.password ?? '');
  if (!email.includes('@')) return reply(400, { error: 'Neispravan e-mail gazde.' });
  if (password.length < 8) return reply(400, { error: 'Lozinka mora imati bar 8 znakova.' });
  if (me?.user?.email?.toLowerCase() === email) {
    return reply(400, { error: 'Svoju lozinku mijenjate dugmetom Promijeni lozinku.' });
  }

  const admin = createClient(url, serviceKey, { auth: { persistSession: false } });

  // Nalog po e-mailu; nalozi se listaju po stranicama.
  let userId: string | undefined;
  for (let page = 1; !userId; page++) {
    const { data, error } = await admin.auth.admin.listUsers({ page, perPage: 1000 });
    if (error) return reply(500, { error: `Nalozi nisu učitani: ${error.message}` });
    userId = data.users.find((u) => u.email?.toLowerCase() === email)?.id;
    if (data.users.length < 1000) break;
  }
  if (!userId) return reply(404, { error: 'Nalog sa tim e-mailom ne postoji.' });

  // Samo gazda nekog lokala, nikad prodavac ili nalog bez firme.
  const { data: owner } = await admin
    .from('org_admins')
    .select('org_id')
    .eq('user_id', userId)
    .limit(1);
  if (!owner?.length) return reply(400, { error: 'Taj nalog nije gazda nijednog lokala.' });

  const { error: updateError } = await admin.auth.admin.updateUserById(userId, { password });
  if (updateError) return reply(400, { error: `Lozinka nije promijenjena: ${updateError.message}` });

  return reply(200, { ok: true });
});
