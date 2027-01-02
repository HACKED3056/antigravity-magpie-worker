"""Model tier routing (stdlib only).

Tiers: deep / standard / fast.  A job may request a concrete model, a tier
name, or nothing at all (fall back to the stored ``standard`` binding or the
caller supplied default model).
"""

from __future__ import annotations

import json
import re
import threading
from pathlib import Path
from typing import Any

TIER_IDS = ("deep", "standard", "fast")

DEFAULT_TIERS = {
    "deep": "auto/deepseek-v4-pro",
    "standard": "opencode-go/deepseek-v4-pro",
    "fast": "group/deepseek-v4.1-flash-1214",
}

_ALIASES = {"cheap": "fast"}
_HEURISTICS = {"deep": r"pro|max|reason|thinking|opus|sonnet", "fast": r"flash|mini|fast|lite|small"}
_DEFAULTS = {"tiers": dict(DEFAULT_TIERS), "max_concurrent": 2, "default_backend": "builtin"}
VALID_BACKENDS = ("builtin", "opencode")


def normalize_tier(raw: str | None) -> str | None:
    """Trim + lowercase a tier name; map ``cheap`` -> ``fast``; invalid -> None."""
    if raw is None or not isinstance(raw, str):
        return None
    value = raw.strip().lower()
    if not value:
        return None
    value = _ALIASES.get(value, value)
    return value if value in TIER_IDS else None


class TierStore:
    """Thread-safe reader/writer for ``<jobs_dir>/tiers.json``."""

    def __init__(self, jobs_dir: Path) -> None:
        self.jobs_dir = Path(jobs_dir)
        self.path = self.jobs_dir / "tiers.json"
        self._lock = threading.RLock()
        self.load()  # materialise the file with defaults when missing

    def load(self) -> dict:
        with self._lock:
            data: Any = None
            if self.path.is_file():
                try:
                    data = json.loads(self.path.read_text(encoding="utf-8"))
                except (OSError, ValueError):
                    data = None
            if not isinstance(data, dict):
                data = json.loads(json.dumps(_DEFAULTS))
                self._write(data)
                return data
            tiers = data.get("tiers")
            tiers = dict(DEFAULT_TIERS) if not isinstance(tiers, dict) else tiers
            data["tiers"] = {k: str(tiers.get(k, DEFAULT_TIERS[k]) or "") for k in TIER_IDS}
            try:
                conc = int(data.get("max_concurrent", 2))
            except (TypeError, ValueError):
                conc = 2
            data["max_concurrent"] = max(1, min(10, conc))
            backend = str(data.get("default_backend") or "builtin").strip().lower()
            data["default_backend"] = backend if backend in VALID_BACKENDS else "builtin"
            return data

    def save(
        self,
        tiers: dict[str, str] | None = None,
        max_concurrent: int | None = None,
        default_backend: str | None = None,
    ) -> dict:
        with self._lock:
            data = self.load()
            if isinstance(tiers, dict):
                merged = dict(data["tiers"])
                for key, value in tiers.items():
                    name = str(key).strip().lower()
                    if name in TIER_IDS:
                        merged[name] = str(value or "").strip()
                data["tiers"] = merged
            if max_concurrent is not None:
                try:
                    data["max_concurrent"] = max(1, min(10, int(max_concurrent)))
                except (TypeError, ValueError):
                    pass
            if default_backend is not None:
                b = str(default_backend).strip().lower()
                if b in VALID_BACKENDS:
                    data["default_backend"] = b
            self._write(data)
            return data

    def _write(self, data: dict) -> None:
        self.jobs_dir.mkdir(parents=True, exist_ok=True)
        tmp = self.path.with_suffix(".json.tmp")
        tmp.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        tmp.replace(self.path)


def _tokens(value: str) -> set[str]:
    return {t for t in re.split(r"[^a-z0-9]+", value.lower()) if t}


def _fuzzy(query: str, available: list[str]) -> list[str]:
    low, q_tokens = query.lower(), _tokens(query)
    return [m for m in available if low in m.lower() or (_tokens(m) & q_tokens)]


def _heuristic_pick(tier: str, available: list[str]) -> str | None:
    if not available:
        return None
    if tier == "deep":
        return next((m for m in available if re.search(_HEURISTICS["deep"], m, re.I)), None)
    if tier == "fast":
        return next((m for m in available if re.search(_HEURISTICS["fast"], m, re.I)), None)
    # standard: prefer anything that is not a fast-style model
    return next((m for m in available if not re.search(_HEURISTICS["fast"], m, re.I)), available[0])


def resolve_route(
    requested_model: str | None,
    requested_tier: str | None,
    tier_store: TierStore,
    available_models: list[str] | None,
    aliases: dict[str, str] | None,
    default_model: str | None,
) -> tuple[str, str | None]:
    """Return ``(model, resolved_tier)``; raise ``ValueError`` on bad input."""
    available = [str(m) for m in (available_models or []) if str(m).strip()]
    alias_map = {str(k).strip().lower(): str(v).strip() for k, v in (aliases or {}).items()}
    store = tier_store if tier_store is not None else TierStore(Path("."))

    # 1) explicit model wins over everything
    if requested_model is not None and str(requested_model).strip():
        raw = str(requested_model).strip()
        if raw.lower() in alias_map:
            return alias_map[raw.lower()], None
        exact = [m for m in available if m.lower() == raw.lower()]
        if exact:
            return exact[0], None
        hits = _fuzzy(raw, available)
        if len(hits) > 1:
            raise ValueError(f"ambiguous-model: '{raw}' matches {len(hits)}: {', '.join(hits[:20])}")
        if len(hits) == 1:
            return hits[0], None
        if not available:
            return raw, None
        raise ValueError(f"not-in-whitelist: model '{raw}' not in available_models")

    # 2) explicit tier
    if requested_tier is not None and str(requested_tier).strip():
        tier = normalize_tier(str(requested_tier))
        if tier is None:
            raise ValueError(f"invalid-tier: '{requested_tier}' (expected one of {', '.join(TIER_IDS)})")
        bound = str((store.load().get("tiers") or {}).get(tier) or "").strip()
        if bound:
            if available and bound not in available:
                raise ValueError(
                    f"not-in-whitelist: tier '{tier}' bound to '{bound}' which is not in available_models"
                )
            return bound, tier
        picked = _heuristic_pick(tier, available)
        if picked is None:
            raise ValueError(f"no-match: no available model for tier '{tier}'")
        return picked, tier

    # 3) nothing requested: stored standard binding, else caller default
    standard = str((store.load().get("tiers") or {}).get("standard") or "").strip()
    if standard:
        return standard, None
    if default_model is not None and str(default_model).strip():
        return str(default_model).strip(), None
    raise ValueError("no-match: no tier binding, no default_model")
