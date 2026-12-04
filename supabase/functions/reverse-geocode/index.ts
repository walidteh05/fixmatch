const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers':
    'authorization, apikey, x-client-info, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}

const AUTH_TIMEOUT_MS = 3000

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  })
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value)
}

type AuthVerificationResult =
  | { ok: true }
  | { ok: false; status: 401 | 403 }
  | { ok: false; status: 500; reason: 'timeout' | 'unavailable' }

type AuthVerificationDependencies = {
  supabaseUrl?: string
  supabaseKey?: string
  fetchImpl?: typeof fetch
  timeoutMs?: number
  setTimer?: (callback: () => void, milliseconds: number) => unknown
  clearTimer?: (timer: unknown) => void
}

export async function verifyAuthenticatedUser(
  request: Request,
  dependencies: AuthVerificationDependencies = {},
): Promise<AuthVerificationResult> {
  const authorization = request.headers.get('Authorization')
  const match = authorization?.match(/^Bearer\s+(\S+)$/i)
  if (!match) return { ok: false, status: 401 }

  const supabaseUrl = dependencies.supabaseUrl ?? Deno.env.get('SUPABASE_URL')
  const supabaseKey = dependencies.supabaseKey ??
    Deno.env.get('SUPABASE_ANON_KEY') ??
    Deno.env.get('SUPABASE_PUBLISHABLE_KEY')
  if (!supabaseUrl || !supabaseKey) {
    return { ok: false, status: 500, reason: 'unavailable' }
  }

  const authFetch = dependencies.fetchImpl ?? fetch
  const setTimer = dependencies.setTimer ?? ((callback, milliseconds) =>
    setTimeout(callback, milliseconds))
  const clearTimer = dependencies.clearTimer ?? ((timer) =>
    clearTimeout(timer as ReturnType<typeof setTimeout>))
  const controller = new AbortController()
  let timedOut = false
  const timeout = setTimer(() => {
    timedOut = true
    controller.abort()
  }, dependencies.timeoutMs ?? AUTH_TIMEOUT_MS)

  try {
    // Ask Supabase Auth to validate the access token and resolve its user.
    // Do not trust a user ID or decoded JWT claims supplied by the caller.
    const authResponse = await authFetch(
      `${supabaseUrl.replace(/\/+$/, '')}/auth/v1/user`,
      {
        headers: {
          apikey: supabaseKey,
          Authorization: `Bearer ${match[1]}`,
        },
        signal: controller.signal,
      },
    )

    if (authResponse.status === 401) return { ok: false, status: 401 }
    if (authResponse.status === 403) return { ok: false, status: 403 }
    if (!authResponse.ok) {
      return { ok: false, status: 500, reason: 'unavailable' }
    }

    const user: unknown = await authResponse.json()
    if (!isRecord(user) || typeof user.id !== 'string' || !user.id) {
      return { ok: false, status: 401 }
    }
    if (user.is_anonymous === true || user.role === 'anon') {
      return { ok: false, status: 403 }
    }

    return { ok: true }
  } catch {
    // Auth lookup failures are server-side failures, not invalid user tokens.
    return {
      ok: false,
      status: 500,
      reason: timedOut ? 'timeout' : 'unavailable',
    }
  } finally {
    clearTimer(timeout)
  }
}

function optionalString(
  properties: Record<string, unknown>,
  field: string,
): string | null | undefined {
  if (!(field in properties)) return undefined
  const value = properties[field]
  if (value === null || typeof value === 'string') return value
  return undefined
}

export function createGeoapifyResponse(payload: unknown): Response {
  if (!isRecord(payload) || !Array.isArray(payload.results)) {
    return jsonResponse({ error: 'Invalid address lookup response' }, 502)
  }

  if (payload.results.length === 0) return jsonResponse({ results: [] })
  const [firstResult] = payload.results
  if (!isRecord(firstResult)) {
    return jsonResponse({ error: 'Invalid address lookup response' }, 502)
  }

  const fields = [
    'address_line1',
    'postcode',
    'state',
    'country_code',
  ] as const
  const result: Record<string, string | null> = {}
  for (const field of fields) {
    const value = optionalString(firstResult, field)
    if (value === undefined && field in firstResult) {
      return jsonResponse({ error: 'Invalid address lookup response' }, 502)
    }
    if (
      field === 'country_code' &&
      value !== undefined &&
      value !== null &&
      !/^[a-z]{2}$/i.test(value)
    ) {
      return jsonResponse({ error: 'Invalid address lookup response' }, 502)
    }
    if (value !== undefined) {
      result[field] = field === 'country_code' && value !== null
        ? value.toLowerCase()
        : value
    }
  }

  return jsonResponse({ results: [result] })
}

async function handler(request: Request): Promise<Response> {
  if (request.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders })
  }
  if (request.method !== 'POST') {
    return jsonResponse({ error: 'Method not allowed' }, 405)
  }

  // verify_jwt=true is also enforced by the Supabase gateway. This explicit
  // Auth lookup rejects anonymous users and confirms the token maps to a user.
  const authentication = await verifyAuthenticatedUser(request)
  if (!authentication.ok) {
    if (authentication.status === 401) {
      return jsonResponse({ error: 'Authentication required' }, 401)
    }
    if (authentication.status === 403) {
      return jsonResponse({ error: 'Authenticated user required' }, 403)
    }
    return jsonResponse({ error: 'Authentication service unavailable' }, 500)
  }

  const geoapifyKey = Deno.env.get('GEOAPIFY_API_KEY')
  if (!geoapifyKey) {
    return jsonResponse({ error: 'Address lookup is not configured' }, 500)
  }

  let payload: unknown
  try {
    payload = await request.json()
  } catch {
    return jsonResponse({ error: 'Invalid JSON body' }, 400)
  }
  if (!isRecord(payload)) {
    return jsonResponse({ error: 'Coordinates are required' }, 400)
  }

  const { latitude, longitude } = payload
  if (
    typeof latitude !== 'number' ||
    !Number.isFinite(latitude) ||
    latitude < -90 ||
    latitude > 90 ||
    typeof longitude !== 'number' ||
    !Number.isFinite(longitude) ||
    longitude < -180 ||
    longitude > 180
  ) {
    return jsonResponse({ error: 'Valid coordinates are required' }, 400)
  }

  // The client should tell the user before this request that these coordinates
  // are sent to Geoapify to look up an address. Address saving remains optional.
  const geoapifyUrl = new URL('https://api.geoapify.com/v1/geocode/reverse')
  geoapifyUrl.searchParams.set('lat', String(latitude))
  geoapifyUrl.searchParams.set('lon', String(longitude))
  geoapifyUrl.searchParams.set('lang', 'th')
  geoapifyUrl.searchParams.set('format', 'json')
  geoapifyUrl.searchParams.set('limit', '1')
  geoapifyUrl.searchParams.set('apiKey', geoapifyKey)

  const controller = new AbortController()
  const timeout = setTimeout(() => controller.abort(), 7000)
  try {
    const response = await fetch(geoapifyUrl, { signal: controller.signal })
    if (!response.ok) {
      return jsonResponse({ error: 'Address lookup provider failed' }, 502)
    }

    let providerPayload: unknown
    try {
      providerPayload = await response.json()
    } catch {
      return jsonResponse({ error: 'Invalid address lookup response' }, 502)
    }
    // Return only validated fields used by Flutter; never echo upstream data.
    return createGeoapifyResponse(providerPayload)
  } catch {
    return jsonResponse({ error: 'Address lookup is temporarily unavailable' }, 502)
  } finally {
    clearTimeout(timeout)
  }
}

if (import.meta.main) Deno.serve(handler)
