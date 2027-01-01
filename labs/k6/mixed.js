// Session 11: people who list tasks and add new ones. One line of JSON at the end.
import http from "k6/http";
import { sleep } from "k6";

export const options = {
  stages: [
    { duration: "30s", target: 40 },
    { duration: __ENV.DURATION || "120s", target: 40 },
    { duration: "10s", target: 0 },
  ],
};

export default function () {
  http.get(`${__ENV.URL}/tasks`);
  http.post(`${__ENV.URL}/tasks`, JSON.stringify({ title: "load" }), {
    headers: { "Content-Type": "application/json" },
  });
  sleep(0.3);
}

export function handleSummary({ metrics }) {
  return { stdout: JSON.stringify({ total: metrics.http_reqs.values.count, failed: metrics.http_req_failed.values.passes, p95_ms: Math.round(metrics.http_req_duration.values["p(95)"]) }) + "\n" };
}
