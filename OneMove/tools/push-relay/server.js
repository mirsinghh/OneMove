// OneMove push relay: receives "notify" requests from the patient's phone and forwards them to
// Huawei Push Kit (REST API v3), so caregivers get alerts with the app closed or the phone locked.
//
// Why a relay: sending a push needs the AppGallery Connect service-account private key. That key must
// never live inside the app, so it stays here. Node.js only, no dependencies.
//
//   HUAWEI_KEY_FILE=./private.json RELAY_KEY=some-long-secret node server.js
//
// Without HUAWEI_KEY_FILE it runs in dry-run mode: it validates and logs requests but sends nothing
// (useful to test the app side).

'use strict';
const http = require('http');
const https = require('https');
const crypto = require('crypto');
const fs = require('fs');

const PORT = Number(process.env.PORT || 8787);
const RELAY_KEY = process.env.RELAY_KEY || '';
const KEY_FILE = process.env.HUAWEI_KEY_FILE || '';
// MARKETING works without approval but is shown quietly and has daily limits; apply in AppGallery
// Connect for a stronger category for real alerts, then set PUSH_CATEGORY.
const CATEGORY = process.env.PUSH_CATEGORY || 'MARKETING';
const TEST_MESSAGE = (process.env.PUSH_TEST || 'true') === 'true';
const AUD = 'https://oauth-login.cloud.huawei.com/oauth2/v3/token';
const MAX_BODY = 16 * 1024;
const MAX_TOKENS = 10;

if (RELAY_KEY.length < 12) {
  console.error('Set RELAY_KEY to a secret of at least 12 characters (the patient phone sends it).');
  process.exit(1);
}

let account = null;
if (KEY_FILE) {
  account = JSON.parse(fs.readFileSync(KEY_FILE, 'utf8'));
  for (const f of ['project_id', 'key_id', 'private_key', 'sub_account']) {
    if (!account[f]) {
      console.error(`Key file is missing "${f}"`);
      process.exit(1);
    }
  }
} else {
  console.warn('No HUAWEI_KEY_FILE: dry-run mode, nothing is sent to Huawei.');
}

const b64url = (buf) => Buffer.from(buf).toString('base64').replace(/=+$/, '').replace(/\+/g, '-').replace(/\//g, '_');

// Service-account JWT (PS256), reused until shortly before it expires.
let cachedJwt = '';
let cachedExp = 0;
function jwt() {
  const now = Math.floor(Date.now() / 1000);
  if (cachedJwt && now < cachedExp - 300) {
    return cachedJwt;
  }
  const header = { kid: account.key_id, typ: 'JWT', alg: 'PS256' };
  const payload = { iss: account.sub_account, aud: AUD, iat: now, exp: now + 3600 };
  const input = `${b64url(JSON.stringify(header))}.${b64url(JSON.stringify(payload))}`;
  const sig = crypto.sign('sha256', Buffer.from(input), {
    key: account.private_key,
    padding: crypto.constants.RSA_PKCS1_PSS_PADDING,
    saltLength: 32
  });
  cachedJwt = `${input}.${b64url(sig)}`;
  cachedExp = now + 3600;
  return cachedJwt;
}

function sendToHuawei(tokens, title, body) {
  const message = {
    payload: {
      notification: {
        category: CATEGORY,
        title,
        body,
        clickAction: { actionType: 0 }, // open the app
        foregroundShow: false // if the monitor is already open it shows the alert itself
      }
    },
    target: { token: tokens },
    pushOptions: { testMessage: TEST_MESSAGE }
  };
  const data = JSON.stringify(message);
  return new Promise((resolve) => {
    const req = https.request({
      method: 'POST',
      hostname: 'push-api.cloud.huawei.com',
      path: `/v3/${account.project_id}/messages:send`,
      headers: {
        'Content-Type': 'application/json',
        'Authorization': `Bearer ${jwt()}`,
        'push-type': '0',
        'Content-Length': Buffer.byteLength(data)
      },
      timeout: 10000
    }, (res) => {
      let text = '';
      res.on('data', (c) => { text += c; });
      res.on('end', () => {
        let parsed = {};
        try { parsed = JSON.parse(text); } catch (e) { /* keep raw text */ }
        const ok = res.statusCode === 200 && parsed.code === '80000000';
        resolve({ ok, status: res.statusCode, code: parsed.code, msg: parsed.msg || text.slice(0, 200) });
      });
    });
    req.on('timeout', () => req.destroy(new Error('timeout')));
    req.on('error', (e) => resolve({ ok: false, status: 0, msg: e.message }));
    req.end(data);
  });
}

function keyMatches(given) {
  const a = Buffer.from(String(given || ''));
  const b = Buffer.from(RELAY_KEY);
  return a.length === b.length && crypto.timingSafeEqual(a, b);
}

function reply(res, status, obj) {
  res.writeHead(status, { 'Content-Type': 'application/json' });
  res.end(JSON.stringify(obj));
}

http.createServer((req, res) => {
  if (req.method === 'GET' && req.url === '/health') {
    return reply(res, 200, { ok: true, dryRun: !account });
  }
  if (req.method !== 'POST' || req.url !== '/notify') {
    return reply(res, 404, { ok: false });
  }
  if (!keyMatches(req.headers['x-relay-key'])) {
    return reply(res, 401, { ok: false, msg: 'bad relay key' });
  }
  let raw = '';
  req.on('data', (c) => {
    raw += c;
    if (raw.length > MAX_BODY) {
      req.destroy();
    }
  });
  req.on('end', async () => {
    let body;
    try { body = JSON.parse(raw); } catch (e) { return reply(res, 400, { ok: false, msg: 'bad json' }); }
    const tokens = Array.isArray(body.tokens) ?
      body.tokens.filter((t) => typeof t === 'string' && t.length > 0).slice(0, MAX_TOKENS) : [];
    const title = String(body.title || '').slice(0, 100);
    const text = String(body.body || '').slice(0, 200);
    if (tokens.length === 0 || title.length === 0) {
      return reply(res, 400, { ok: false, msg: 'tokens and title required' });
    }
    const stamp = new Date().toISOString();
    if (!account) {
      console.log(`${stamp} [dry-run] ${tokens.length} token(s): ${title} | ${text}`);
      return reply(res, 200, { ok: true, dryRun: true });
    }
    const r = await sendToHuawei(tokens, title, text);
    console.log(`${stamp} ${r.ok ? 'sent' : 'FAILED'} ${tokens.length} token(s) status=${r.status} code=${r.code || '-'} ${r.ok ? '' : r.msg}`);
    return reply(res, r.ok ? 200 : 502, { ok: r.ok, code: r.code, msg: r.ok ? 'sent' : r.msg });
  });
}).listen(PORT, '0.0.0.0', () => {
  console.log(`OneMove push relay on port ${PORT}${account ? '' : ' (dry-run)'}`);
});
