# ADR 0001: Start from taskflow-template

- **Status:** accepted
- **Date:** the day you started

## Context

A new service needs checks, an image, health checks, alerts and a way to be released. Building all of that again takes
weeks and gives every team a different result.

## Decision

We start from the template and change only what our service needs.

## Consequences

Good: a working release on the first day, and colleagues who know where everything is.

Bad: improvements in the template don't reach us by themselves. Somebody has to look at it a few times a year.
