#!/usr/bin/env python3
"""Resolve a sibling Alis checkout for optional native test fixtures only."""
import os
from pathlib import Path


def resolve_host_root(integration_root, environ=None, *, required=True):
    """Resolve the sibling or explicitly pinned Alis host checkout."""
    if environ is None:
        environ = os.environ
    explicit = environ.get("ALIS_ROOT")
    if explicit:
        candidate = Path(explicit).expanduser().resolve()
        if not (candidate / "scripts/native_test_session.py").is_file():
            if not required:
                return None
            raise SystemExit("Invalid explicit Alis host checkout: native_test_session.py missing")
        return candidate
    candidate = (Path(integration_root).resolve().parent / "Alis").resolve()
    if (candidate / "scripts/native_test_session.py").is_file():
        return candidate
    if not required:
        return None
    raise SystemExit(
        "Alis host checkout missing: use a sibling Alis clone or set ALIS_ROOT"
    )
