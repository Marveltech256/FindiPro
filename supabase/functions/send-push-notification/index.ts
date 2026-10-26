import { authenticate, readJson, rows, adminRequest, rateLimit, HttpError, errorResponse, json, cors } from '../_shared/backend.ts';
import { authorizeEvent } from '../_shared/push_policy.ts';

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

// In-memory token cache for FCM OAuth2 access token
let cachedAccessToken: string | null = null;
let tokenExpiryTime = 0;

/**
 * Converts a PEM-formatted private key string to an ArrayBuffer.
 */
function pemToArrayBuffer(pem: string): ArrayBuffer {
  const cleanPem = pem
    .replace(/-----BEGIN [A-Z0-9_-]+-----/g, "")
    .replace(/-----END [A-Z0-9_-]+-----/g, "")
    .replace(/[\r\n\s]/g, "");
  const binary = atob(cleanPem);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes.buffer;
}

/**
 * Encodes a string or Uint8Array to base64url format.
 */
function base64UrlEncode(data: string | Uint8Array): string {
  let base64: string;
  if (typeof data === "string") {
    base64 = btoa(data);
  } else {
    let binary = "";
    const len = data.byteLength;
    for (let i = 0; i < len; i++) {
      binary += String.fromCharCode(data[i]);
    }
    base64 = btoa(binary);
  }
  return base64.replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

/**
 * Retrieves a valid OAuth2 access token for Firebase Cloud Messaging HTTP v1 API.
 */
async function getFcmAccessToken(serviceAccount: {
  client_email: string;
  private_key: string;
  project_id: string;
}): Promise<string> {
  const now = Math.floor(Date.now() / 1000);

  // Return cached token if valid for at least 5 more minutes
  if (cachedAccessToken && tokenExpiryTime > now + 300) {
    return cachedAccessToken;
  }

  const header = {
    alg: "RS256",
    typ: "JWT",
  };

  const claim = {
    iss: serviceAccount.client_email,
    sub: serviceAccount.client_email,
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
  };

  const encodedHeader = base64UrlEncode(JSON.stringify(header));
  const encodedClaim = base64UrlEncode(JSON.stringify(claim));
  const unsignedToken = `${encodedHeader}.${encodedClaim}`;

  const binaryKey = pemToArrayBuffer(serviceAccount.private_key);
  const cryptoKey = await crypto.subtle.importKey(
    "pkcs8",
    binaryKey,
    {
      name: "RSASSA-PKCS1-v1_5",
      hash: "SHA-256",
    },
    false,
    ["sign"]
  );

  const encoder = new TextEncoder();
  const signatureBuffer = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    cryptoKey,
    encoder.encode(unsignedToken)
  );

  const signature = base64UrlEncode(new Uint8Array(signatureBuffer));
  const signedJwt = `${unsignedToken}.${signature}`;

  const tokenResponse = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: {
      "Content-Type": "application/x-www-form-urlencoded",
    },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: signedJwt,
    }),
  });

  if (!tokenResponse.ok) {
    const errorText = await tokenResponse.text();
    throw new Error(`Failed to obtain Google OAuth2 access token: ${tokenResponse.status} ${errorText}`);
  }

  const tokenData = await tokenResponse.json();
  cachedAccessToken = tokenData.access_token;
  tokenExpiryTime = now + (tokenData.expires_in || 3600);

  return cachedAccessToken!;
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405);
  try {
    const identity = await authenticate(req);
    await rateLimit('push:actor', identity.sub);
    const payload = await readJson(req);
    if (payload.token || payload.tokens || payload.service_account) throw new HttpError(400, 'Client routing credentials are not accepted');
    const recipientId = String(payload.recipient_id ?? '');
    if (!/^[0-9a-f-]{36}$/i.test(recipientId)) throw new HttpError(400, 'Invalid recipient');
    const actors = await rows('profiles', { firebase_uid: 'eq.' + identity.sub });
    const recipients = await rows('profiles', { id: 'eq.' + recipientId });
    if (actors.length !== 1 || recipients.length !== 1 || actors[0].is_blocked === true || recipients[0].is_blocked === true) throw new HttpError(403, 'Account unavailable');
    const actor = actors[0]; const recipient = recipients[0];
    await rateLimit('push:pair', String(actor.id) + ':' + recipientId, 10);
    const data = payload.data && typeof payload.data === 'object' && !Array.isArray(payload.data) ? payload.data as Record<string, unknown> : {};
    const type = String(data.type ?? '');
    const kind = type === 'message' ? 'messages' : type.startsWith('quotation_') ? 'quotations' : type === 'review' ? 'reviews' : type === 'verification' ? 'verification_requests' : 'bookings';
    const reference = String(data.message_id ?? data.quotation_id ?? data.review_id ?? data.request_id ?? data.booking_id ?? data.job_id ?? '');
    if (!/^[0-9a-f-]{36}$/i.test(reference)) throw new HttpError(400, 'A persisted event reference is required');
    const events = await rows(kind, { id: 'eq.' + reference });
    if (events.length !== 1) throw new HttpError(403, 'Event unavailable');
    const event = { ...events[0] };
    for (const field of ['sender_id','receiver_id','client_id','customer_id','provider_id']) {
      if (event[field] === actor.firebase_uid) event[field] = actor.id;
      if (event[field] === recipient.firebase_uid) event[field] = recipient.id;
    }
    authorizeEvent(String(actor.id), recipientId, event, type, actor.role === 'admin');
    const serviceAccount = JSON.parse(Deno.env.get('FIREBASE_SERVICE_ACCOUNT') ?? Deno.env.get('FCM_SERVICE_ACCOUNT_KEY') ?? '{}');
    const projectId = Deno.env.get('FIREBASE_PROJECT_ID') ?? 'findipro-7fe13';
    if (serviceAccount.project_id !== projectId || !serviceAccount.private_key || !serviceAccount.client_email) throw new HttpError(503, 'Push configuration unavailable');
    const accessToken = await getFcmAccessToken(serviceAccount);
    const devices = await rows('user_device_tokens', { user_id: 'eq.' + recipientId, is_active: 'eq.true' });
    const title = type === 'message' ? String(actor.full_name ?? 'FindiPro user') : 'FindiPro update';
    const body = type === 'message' ? String(event.message ?? event.text ?? '').slice(0, 200) : 'You have a new ' + type.replaceAll('_', ' ') + ' update.';
    const safeData: Record<string,string> = { type, sender_id: String(actor.firebase_uid), recipient_id: String(recipient.firebase_uid), title, body };
    for (const key of ['message_id','quotation_id','review_id','request_id','booking_id','job_id']) if (data[key] === reference) safeData[key] = reference;
    let successCount = 0; let failureCount = 0;
    for (const device of devices.slice(0, 20)) {
      if (typeof device.fcm_token !== 'string' || !device.fcm_token) continue;
      const response = await fetch('https://fcm.googleapis.com/v1/projects/' + projectId + '/messages:send', {
        method: 'POST', headers: { authorization: 'Bearer ' + accessToken, 'content-type': 'application/json' },
        body: JSON.stringify({ message: { token: device.fcm_token, notification: { title, body }, data: safeData,
          android: { priority: 'HIGH', notification: { channel_id: 'high_importance_channel', sound: 'default' } } } }),
        signal: AbortSignal.timeout(10000),
      });
      if (response.ok) successCount++;
      else {
        failureCount++;
        if ((await response.text()).includes('UNREGISTERED')) await adminRequest('/rest/v1/user_device_tokens?id=eq.' + encodeURIComponent(String(device.id)), 'PATCH', { is_active: false });
      }
    }
    return json({ success: successCount > 0, successCount, failureCount });
  } catch (error) { return errorResponse(error); }
});
