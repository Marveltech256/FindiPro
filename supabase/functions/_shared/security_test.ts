import { generateKeyPair, SignJWT } from 'npm:jose@6.2.12';
import { authenticate, HttpError, readJson, verifyFirebaseToken } from './backend.ts';
import { authorizeEvent } from './push_policy.ts';

function assert(value: unknown): asserts value { if (!value) throw new Error('Assertion failed'); }
async function rejects(fn: () => unknown, status: number) {
  try { await fn(); } catch (error) { assert(error instanceof HttpError && error.status === status); return; }
  throw new Error('Expected rejection');
}
Deno.test('missing bearer authentication is rejected before backend access', async () => {
  await rejects(() => authenticate(new Request('https://example.test')), 401);
});
Deno.test('signed Firebase identity requires correct project, subject and expiry', async () => {
  const { privateKey, publicKey } = await generateKeyPair('RS256');
  const make = (project: string, expiry = '1h') => new SignJWT({ auth_time: Math.floor(Date.now()/1000) })
    .setProtectedHeader({ alg: 'RS256', kid: 'test' }).setSubject('alice')
    .setIssuer(`https://securetoken.google.com/${project}`).setAudience(project)
    .setIssuedAt().setExpirationTime(expiry).sign(privateKey);
  assert((await verifyFirebaseToken(await make('findipro-7fe13'), 'findipro-7fe13', () => publicKey)).sub === 'alice');
  await rejects(async () => verifyFirebaseToken(await make('another-project'), 'findipro-7fe13', () => publicKey), 401);
  await rejects(async () => verifyFirebaseToken(await make('findipro-7fe13','-1h'), 'findipro-7fe13', () => publicKey), 401);
});
Deno.test('push authorization checks actual persisted participants and status', async () => {
  authorizeEvent('alice','bob',{ sender_id:'alice',receiver_id:'bob' },'message');
  await rejects(() => authorizeEvent('mallory','bob',{ sender_id:'alice',receiver_id:'bob' },'message'),403);
  await rejects(() => authorizeEvent('alice','mallory',{ sender_id:'alice',receiver_id:'bob' },'message'),403);
  await rejects(() => authorizeEvent('bob','alice',{ provider_id:'bob',client_id:'alice',status:'requested' },'hire_accepted'),403);
  authorizeEvent('bob','alice',{ provider_id:'bob',client_id:'alice',status:'accepted' },'hire_accepted');
  await rejects(() => authorizeEvent('alice','bob',{},'payment_success'),403);
});
Deno.test('JSON body is bounded and must be an object', async () => {
  assert((await readJson(new Request('https://example.test',{method:'POST',body:'{"ok":true}'}))).ok === true);
  await rejects(() => readJson(new Request('https://example.test',{method:'POST',body:'[]'})),400);
  await rejects(() => readJson(new Request('https://example.test',{method:'POST',body:' '.repeat(16385)})),413);
});
