import test, { afterEach, beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import worker from './worker.js';

const explainFixture = JSON.parse(
  readFileSync(new URL('./fixtures/explain-v1.0.9.json', import.meta.url), 'utf8'),
);
const eventFixture = readFileSync(
  new URL('./fixtures/event-v1.0.9.json', import.meta.url),
  'utf8',
);

const originalFetch = globalThis.fetch;
let upstreamCalls = [];
let limiterCalls = [];
let eventWrites = [];

beforeEach(() => {
  upstreamCalls = [];
  limiterCalls = [];
  eventWrites = [];
  globalThis.fetch = async (url, init) => {
    upstreamCalls.push({ url: String(url), init });
    return new Response(
      JSON.stringify({
        choices: [
          { message: { role: 'assistant', content: 'The word creates.' } },
        ],
      }),
      { status: 200, headers: { 'content-type': 'application/json' } },
    );
  };
});

afterEach(() => {
  globalThis.fetch = originalFetch;
});

function makeEnv(overrides = {}) {
  const env = {
    LIMITER: {
      limit: async (options) => {
        limiterCalls.push({ binding: 'LIMITER', ...options });
        return { success: true };
      },
    },
    EVENT_LIMITER: {
      limit: async (options) => {
        limiterCalls.push({ binding: 'EVENT_LIMITER', ...options });
        return { success: true };
      },
    },
    EVENTS: {
      writeDataPoint: (point) => {
        eventWrites.push(point);
      },
    },
    OPENROUTER_API_KEY: 'test-openrouter-key',
    ALLOWED_MODELS: 'nvidia/nemotron-3.5-lightning:free',
    ...overrides,
  };
  for (const [key, value] of Object.entries(env)) {
    if (value === undefined) delete env[key];
  }
  return env;
}

function explainRequest(body = explainFixture, headers = {}) {
  return new Request('https://proxy.example/explain', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'CF-Connecting-IP': '203.0.113.7',
      ...headers,
    },
    body: typeof body === 'string' ? body : JSON.stringify(body),
  });
}

function eventRequest(body = eventFixture, headers = {}) {
  return new Request('https://proxy.example/event', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'CF-Connecting-IP': '203.0.113.7',
      ...headers,
    },
    body: typeof body === 'string' ? body : JSON.stringify(body),
  });
}

async function jsonBody(response) {
  return JSON.parse(await response.text());
}

test('released v1.0.9 explain body still works unchanged', async () => {
  const env = makeEnv();
  const response = await worker.fetch(explainRequest(), env);
  assert.equal(response.status, 200);
  assert.equal(upstreamCalls.length, 1);
  assert.equal(
    upstreamCalls[0].url,
    'https://openrouter.ai/api/v1/chat/completions',
  );
  assert.equal(
    upstreamCalls[0].init.headers.Authorization,
    'Bearer test-openrouter-key',
  );
  const forwarded = JSON.parse(upstreamCalls[0].init.body);
  assert.deepEqual(forwarded, explainFixture);
  assert.deepEqual(limiterCalls, [
    { binding: 'LIMITER', key: 'explain:203.0.113.7' },
  ]);
  const body = await jsonBody(response);
  assert.equal(body.choices[0].message.content, 'The word creates.');
});

test('explain body is rebuilt from the schema, capping max_tokens', async () => {
  const env = makeEnv();
  const body = {
    ...explainFixture,
    max_tokens: 100000,
    temperature: 0.7,
  };
  const response = await worker.fetch(explainRequest(body), env);
  assert.equal(response.status, 200);
  const forwarded = JSON.parse(upstreamCalls[0].init.body);
  assert.equal(forwarded.max_tokens, 4000);
  assert.equal(forwarded.temperature, 0.7);
  assert.deepEqual(Object.keys(forwarded).sort(), [
    'max_tokens',
    'messages',
    'model',
    'reasoning',
    'temperature',
  ]);
});

test('rejects extra fields instead of forwarding them', async () => {
  const env = makeEnv();
  for (const extra of [
    { stream: true },
    { tools: [{ type: 'function' }] },
    { provider: { order: ['other'] } },
    { transforms: ['hide'] },
  ]) {
    const response = await worker.fetch(
      explainRequest({ ...explainFixture, ...extra }),
      env,
    );
    assert.equal(response.status, 400);
    const body = await jsonBody(response);
    assert.equal(body.error, 'invalid_request');
  }
  assert.equal(upstreamCalls.length, 0);
});

