#!/usr/bin/env python3
"""Run one of the upstream PROTEA scripts against a local OpenAI-compatible LLM server.

The upstream scripts post every request to a hard-coded endpoint (a university-hosted
server, or the OpenAI / xAI APIs for gpt-* / grok-* models). This wrapper leaves the
scripts untouched: it replaces ``requests.post`` with a version that sends the same JSON
body to ``$LLM_BASE_URL/chat/completions`` (default: a local Ollama server) and then runs
the script with ``runpy`` as ``__main__``.

Usage:
    python3 local_llm.py <script.py> [script args...]

Environment:
    LLM_BASE_URL   [http://127.0.0.1:11434/v1]  OpenAI-compatible base URL (must be local)
    LLM_SEED       [unset]  if set, added as "seed" to every request (reproducible sampling)
"""
import os
import runpy
import sys
from urllib.parse import urlparse

import requests

BASE_URL = os.environ.get("LLM_BASE_URL", "http://127.0.0.1:11434/v1").rstrip("/")
LOCAL_HOSTS = {"127.0.0.1", "localhost", "::1", "ollama"}
_original_post = requests.post


def _local_post(url, *args, **kwargs):
    """Send the request body to the local server instead of the hard-coded URL."""
    target = f"{BASE_URL}/chat/completions"
    body = kwargs.get("json")
    seed = os.environ.get("LLM_SEED")
    if seed and isinstance(body, dict):
        body = dict(body, seed=int(seed))
        kwargs["json"] = body
    kwargs["headers"] = {"Content-Type": "application/json"}
    kwargs.setdefault("timeout", float(os.environ.get("LLM_TIMEOUT", "600")))
    if url != target:
        print(f"[local_llm] redirect {urlparse(url).netloc} -> {target}", file=sys.stderr)
    return _original_post(target, *args, **kwargs)


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    host = urlparse(BASE_URL).hostname
    if host not in LOCAL_HOSTS and os.environ.get("LLM_ALLOW_REMOTE") != "1":
        sys.exit(f"[local_llm] refusing non-local LLM_BASE_URL {BASE_URL} (set LLM_ALLOW_REMOTE=1)")
    script = os.path.abspath(sys.argv[1])
    # The upstream scripts refuse to start without a key; a local server needs none.
    os.environ.setdefault("LOCAL_LLM_API_KEY", "local")
    requests.post = _local_post
    sys.path.insert(0, os.path.dirname(script))
    sys.argv = [script] + sys.argv[2:]
    runpy.run_path(script, run_name="__main__")


if __name__ == "__main__":
    main()
