// A steady stream of requests. It prints one line of JSON at the end.
// Settings: URL, RATE (requests a second), DURATION (such as 60s), REUSE=no for a new connection each time,
// HOST to ask for another hostname than the one in the URL.
import http from "k6/http";
import { Counter } from "k6/metrics";

const codes = {};
for (const code of [0, 200, 429, 500, 502, 503, 504]) codes[code] = new Counter(`code_${code}`);

export const options = {
  noConnectionReuse: __ENV.REUSE === "no",
  insecureSkipTLSVerify: true, // the labs sign their own certificates
  scenarios: {
    steady: {
      executor: "constant-arrival-rate",
      rate: Number(__ENV.RATE || 50),
      duration: __ENV.DURATION || "60s",
      preAllocatedVUs: 50,
      maxVUs: 300,
    },
  },
};

export default function () {
  const headers = __ENV.HOST ? { Host: __ENV.HOST } : {};
  const response = http.get(__ENV.URL, { timeout: "10s", headers });
  if (codes[response.status]) codes[response.status].add(1);
}

export function handleSummary({ metrics }) {
  const seen = {};
  for (const code in codes) {
    const metric = metrics[`code_${code}`];
    if (metric) seen[code] = metric.values.count;
  }
  const total = metrics.http_reqs.values.count;
  return {
    stdout: JSON.stringify({
      total,
      not_200: total - (seen[200] || 0),
      codes: seen,
      p95_ms: Math.round(metrics.http_req_duration.values["p(95)"]),
    }) + "\n",
  };
}