test('rejects malformed explain schemas', async () => {
  const env = makeEnv();
  const badBodies = [
    { ...explainFixture, model: 'openai/gpt-other' },
    { ...explainFixture, max_tokens: 0 },
    { ...explainFixture, max_tokens: '4000' },
    { ...explainFixture, temperature: 5 },
    { ...explainFixture, reasoning: { exclude: true, extra: 1 } },
    { ...explainFixture, reasoning: { exclude: false } },
    { ...explainFixture, reasoning: { exclude: true, effort: 'extreme' } },
    {
      ...explainFixture,
      messages: [{ role: 'system', content: 'one' }],
    },
    {
      ...explainFixture,
      messages: [
        { role: 'user', content: 'reversed' },
        { role: 'system', content: 'reversed' },
      ],
    },
    {
      ...explainFixture,
      messages: [
        { role: 'system', content: 'ok' },
        { role: 'user', content: 42 },
      ],
    },
    {
      ...explainFixture,
      messages: [
        { role: 'system', content: 'ok' },
        { role: 'user', content: 'ok', extra: 'no' },
      ],
    },
    {
      ...explainFixture,
      messages: [
        { role: 'system', content: 'x'.repeat(8001) },
        { role: 'user', content: 'ok' },
      ],
    },
  ];
  for (const body of badBodies) {
    const response = await worker.fetch(explainRequest(body), env);
    assert.ok([400, 403].includes(response.status), JSON.stringify(body).slice(0, 80));
  }
  assert.equal(upstreamCalls.length, 0);
});

test('rejects oversized explain bodies by byte length', async () => {
  const env = makeEnv();
  const big = `${JSON.stringify({
    ...explainFixture,
    messages: [
      { role: 'system', content: 'ok' },
      { role: 'user', content: 'x'.repeat(40 * 1024) },
    ],
  })}`;
  const response = await worker.fetch(explainRequest(big), env);
  assert.equal(response.status, 413);
  assert.equal(upstreamCalls.length, 0);

  // Multibyte text whose character count is under the cap but UTF-8 bytes are over.
  const hebrew = JSON.stringify({
    ...explainFixture,
    messages: [
      { role: 'system', content: 'ok' },
      { role: 'user', content: 'א'.repeat(18000) },
    ],
  });
  assert.ok(hebrew.length < 32 * 1024);
  const second = await worker.fetch(explainRequest(hebrew), env);
  assert.equal(second.status, 413);
});

test('explain fails closed with a named error when a binding is missing', async () => {
  const cases = [
    ['LIMITER', makeEnv({ LIMITER: undefined })],
    ['OPENROUTER_API_KEY', makeEnv({ OPENROUTER_API_KEY: undefined })],
    ['OPENROUTER_API_KEY', makeEnv({ OPENROUTER_API_KEY: '   ' })],
    ['ALLOWED_MODELS', makeEnv({ ALLOWED_MODELS: undefined })],
    ['ALLOWED_MODELS', makeEnv({ ALLOWED_MODELS: '' })],
  ];
  for (const [binding, env] of cases) {
    const response = await worker.fetch(explainRequest(), env);
    assert.equal(response.status, 503);
    const body = await jsonBody(response);
    assert.equal(body.error, 'missing_binding');
    assert.equal(body.binding, binding);
  }
  assert.equal(upstreamCalls.length, 0);
});

test('explain rate limit is enforced per IP and fails closed', async () => {
  const env = makeEnv({
    LIMITER: { limit: async (options) => {
      limiterCalls.push({ binding: 'LIMITER', ...options });
      return { success: false };
    } },
  });
  const response = await worker.fetch(explainRequest(), env);
  assert.equal(response.status, 429);
  assert.equal(upstreamCalls.length, 0);
  assert.deepEqual(limiterCalls, [
    { binding: 'LIMITER', key: 'explain:203.0.113.7' },
  ]);

  const throwing = makeEnv({
    LIMITER: { limit: async () => { throw new Error('binding down'); } },
  });
  const failed = await worker.fetch(explainRequest(), throwing);
  assert.equal(failed.status, 503);
  assert.equal((await jsonBody(failed)).error, 'limiter_unavailable');
});

