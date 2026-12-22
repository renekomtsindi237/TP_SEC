"""Horloge unique, remplaçable dans les tests."""
from __future__ import annotations

from datetime import datetime, timedelta, timezone


def now() -> datetime:
    """UTC naïf (stockage uniforme)."""
    return datetime.now(timezone.utc).replace(tzinfo=None)


def round_to_hour(moment: datetime) -> datetime:
    """Métadonnées minimales : on ne stocke jamais l'heure exacte (ADR-011)."""
    return moment.replace(minute=0, second=0, microsecond=0)


def after(seconds: int) -> datetime:
    return now() + timedelta(seconds=seconds)
