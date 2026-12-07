import { check, sleep } from 'k6'
import http from 'k6/http'

const load = __ENV.PROFILE === 'portal'
const rawOrigin = __ENV.BASE_URL || 'http://127.0.0.1:3000'
if (!/^https?:\/\//.test(rawOrigin)) throw new Error('BASE_URL debe empezar por http:// o https://.')
const origin = rawOrigin.replace(/\/$/, '')

export const options = {
  scenarios: {
    portal: load
      ? {
        executor: 'ramping-vus', startVUs: 0,
        stages: [{ duration: '5m', target: 100 }, { duration: '30m', target: 100 }, { duration: '5m', target: 0 }],
      }
      : { executor: 'shared-iterations', vus: 1, iterations: 3 },
  },
  thresholds: { http_req_duration: ['p(95)<=2000'], http_req_failed: ['rate<0.01'], checks: ['rate==1'] },
}

export default function () {
  const home = http.get(origin + '/')
  check(home, { 'portal 200': (r) => r.status === 200 && r.body.includes('lang="es"') })
  const responses = http.batch([
    origin + '/api/v1/public/iglesia',
    origin + '/api/v1/public/eventos',
    origin + '/api/v1/public/recaudos',
  ])
  for (const response of responses) {
    check(response, { 'consulta 200 sin caché': (r) => r.status === 200 && r.headers['Cache-Control'] === 'no-store' })
  }
  if (load) sleep(1 + Math.random() * 2)
}
