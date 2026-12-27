---
name: stub-vs-real
description: Decide how to use or review stubs, fakes, and offline modes when connecting application code to external services.
triggers: [stub, fake, mock, offline, fallback]
lane: either
---

# Stub versus real services

## Purpose

Let cloud agents test offline while ensuring production and default paths use real services or fail loudly.

## Steps

1. Trace how the default and production paths select the service implementation.
2. Enable a stub only through an explicit opt-in, such as `<APP>_OFFLINE_MODE=true` or `<SERVICE>_BACKEND=stub`, or inside the test environment.
3. Document the opt-in and make the active stub visible through a log or user-visible indicator.
4. When configuration is missing or a real service fails, raise an error or report the service as unavailable.
5. In the PR, say which checks used stubs and hand real-service verification to the operator.

## Done when

Default and production paths never silently return stubbed results, and tests can still enable stubs explicitly.

## No-gos

- Do not fall back to a stub after an error or when a service is unreachable.
- Do not treat a stubbed cloud run as proof that the real service works.

## Public-repo placeholders

Use `<llm-endpoint>`, `<node-hostname>`, and `<node-ip>` for service addresses.
