// Completes task 1, 2, 3, ... at a steady rate, so every request has a different id in its address.
import http from "k6/http";
import exec from "k6/execution";

export const options = {
  scenarios: {
    steady: {
      executor: "constant-arrival-rate",
      rate: Number(__ENV.RATE || 100),
      duration: __ENV.DURATION || "60s",
      preAllocatedVUs: 50,
      maxVUs: 200,
    },
  },
};

export default function () {
  http.post(`${__ENV.URL}/tasks/${exec.scenario.iterationInTest + 1}/complete`);
}

export function handleSummary({ metrics }) {
  return { stdout: JSON.stringify({ total: metrics.http_reqs.values.count, failed: metrics.http_req_failed.values.passes }) + "\n" };
}
