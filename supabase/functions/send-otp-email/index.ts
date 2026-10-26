// Retired: Supabase Auth issues, verifies and rate-limits email OTPs. Never send
// a caller-selected code or accept arbitrary email delivery through this route.
import { cors, json } from '../_shared/backend.ts';
Deno.serve((req) => req.method === 'OPTIONS'
  ? new Response('ok', { headers: cors })
  : json({ error: 'Use the Supabase Auth email OTP endpoint.' }, 410));
