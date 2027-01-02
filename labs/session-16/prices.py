"""Looks up what AWS asks in Ireland, in its public price lists, so the cost report has no guessed numbers."""

import json
import sys
import urllib.request

LISTS = "https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/{}/current/eu-west-1/index.json"
LINUX = {
    "operatingSystem": "Linux",
    "tenancy": "Shared",
    "preInstalledSw": "NA",
    "capacitystatus": "Used",
}
WANTED = {
    "AmazonEC2": [
        ("t3.medium, a small node", {"instanceType": "t3.medium", **LINUX}),
        ("m6i.large, a normal node", {"instanceType": "m6i.large", **LINUX}),
        ("NAT gateway", {"usagetype": "EU-NatGateway-Hours"}),
        ("gp3 disk, 1 GB for a month", {"usagetype": "EU-EBS:VolumeUsage.gp3"}),
        (
            "traffic between zones, 1 GB",
            {"usagetype": "EU-DataTransfer-Regional-Bytes"},
        ),
    ],
    "AmazonEKS": [
        ("Kubernetes control plane", {"usagetype": "EU-AmazonEKS-Hours:perCluster"})
    ],
    "AmazonRDS": [
        (
            "PostgreSQL db.t4g.medium, one zone",
            {
                "instanceType": "db.t4g.medium",
                "databaseEngine": "PostgreSQL",
                "deploymentOption": "Single-AZ",
            },
        ),
        (
            "PostgreSQL db.t4g.medium, two zones",
            {
                "instanceType": "db.t4g.medium",
                "databaseEngine": "PostgreSQL",
                "deploymentOption": "Multi-AZ",
            },
        ),
    ],
    "AmazonElastiCache": [
        (
            "Redis cache.t4g.small",
            {
                "instanceType": "cache.t4g.small",
                "cacheEngine": "Redis",
                "usagetype": "EU-NodeUsage:cache.t4g.small",
            },
        )
    ],
    "AWSELB": [
        (
            "network load balancer",
            {"usagetype": "EU-LoadBalancerUsage", "operation": "LoadBalancing:Network"},
        )
    ],
    "AmazonCloudWatch": [
        ("CloudWatch logs, 1 GB taken in", {"usagetype": "EU-DataProcessing-Bytes"}),
        (
            "CloudWatch logs, 1 GB kept for a month",
            {"usagetype": "EU-TimedStorage-ByteHrs"},
        ),
    ],
    "AmazonPrometheus": [
        (
            "managed Prometheus, samples taken in",
            {"usagetype": "EU-AMP:MetricSampleCount"},
        )
    ],
}

print("| What | US dollars | Unit | From |\n|---|---|---|---|")
for service, items in WANTED.items():
    try:
        with urllib.request.urlopen(LISTS.format(service), timeout=300) as answer:
            prices = json.load(answer)
    except OSError as error:
        print(f"| {service} | not found: {error} | | |")
        continue
    for name, attributes in items:
        found = set()
        for sku, product in prices["products"].items():
            has = product["attributes"]
            if all(has.get(key) == value for key, value in attributes.items()):
                for term in prices["terms"]["OnDemand"].get(sku, {}).values():
                    for part in term["priceDimensions"].values():
                        found.add(
                            (
                                float(part["pricePerUnit"].get("USD", 0)),
                                part["unit"],
                                part["beginRange"],
                            )
                        )
        for usd, unit, start in sorted(found, key=lambda f: float(f[2])) or [
            (None, "not found", "")
        ]:
            print(
                f"| {name}{'' if start in ('0', '') else f', from {start}'} | {usd} | {unit} | {prices['publicationDate'][:10]} |"
            )
    sys.stdout.flush()
