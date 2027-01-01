// Adds a task, reads the list back, and checks that the new task is in it with the right title.
// "lost" counts tasks that were accepted but came back wrong or not at all. One line of JSON at the end.
import http from "k6/http";
import { Counter } from "k6/metrics";

const created = new Counter("created");
const failed = new Counter("failed");
const lost = new Counter("lost");

export const options = {
  noConnectionReuse: true,
  summaryTrendStats: ["p(95)", "p(99)", "max"],
  scenarios: {
    steady: {
      executor: "constant-arrival-rate",
      rate: Number(__ENV.RATE || 20),
      duration: __ENV.DURATION || "60s",
      preAllocatedVUs: 50,
      maxVUs: 300,
      gracefulStop: "15s",
    },
  },
};

export default function () {
  const title = `task ${__VU}-${__ITER}`;
  const write = http.post(`${__ENV.URL}/tasks`, JSON.stringify({ title }), {
    headers: { "Content-Type": "application/json" },
    timeout: "15s",
  });
  if (write.status !== 201) return failed.add(1);
  created.add(1);
  const { id } = write.json();
  const read = http.get(`${__ENV.URL}/tasks?limit=1&before=${id + 1}`, { timeout: "15s" });
  if (read.status !== 200) return failed.add(1);
  const [task] = read.json();
  if (!task || task.id !== id || task.title !== title) lost.add(1);
}

export function handleSummary({ metrics }) {
  const count = (name) => (metrics[name] ? metrics[name].values.count : 0);
  const time = metrics.http_req_duration.values;
  return {
    stdout: JSON.stringify({
      created: count("created"),
      failed: count("failed"),
      lost: count("lost"),
      p95_ms: Math.round(time["p(95)"]),
      p99_ms: Math.round(time["p(99)"]),
      max_ms: Math.round(time.max),
    }) + "\n",
  };
}
