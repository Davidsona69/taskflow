"""Takes pictures of Grafana. Usage: screenshots.py <folder> <trace id>"""

import json
import sys
from urllib.parse import quote

from playwright.sync_api import sync_playwright

folder, trace_id = sys.argv[1:]
GRAFANA = "http://localhost:3000"


def explore(source: str, query: dict) -> str:
    panes = {
        "a": {
            "datasource": source,
            "queries": [
                {"refId": "A", "datasource": {"type": source, "uid": source}, **query}
            ],
            "range": {"from": "now-1h", "to": "now"},
        }
    }
    return f"{GRAFANA}/explore?schemaVersion=1&orgId=1&panes={quote(json.dumps(panes))}"


pages = {
    "dashboard-slo": f"{GRAFANA}/d/taskflow-slo?kiosk",
    "dashboard-red": f"{GRAFANA}/d/taskflow-red?kiosk",
    "dashboard-use": f"{GRAFANA}/d/nodes-use?kiosk",
    "slow-trace": explore("tempo", {"queryType": "traceql", "query": trace_id}),
    "logs-of-that-trace": explore(
        "loki", {"expr": f'{{namespace="default"}} | json | trace_id="{trace_id}"'}
    ),
}
with sync_playwright() as playwright:
    browser = playwright.chromium.launch(channel="chrome")
    page = browser.new_page(viewport={"width": 1600, "height": 1000})
    for name, url in pages.items():
        page.goto(url)
        page.wait_for_timeout(
            9000
        )  # panels load one after another and never report that they are done
        page.screenshot(path=f"{folder}/{name}.png")
        print("saved", name)
