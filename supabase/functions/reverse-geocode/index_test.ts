import {
  createGeoapifyResponse,
  verifyAuthenticatedUser,
} from './index.ts'

function assertEquals<T>(actual: T, expected: T): void {
  if (JSON.stringify(actual) !== JSON.stringify(expected)) {
    throw new Error(`Expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`)
  }
}

async function assertResponse(
  payload: unknown,
  expectedStatus: number,
  expectedBody: unknown,
): Promise<void> {
  const response = createGeoapifyResponse(payload)
  assertEquals(response.status, expectedStatus)
  assertEquals(await response.json(), expectedBody)
}

Deno.test('returns 200 and an empty results array when no address is found', async () => {
  await assertResponse({ results: [] }, 200, { results: [] })
})

Deno.test('accepts missing and null optional fields', async () => {
  await assertResponse(
    { results: [{ address_line1: null, country_code: null }] },
    200,
    { results: [{ address_line1: null, country_code: null }] },
  )
})

Deno.test('rejects a non-object response', async () => {
  await assertResponse([], 502, { error: 'Invalid address lookup response' })
})

Deno.test('rejects results when it is not an array', async () => {
  await assertResponse(
    { results: {} },
    502,
    { error: 'Invalid address lookup response' },
  )
})

Deno.test('rejects a first result that is not an object', async () => {
  await assertResponse(
    { results: [null] },
    502,
    { error: 'Invalid address lookup response' },
  )
})

Deno.test('rejects an undefined first result instead of treating it as empty', async () => {
  await assertResponse(
    { results: [undefined] },
    502,
    { error: 'Invalid address lookup response' },
  )
})

Deno.test('rejects a used field with an invalid type', async () => {
  await assertResponse(
    { results: [{ postcode: 10110 }] },
    502,
    { error: 'Invalid address lookup response' },
  )
})

Deno.test('rejects malformed country codes', async () => {
  await assertResponse(
    { results: [{ country_code: 'tha' }] },
    502,
    { error: 'Invalid address lookup response' },
  )
})

Deno.test('normalizes country code and excludes unused provider fields', async () => {
  await assertResponse(
    {
      results: [{
        address_line1: 'Main Road',
        postcode: '10110',
        state: 'Bangkok',
        country_code: 'TH',
        district: 'Must not be returned',
        lat: 13.7,
      }],
      query: { lat: 13.7, lon: 100.6 },
    },
    200,
    {
      results: [{
        address_line1: 'Main Road',
        postcode: '10110',
        state: 'Bangkok',
        country_code: 'th',
      }],
    },
  )
})

function authenticatedRequest(token = 'valid-token'): Request {
  return new Request('https://function.example/reverse-geocode', {
    headers: { Authorization: `Bearer ${token}` },
  })
}

function authDependencies(
  fetchImpl: typeof fetch,
  overrides: {
    timeoutMs?: number
    setTimer?: (callback: () => void, milliseconds: number) => unknown
    clearTimer?: (timer: unknown) => void
  } = {},
) {
  return {
    supabaseUrl: 'https://supabase.example',
    supabaseKey: 'test-public-key',
    fetchImpl,
    ...overrides,
  }
}

Deno.test('accepts a valid token when Supabase Auth resolves a user', async () => {
  const result = await verifyAuthenticatedUser(
    authenticatedRequest(),
    authDependencies(async () =>
      new Response(JSON.stringify({ id: 'user-1' }), { status: 200 })
    ),
  )
  assertEquals(result, { ok: true })
})

Deno.test('rejects a missing token with 401 without calling Auth', async () => {
  let requestCount = 0
  const result = await verifyAuthenticatedUser(
    new Request('https://function.example/reverse-geocode'),
    authDependencies(async () => {
      requestCount++
      return new Response('{}')
    }),
  )
  assertEquals(result, { ok: false, status: 401 })
  assertEquals(requestCount, 0)
})

Deno.test('preserves 401 for a token rejected by Supabase Auth', async () => {
  const result = await verifyAuthenticatedUser(
    authenticatedRequest('invalid-token'),
    authDependencies(async () => new Response('{}', { status: 401 })),
  )
  assertEquals(result, { ok: false, status: 401 })
})

Deno.test('preserves 403 when Supabase Auth rejects access', async () => {
  const result = await verifyAuthenticatedUser(
    authenticatedRequest(),
    authDependencies(async () => new Response('{}', { status: 403 })),
  )
  assertEquals(result, { ok: false, status: 403 })
})

Deno.test('preserves 403 for an anonymous user', async () => {
  const result = await verifyAuthenticatedUser(
    authenticatedRequest(),
    authDependencies(async () =>
      new Response(JSON.stringify({ id: 'anonymous-user', is_anonymous: true }))
    ),
  )
  assertEquals(result, { ok: false, status: 403 })
})

Deno.test('reports an Auth request timeout as a generic server failure', async () => {
  const result = await verifyAuthenticatedUser(
    authenticatedRequest(),
    authDependencies((_input, init) =>
      new Promise<Response>((_resolve, reject) => {
        init?.signal?.addEventListener(
          'abort',
          () => reject(new DOMException('Aborted', 'AbortError')),
          { once: true },
        )
      }),
      { timeoutMs: 10 },
    ),
  )
  assertEquals(result, { ok: false, status: 500, reason: 'timeout' })
})

Deno.test('Auth timeout also covers reading the response body', async () => {
  const result = await verifyAuthenticatedUser(
    authenticatedRequest(),
    authDependencies((_input, init) => {
      const body = new ReadableStream<Uint8Array>({
        start(controller) {
          init?.signal?.addEventListener(
            'abort',
            () => controller.error(new DOMException('Aborted', 'AbortError')),
            { once: true },
          )
        },
      })
      return Promise.resolve(new Response(body, { status: 200 }))
    }, { timeoutMs: 10 }),
  )
  assertEquals(result, { ok: false, status: 500, reason: 'timeout' })
})

Deno.test('maps an Auth network error to a generic server failure', async () => {
  const result = await verifyAuthenticatedUser(
    authenticatedRequest(),
    authDependencies(async () => {
      throw new TypeError('network unavailable')
    }),
  )
  assertEquals(result, { ok: false, status: 500, reason: 'unavailable' })
})

Deno.test('clears the Auth timer after a successful response', async () => {
  let cleared = false
  let timeoutMilliseconds = 0
  const result = await verifyAuthenticatedUser(
    authenticatedRequest(),
    authDependencies(
      async () => new Response(JSON.stringify({ id: 'user-1' }), { status: 200 }),
      {
        setTimer: (_callback, milliseconds) => {
          timeoutMilliseconds = milliseconds
          return 'timer-handle'
        },
        clearTimer: (timer) => {
          cleared = timer === 'timer-handle'
        },
      },
    ),
  )
  assertEquals(result, { ok: true })
  assertEquals(timeoutMilliseconds, 3000)
  assertEquals(cleared, true)
})

Deno.test('clears the Auth timer after a network error', async () => {
  let cleared = false
  const result = await verifyAuthenticatedUser(
    authenticatedRequest(),
    authDependencies(
      async () => {
        throw new TypeError('network unavailable')
      },
      {
        setTimer: () => 'timer-handle',
        clearTimer: (timer) => {
          cleared = timer === 'timer-handle'
        },
      },
    ),
  )
  assertEquals(result, { ok: false, status: 500, reason: 'unavailable' })
  assertEquals(cleared, true)
})
