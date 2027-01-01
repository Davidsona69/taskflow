// Session 16: one day of work, squeezed into 16 minutes: a quiet start, a busy morning, a peak, a quiet evening.
import http from "k6/http";

export const options = {
  summaryTrendStats: ["p(95)", "p(99)", "max"],
  scenarios: {
    day: {
      executor: "ramping-arrival-rate",
      startRate: 2,
      preAllocatedVUs: 100,
      maxVUs: 400,
      stages: [
        { target: 5, duration: "3m" },
        { target: 40, duration: "2m" },
        { target: 40, duration: "4m" },
        { target: 100, duration: "1m" },
        { target: 100, duration: "3m" },
        { target: 5, duration: "1m" },
        { target: 5, duration: "2m" },
      ],
    },
  },
};

export default function () {
  const headers = { "Content-Type": "application/json" };
  const choice = Math.random();
  if (choice < 0.7) return http.get(`${__ENV.URL}/tasks`);
  const task = http.post(`${__ENV.URL}/tasks`, JSON.stringify({ title: "a task" }), { headers });
  if (choice > 0.85 && task.status === 201) http.post(`${__ENV.URL}/tasks/${task.json().id}/complete`, null, { tags: { name: "complete" } });
}

export function handleSummary({ metrics }) {
  const time = metrics.http_req_duration.values;
  return { stdout: JSON.stringify({ total: metrics.http_reqs.values.count, failed: metrics.http_req_failed.values.passes, p95_ms: Math.round(time["p(95)"]), p99_ms: Math.round(time["p(99)"]) }) + "\n" };
}
