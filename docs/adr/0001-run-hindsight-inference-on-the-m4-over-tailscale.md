# ADR 0001 — Local inference over Tailscale

## Status

Accepted. The December 2026 revision replaces Mac Ollama generation with
Splash. The [runbook](../hindsight-local-models.md) covers activation and recovery.

## Context

Hosted extraction and embeddings were costly. With generation and embeddings
sharing the Mac, hybrid knowledge search timed out behind long generations.
Moving the same embedding weights to the T14 isolated search from that queue.

## Decision

Keep PostgreSQL 18, pgvector, RRF and the CPU embedding runner on the T14.
Keep the same 1,024-dimensional qwen3-embedding:0.6b vectors. Changing the
generation model requires no database migration.

Use the M4 for one generation at a time. IronClaw and Hindsight share
qwen4-unbound through authenticated Tailscale HTTPS. Set retain, reflect,
consolidation and mental-model routes explicitly to prevent inherited
provider settings from sending work elsewhere. Use low reasoning for retain
and consolidation so interactive work spends less time waiting.

## Consequences

An M4 outage interrupts generation. Neither client should fail over to
hosted inference. Existing pages remain searchable through the local runner.
Verify structured extraction after model changes and revisit concurrency if
queue latency or memory pressure becomes unacceptable.
