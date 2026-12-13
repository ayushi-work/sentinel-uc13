import http from 'k6/http';
import exec from 'k6/execution';
export const options = {scenarios: {demo: {executor: 'constant-arrival-rate', rate: 10, timeUnit: '1s', duration: __ENV.DURATION || '20m', preAllocatedVUs: 20, maxVUs: 50}}, thresholds: __ENV.STABLE === 'true' ? {http_req_failed: ['rate<0.01'], dropped_iterations: ['count==0']} : {}};
export default function () {
  const base = __ENV.BASE_URL || 'http://127.0.0.1:8080';
  for (const route of ['users', 'products', 'orders']) {
    const r = http.get(`${base}/${route}`, {tags: {route}, timeout: '5s'});
    if (exec.scenario.iterationInTest % 10 === 0) console.log(JSON.stringify({time: new Date().toISOString(), route, status: r.status, version: r.headers['X-Sentinel-Version']}));
  }
}
