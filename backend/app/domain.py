"""Règles métier pures (aucune dépendance web) : machine à états des dossiers."""
from __future__ import annotations

from enum import Enum


class Status(str, Enum):
    NEW = "new"
    IN_REVIEW = "in_review"
    AWAITING_STUDENT = "awaiting_student"
    RESOLVED = "resolved"
    CLOSED = "closed"


TRANSITIONS: dict[Status, set[Status]] = {
    Status.NEW: {Status.IN_REVIEW, Status.CLOSED},
    Status.IN_REVIEW: {Status.AWAITING_STUDENT, Status.RESOLVED, Status.CLOSED},
    Status.AWAITING_STUDENT: {Status.IN_REVIEW, Status.RESOLVED, Status.CLOSED},
    Status.RESOLVED: {Status.IN_REVIEW, Status.CLOSED},
    Status.CLOSED: set(),
}


def can_transition(current: Status, target: Status) -> bool:
    return target in TRANSITIONS[current]


def accepts_messages(status: Status) -> bool:
    return status is not Status.CLOSED
