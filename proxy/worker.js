// Aleph AI proxy: holds the OpenRouter key so it never ships inside the app.
// Also receives the opt-in anonymous usage counts at POST /event.
//
// The app sends a chat-completion body shaped by explain_service.dart. This
// worker validates a strict schema, rebuilds the upstream request from only
// those known fields, caps sizes, rate-limits per client IP, and forwards it.
// Nothing from the client body is forwarded unvalidated.
//
// Deploy: see proxy/README.md.

const OPENROUTER = 'https://openrouter.ai/api/v1/chat/completions';
const MAX_TOKENS = 4000;
const MAX_BODY_BYTES = 32 * 1024;
const MAX_EVENT_BYTES = 1024;
const MAX_MESSAGE_CHARS = 8000;
const MAX_MODEL_ID_CHARS = 128;

const EXPLAIN_FIELDS = new Set([
  'model',
  'max_tokens',
  'temperature',
  'reasoning',
  'messages',
]);
const REASONING_FIELDS = new Set(['exclude', 'effort']);
const MESSAGE_FIELDS = new Set(['role', 'content']);
const REASONING_EFFORTS = new Set(['low', 'medium', 'high']);
const EVENT_FIELDS = new Set(['event', 'language', 'platform', 'day']);

const encoder = new TextEncoder();

