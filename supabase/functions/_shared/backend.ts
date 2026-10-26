import { createRemoteJWKSet, jwtVerify, type JWTPayload, type JWTVerifyGetKey } from 'npm:jose@6.2.12';

export class HttpError extends Error {
  constructor(public status: number, message: string) { super(message); }
}
export const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
export function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json', 'Cache-Control': 'no-store' } });
}
const firebaseKeys = createRemoteJWKSet(new URL('https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com'));
export async function authenticate(req: Request): Promise<JWTPayload & { sub: string }> {
  const match = /^Bearer ([^\s]+)$/.exec(req.headers.get('authorization') ?? '');
  if (!match) throw new HttpError(401, 'Authentication required');
  const project = Deno.env.get('FIREBASE_PROJECT_ID') ?? 'findipro-7fe13';
  return verifyFirebaseToken(match[1], project, firebaseKeys);
}
export async function verifyFirebaseToken(token: string, project: string, keys: JWTVerifyGetKey): Promise<JWTPayload & { sub: string }> {
  try {
    const { payload } = await jwtVerify(token, keys, {
      algorithms: ['RS256'], issuer: `https://securetoken.google.com/${project}`, audience: project,
      requiredClaims: ['sub', 'exp', 'iat', 'auth_time'], clockTolerance: 5,
    });
    if (!payload.sub || payload.sub.length > 128) throw new Error('Invalid subject');
    return payload as JWTPayload & { sub: string };
  } catch { throw new HttpError(401, 'Invalid or expired authentication'); }
}
export async function readJson(req: Request): Promise<Record<string, unknown>> {
  const reader = req.body?.getReader();
  if (!reader) throw new HttpError(400, 'JSON body required');
  const chunks: Uint8Array[] = []; let length = 0;
  for (;;) {
    const { value, done } = await reader.read(); if (done) break;
    length += value.length;
    if (length > 16384) { await reader.cancel(); throw new HttpError(413, 'Request too large'); }
    chunks.push(value);
  }
  const bytes = new Uint8Array(length); let offset = 0;
  for (const chunk of chunks) { bytes.set(chunk, offset); offset += chunk.length; }
  try {
    const value = JSON.parse(new TextDecoder().decode(bytes));
    if (!value || typeof value !== 'object' || Array.isArray(value)) throw new Error();
    return value;
  } catch { throw new HttpError(400, 'Invalid JSON object'); }
}
export async function adminRequest(path: string, method = 'GET', body?: unknown): Promise<unknown> {
  const url = Deno.env.get('SUPABASE_URL');
  const key = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!url || !key) throw new HttpError(503, 'Backend configuration unavailable');
  const response = await fetch(`${url}${path}`, {
    method, headers: { apikey: key, authorization: `Bearer ${key}`, 'Content-Type': 'application/json', Prefer: 'return=representation' },
    body: body === undefined ? undefined : JSON.stringify(body), signal: AbortSignal.timeout(10000),
  });
  if (!response.ok) throw new HttpError(503, 'Backend operation could not be completed');
  return response.status === 204 ? null : response.json();
}
export async function rows(table: string, filters: Record<string, string>): Promise<Record<string, unknown>[]> {
  return await adminRequest(`/rest/v1/${table}?${new URLSearchParams({ ...filters, limit: '50' })}`) as Record<string, unknown>[];
}
export async function rateLimit(scope: string, subject: string, limit = 30, seconds = 60): Promise<void> {
  const allowed = await adminRequest('/rest/v1/rpc/consume_function_limit', 'POST', {
    p_scope: scope, p_subject: subject, p_limit: limit, p_seconds: seconds,
  });
  if (allowed !== true) throw new HttpError(429, 'Please wait before trying again');
}
export function errorResponse(error: unknown): Response {
  return error instanceof HttpError ? json({ error: error.message }, error.status) : json({ error: 'Request could not be completed' }, 503);
}
