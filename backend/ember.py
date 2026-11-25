"""Small Muse Ember client with a running cost ledger.

Uses the Meta Model API's OpenAI-compatible chat completions endpoint.
Set MODEL_API_KEY (and optionally EMBER_BASE_URL, EMBER_MODEL,
EMBER_REASONING_EFFORT, EMBER_JSON_MODE=1).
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

        self.client = OpenAI(
            api_key=api_key or os.environ["MODEL_API_KEY"],
            base_url=os.environ.get("EMBER_BASE_URL", "https://api.meta.ai/v1"),
        )
        self.model = os.environ.get("EMBER_MODEL", "muse-ember-1.0")
        self.reasoning_effort = os.environ.get("EMBER_REASONING_EFFORT") or None
        self.json_mode = os.environ.get("EMBER_JSON_MODE") == "1"
        self.ledger = ledger or CostLedger()

    def json(self, system: str, user: str, max_tokens: int = 2000) -> dict:
        kwargs: dict = {
            "model": self.model,
            "max_tokens": max_tokens,
            "messages": [
                {"role": "system", "content": system},
                {"role": "user", "content": user},
            ],
        }
        if self.reasoning_effort:
            kwargs["reasoning_effort"] = self.reasoning_effort
        if self.json_mode:
            kwargs["response_format"] = {"type": "json_object"}

        last_err: Exception | None = None
        for attempt in range(4):
            try:
                resp = self.client.chat.completions.create(**kwargs)
                break
            except Exception as e:  # rate limits, timeouts, 5xx
                last_err = e
                time.sleep(2**attempt)
        else:
            raise RuntimeError(f"Ember call failed: {last_err}")

        u = getattr(resp, "usage", None)
        details = getattr(u, "prompt_tokens_details", None)
        self.ledger.add(
            getattr(u, "prompt_tokens", 0) or 0,
            getattr(details, "cached_tokens", 0) or 0,
            getattr(u, "completion_tokens", 0) or 0,
        )
        content = resp.choices[0].message.content or ""
        return extract_json(content)
