"""Small Muse Ember client with a running cost ledger.

Uses the Meta Model API's OpenAI-compatible chat completions endpoint.
Set MODEL_API_KEY (and optionally EMBER_BASE_URL, EMBER_MODEL,
EMBER_REASONING_EFFORT to override every call's effort, EMBER_JSON_MODE=0
to turn JSON mode off).

Verified on Nov 25, 2026 with probe_ember.py (about $0.002 of calls):
- Base https://api.meta.ai/v1, OpenAI-style chat completions, Bearer key.
  GET /models lists muse-ember-1.0. Errors are {"error": {"code", "message", ...}}.
- Ember reasons before answering. Reasoning tokens count against max_tokens and
  are billed as output (usage.completion_tokens includes them). Too small a
  max_tokens gives empty content with finish_reason "length".
- reasoning_effort: minimal | low | medium | high | xhigh | max ("none" is
  rejected). "minimal" cut a trivial reply from ~200 to ~30 output tokens.
- response_format {"type": "json_object"} is accepted.
- PDF file parts work ({"type": "file", "file": {"filename", "file_data":
  "data:application/pdf;base64,..."}}); a one-line PDF cost ~2,500 input tokens.
- Prompt caching works with prompt_cache_key: a repeated 2,271-token prompt
  reported 2,164 prompt_tokens_details.cached_tokens.
Still assumed: the list prices below and rate limits.
"""

from __future__ import annotations

import json
import os
import re
import threading
import time
from pathlib import Path

PRICE_INPUT = 0.10 / 1_000_000
PRICE_CACHED = 0.004 / 1_000_000
PRICE_OUTPUT = 0.50 / 1_000_000


class CostLedger:
    """Counts tokens across calls (thread-safe) and prices them at list rates."""

    def __init__(self, path: str | Path | None = None):
        self.lock = threading.Lock()
        self.calls = 0
        self.input = 0
        self.cached = 0
        self.output = 0
        self.path = Path(path) if path else None
        if self.path and self.path.exists():
            d = json.loads(self.path.read_text())
            self.calls, self.input = d.get("calls", 0), d.get("input_tokens", 0)
            self.cached, self.output = d.get("cached_tokens", 0), d.get("output_tokens", 0)

    def add(self, input_tokens: int, cached_tokens: int, output_tokens: int) -> None:
        with self.lock:
            self.calls += 1
            self.input += input_tokens
            self.cached += cached_tokens
            self.output += output_tokens

    @property
    def usd(self) -> float:
        uncached = max(self.input - self.cached, 0)
        return uncached * PRICE_INPUT + self.cached * PRICE_CACHED + self.output * PRICE_OUTPUT

    def to_dict(self) -> dict:
        return {
            "calls": self.calls,
            "input_tokens": self.input,
            "cached_tokens": self.cached,
            "output_tokens": self.output,
            "usd": round(self.usd, 6),
        }

    def save(self) -> None:
        if self.path:
            self.path.parent.mkdir(parents=True, exist_ok=True)
            self.path.write_text(json.dumps(self.to_dict(), indent=1))


def extract_json(text: str) -> dict:
    """Pull a JSON object out of a reply, allowing code fences or extra words."""
    t = (text or "").strip()
    t = re.sub(r"^```[a-zA-Z]*\s*", "", t)
    t = re.sub(r"```\s*$", "", t)
    try:
        v = json.loads(t)
        if isinstance(v, dict):
            return v
    except json.JSONDecodeError:
        pass
    start, end = t.find("{"), t.rfind("}")
    if start >= 0 and end > start:
        v = json.loads(t[start : end + 1])
        if isinstance(v, dict):
            return v
    raise ValueError("Ember did not return a JSON object")


class EmberClient:
    def __init__(self, api_key: str | None = None, ledger: CostLedger | None = None):
        from openai import OpenAI  # imported here so tests don't need the package

        # max_retries=0: the loop in _create is the only retry policy (no SDK retries on top).
        self.client = OpenAI(
            api_key=api_key or os.environ["MODEL_API_KEY"],
            base_url=os.environ.get("EMBER_BASE_URL", "https://api.meta.ai/v1"),
            max_retries=0,
            timeout=float(os.environ.get("EMBER_TIMEOUT", "120")),
        )
        self.model = os.environ.get("EMBER_MODEL", "muse-ember-1.0")
        self.effort_override = os.environ.get("EMBER_REASONING_EFFORT") or None
        self.json_mode = os.environ.get("EMBER_JSON_MODE", "1") != "0"
        self.ledger = ledger or CostLedger()

    @staticmethod
    def _transient(e: Exception) -> bool:
        """Rate limits, 5xx, timeouts and dropped connections are worth a retry; nothing else is."""
        status = getattr(e, "status_code", None)
        if status is not None:
            return status == 429 or status >= 500
        name = type(e).__name__
        return name in ("APIConnectionError", "APITimeoutError", "ConnectionError", "TimeoutError")

    def _create(self, kwargs: dict):
        last_err: Exception | None = None
        for attempt in range(4):
            try:
                return self.client.chat.completions.create(**kwargs)
            except Exception as e:
                if not self._transient(e):
                    raise RuntimeError(f"Ember refused the call: {e}") from e
                last_err = e
                time.sleep(2**attempt)
        raise RuntimeError(f"Ember call failed after retries: {last_err}")

    def json(self, system: str, user, max_tokens: int = 2000, effort: str = "low", cache_key: str | None = None) -> dict:
        """One call that must return a JSON object. [user] is text or a list of content parts.

        If Ember spends the whole budget reasoning (empty reply, finish_reason "length"),
        retry once with twice the room. Every attempt is recorded in the ledger.
        """
        kwargs: dict = {
            "model": self.model,
            "max_tokens": max_tokens,
            "reasoning_effort": self.effort_override or effort,
            "messages": [
                {"role": "system", "content": system},
                {"role": "user", "content": user},
            ],
        }
        if self.json_mode:
            kwargs["response_format"] = {"type": "json_object"}
        if cache_key:
            kwargs["prompt_cache_key"] = cache_key

        for attempt in range(2):
            resp = self._create(kwargs)
            u = getattr(resp, "usage", None)
            details = getattr(u, "prompt_tokens_details", None)
            self.ledger.add(
                getattr(u, "prompt_tokens", 0) or 0,
                getattr(details, "cached_tokens", 0) or 0,
                getattr(u, "completion_tokens", 0) or 0,
            )
            choice = resp.choices[0]
            content = choice.message.content or ""
            if content.strip() or getattr(choice, "finish_reason", "") != "length" or attempt == 1:
                return extract_json(content)
            kwargs["max_tokens"] = max_tokens * 2
        raise RuntimeError("unreachable")