test('only POST is allowed', async () => {
  const env = makeEnv();
  const response = await worker.fetch(
    new Request('https://proxy.example/explain', { method: 'GET' }),
    env,
  );
  assert.equal(response.status, 405);
});

test('released v1.0.9 event body is accepted unchanged', async () => {
  const env = makeEnv();
  const response = await worker.fetch(eventRequest(), env);
  assert.equal(response.status, 204);
  assert.deepEqual(eventWrites, [
    {
      indexes: ['app_open'],
      blobs: ['app_open', 'en', 'android'],
      doubles: [0],
    },
  ]);
  assert.deepEqual(limiterCalls, [
    { binding: 'EVENT_LIMITER', key: 'event:203.0.113.7' },
  ]);
});

test('event accepts older released field shapes and clamps day', async () => {
  const env = makeEnv();
  const response = await worker.fetch(
    eventRequest({ event: 'chapter_read', language: 'pt', platform: 'ios', day: 9 }),
    env,
  );
  assert.equal(response.status, 204);
  assert.deepEqual(eventWrites[0].blobs, ['chapter_read', 'pt', 'ios']);
  assert.deepEqual(eventWrites[0].doubles, [9]);

  const clamped = await worker.fetch(
    eventRequest({ event: 'app_open', language: 'en', platform: 'android', day: -4 }),
    env,
  );
  assert.equal(clamped.status, 204);
  assert.deepEqual(eventWrites[1].doubles, [0]);
});

test('event rate limits, caps bytes, and validates schema', async () => {
  const env = makeEnv();
  const badJson = await worker.fetch(eventRequest('not json'), env);
  assert.equal(badJson.status, 400);
  const unknown = await worker.fetch(
    eventRequest({ ...JSON.parse(eventFixture), event: 'made_up' }),
    env,
  );
  assert.equal(unknown.status, 400);
  assert.equal((await jsonBody(unknown)).error, 'unknown_event');
  const extra = await worker.fetch(
    eventRequest({ ...JSON.parse(eventFixture), text: 'reader input' }),
    env,
  );
  assert.equal(extra.status, 400);
  const badDay = await worker.fetch(
    eventRequest({ ...JSON.parse(eventFixture), day: 'today' }),
    env,
  );
  assert.equal(badDay.status, 400);
  const badLanguage = await worker.fetch(
    eventRequest({ ...JSON.parse(eventFixture), language: '<script>' }),
    env,
  );
  assert.equal(badLanguage.status, 400);

  const oversized = await worker.fetch(
    eventRequest({ ...JSON.parse(eventFixture), language: 'x'.repeat(1200) }),
    env,
  );
  assert.equal(oversized.status, 413);

  const multibyte = JSON.stringify({
    ...JSON.parse(eventFixture),
    language: 'א'.repeat(600),
  });
  assert.ok(multibyte.length < 1024);
  const tooLargeBytes = await worker.fetch(eventRequest(multibyte), env);
  assert.equal(tooLargeBytes.status, 413);

  assert.equal(eventWrites.length, 0);

  const limited = makeEnv({
    EVENT_LIMITER: { limit: async () => ({ success: false }) },
  });
  const denied = await worker.fetch(eventRequest(), limited);
  assert.equal(denied.status, 429);
  assert.equal(eventWrites.length, 0);
});

test('event fails closed with a named error when a binding is missing', async () => {
  for (const [binding, env] of [
    ['EVENT_LIMITER', makeEnv({ EVENT_LIMITER: undefined })],
    ['EVENTS', makeEnv({ EVENTS: undefined })],
    ['EVENTS', makeEnv({ EVENTS: {} })],
  ]) {
    const response = await worker.fetch(eventRequest(), env);
    assert.equal(response.status, 503);
    const body = await jsonBody(response);
    assert.equal(body.error, 'missing_binding');
    assert.equal(body.binding, binding);
  }
  assert.equal(eventWrites.length, 0);
});