function jsonError(status, error, extra = {}) {
  return new Response(JSON.stringify({ error, ...extra }), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

function missingBinding(binding) {
  return jsonError(503, 'missing_binding', { binding });
}

function isPlainObject(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function byteLength(text) {
  return encoder.encode(text).length;
}

async function readTextCapped(request, maxBytes) {
  const declared = request.headers.get('content-length');
  if (declared !== null) {
    const declaredBytes = Number(declared);
    if (Number.isFinite(declaredBytes) && declaredBytes > maxBytes) {
      return { tooLarge: true };
    }
  }
  let text;
  try {
    text = await request.text();
  } catch {
    return { invalid: true };
  }
  if (byteLength(text) > maxBytes) return { tooLarge: true };
  return { text };
}

function clientIp(request) {
  return request.headers.get('CF-Connecting-IP') ?? 'unknown';
}

async function checkLimit(env, bindingName, key) {
  const limiter = env[bindingName];
  if (!limiter || typeof limiter.limit !== 'function') {
    return { response: missingBinding(bindingName) };
  }
  let result;
  try {
    result = await limiter.limit({ key });
  } catch {
    return {
      response: jsonError(503, 'limiter_unavailable', { binding: bindingName }),
    };
  }
  if (result && result.success === true) return {};
  if (result && result.success === false) {
    return { response: jsonError(429, 'rate_limited') };
  }
  return {
    response: jsonError(503, 'limiter_unavailable', { binding: bindingName }),
  };
}

function allowedModels(env) {
  if (typeof env.ALLOWED_MODELS !== 'string' || env.ALLOWED_MODELS.trim() === '') {
    return null;
  }
  return env.ALLOWED_MODELS.split(',')
    .map((model) => model.trim())
    .filter((model) => model.length > 0);
}

export default {
  async fetch(request, env = {}) {
    if (request.method !== 'POST') {
      return jsonError(405, 'method_not_allowed');
    }
    const pathname = new URL(request.url).pathname;
    if (pathname === '/event') return recordEvent(request, env);
    return handleExplain(request, env);
  },
};

async function handleExplain(request, env) {
  const limiter = env.LIMITER;
  if (!limiter || typeof limiter.limit !== 'function') {
    return missingBinding('LIMITER');
  }
  if (typeof env.OPENROUTER_API_KEY !== 'string' || env.OPENROUTER_API_KEY.trim() === '') {
    return missingBinding('OPENROUTER_API_KEY');
  }
  const allowed = allowedModels(env);
  if (allowed === null || allowed.length === 0) {
    return missingBinding('ALLOWED_MODELS');
  }

  const limited = await checkLimit(env, 'LIMITER', `explain:${clientIp(request)}`);
  if (limited.response) return limited.response;

  const read = await readTextCapped(request, MAX_BODY_BYTES);
  if (read.tooLarge) return jsonError(413, 'request_too_large');
  if (read.invalid) return jsonError(400, 'invalid_body');

  let body;
  try {
    body = JSON.parse(read.text);
  } catch {
    return jsonError(400, 'invalid_json');
  }
  if (!isPlainObject(body)) return jsonError(400, 'invalid_request');

  for (const key of Object.keys(body)) {
    if (!EXPLAIN_FIELDS.has(key)) {
      return jsonError(400, 'invalid_request', { field: key });
    }
  }

  if (
    typeof body.model !== 'string' ||
    body.model.length === 0 ||
    body.model.length > MAX_MODEL_ID_CHARS
  ) {
    return jsonError(400, 'invalid_request', { field: 'model' });
  }
  if (!allowed.includes(body.model)) {
    return jsonError(403, 'model_not_allowed');
  }

  if (!Number.isInteger(body.max_tokens) || body.max_tokens < 1) {
    return jsonError(400, 'invalid_request', { field: 'max_tokens' });
  }
  const maxTokens = Math.min(body.max_tokens, MAX_TOKENS);

  let temperature = 0.3;
  if (body.temperature !== undefined) {
    if (
      typeof body.temperature !== 'number' ||
      !Number.isFinite(body.temperature) ||
      body.temperature < 0 ||
      body.temperature > 2
    ) {
      return jsonError(400, 'invalid_request', { field: 'temperature' });
    }
    temperature = body.temperature;
  }

  let effort;
  if (body.reasoning !== undefined) {
    if (!isPlainObject(body.reasoning)) {
      return jsonError(400, 'invalid_request', { field: 'reasoning' });
    }
    for (const key of Object.keys(body.reasoning)) {
      if (!REASONING_FIELDS.has(key)) {
        return jsonError(400, 'invalid_request', { field: `reasoning.${key}` });
      }
    }
    if (
      body.reasoning.exclude !== undefined &&
      body.reasoning.exclude !== true
    ) {
      return jsonError(400, 'invalid_request', { field: 'reasoning.exclude' });
    }
    if (body.reasoning.effort !== undefined) {
      if (
        typeof body.reasoning.effort !== 'string' ||
        !REASONING_EFFORTS.has(body.reasoning.effort)
      ) {
        return jsonError(400, 'invalid_request', { field: 'reasoning.effort' });
      }
      effort = body.reasoning.effort;
    }
  }

  if (!Array.isArray(body.messages) || body.messages.length !== 2) {
    return jsonError(400, 'invalid_request', { field: 'messages' });
  }
  const system = validateMessage(body.messages[0], 'system');
  const user = validateMessage(body.messages[1], 'user');
  if (system === null || user === null) {
    return jsonError(400, 'invalid_request', { field: 'messages' });
  }

  // Rebuild from the validated fields only; no client field passes through.
  const upstreamBody = {
    model: body.model,
    max_tokens: maxTokens,
    temperature,
    reasoning: effort ? { exclude: true, effort } : { exclude: true },
    messages: [system, user],
  };

  let upstream;
  try {
    upstream = await fetch(OPENROUTER, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${env.OPENROUTER_API_KEY}`,
        'Content-Type': 'application/json',
        'HTTP-Referer': 'https://github.com/cYoren/Aleph',
        'X-Title': 'Aleph',
      },
      body: JSON.stringify(upstreamBody),
    });
  } catch {
    return jsonError(502, 'upstream_unreachable');
  }

  return new Response(upstream.body, {
    status: upstream.status,
    headers: { 'Content-Type': 'application/json' },
  });
}

function validateMessage(message, expectedRole) {
  if (!isPlainObject(message)) return null;
  const keys = Object.keys(message);
  if (keys.length !== MESSAGE_FIELDS.size) return null;
  if (!keys.every((key) => MESSAGE_FIELDS.has(key))) return null;
  if (message.role !== expectedRole) return null;
  if (
    typeof message.content !== 'string' ||
    message.content.trim().length === 0 ||
    message.content.length > MAX_MESSAGE_CHARS
  ) {
    return null;
  }
  return { role: expectedRole, content: message.content };
}

// Opt-in usage counts. The app sends an event name, interface language,
// platform and whole days since install: no ids, no text, nothing
// about what was read. Days since install is what makes retention measurable
// without identifying anyone.
const EVENT_NAMES = new Set([
  'app_open',
  'daily_session_done',
  'path_started',
  'card_shared',
  'reminder_enabled',
  'first_verse_read',
  'first_review_done',
  'support_opened',
  'support_started',
  'support_completed',
  'support_failed',
  'onboarding_completed',
  'chapter_read',
  'first_value',
  'depth_layer_opened',
  'word_study_opened',
  'beginner_lesson_completed',
  'analytics_opt_out',
]);

// Every name above is a `UsageEvent.wireName` in lib/core/usage_events.dart.
// `test/proxy_event_names_test.dart` reads this file and fails if the two lists
// drift apart, because a name missing here is refused with 400 and the count is
// lost without a trace.

const EVENT_STRING_PATTERN = /^[A-Za-z0-9_.-]*$/;

async function recordEvent(request, env) {
  const limiter = env.EVENT_LIMITER;
  if (!limiter || typeof limiter.limit !== 'function') {
    return missingBinding('EVENT_LIMITER');
  }
  if (!env.EVENTS || typeof env.EVENTS.writeDataPoint !== 'function') {
    return missingBinding('EVENTS');
  }

  const limited = await checkLimit(
    env,
    'EVENT_LIMITER',
    `event:${clientIp(request)}`,
  );
  if (limited.response) return limited.response;

  const read = await readTextCapped(request, MAX_EVENT_BYTES);
  if (read.tooLarge) return jsonError(413, 'request_too_large');
  if (read.invalid) return jsonError(400, 'invalid_body');

  let e;
  try {
    e = JSON.parse(read.text);
  } catch {
    return jsonError(400, 'invalid_json');
  }
  if (!isPlainObject(e)) return jsonError(400, 'invalid_request');
  for (const key of Object.keys(e)) {
    if (!EVENT_FIELDS.has(key)) {
      return jsonError(400, 'invalid_request', { field: key });
    }
  }
  if (typeof e.event !== 'string' || !EVENT_NAMES.has(e.event)) {
    return jsonError(400, 'unknown_event');
  }

  const language = eventString(e.language, 'language');
  const platform = eventString(e.platform, 'platform');
  if (language === null) {
    return jsonError(400, 'invalid_request', { field: 'language' });
  }
  if (platform === null) {
    return jsonError(400, 'invalid_request', { field: 'platform' });
  }
  if (typeof e.day !== 'number' || !Number.isFinite(e.day)) {
    return jsonError(400, 'invalid_request', { field: 'day' });
  }
  const day = Math.max(0, Math.min(Math.floor(e.day), 10000));

  try {
    env.EVENTS.writeDataPoint({
      indexes: [e.event],
      blobs: [e.event, language, platform],
      doubles: [day],
    });
  } catch {
    return jsonError(503, 'event_store_unavailable', { binding: 'EVENTS' });
  }
  return new Response(null, { status: 204 });
}

function eventString(value, field) {
  if (value === undefined) return '';
  if (typeof value !== 'string') return null;
  if (value.length > 32 || !EVENT_STRING_PATTERN.test(value)) return null;
  return value.slice(0, 16);
}
