import pytest

from app.domain import Status, accepts_messages, can_transition

ALLOWED = [("new", "in_review"), ("new", "closed"), ("in_review", "awaiting_student"),
           ("in_review", "resolved"), ("awaiting_student", "in_review"), ("resolved", "in_review"),
           ("resolved", "closed"), ("in_review", "closed")]


@pytest.mark.parametrize("a,b", ALLOWED)
def test_allowed_transitions(a, b):
    assert can_transition(Status(a), Status(b))


@pytest.mark.parametrize("a,b", [("new", "resolved"), ("new", "awaiting_student"),
                                 ("closed", "in_review"), ("closed", "new"), ("resolved", "new")])
def test_forbidden_transitions(a, b):
    assert not can_transition(Status(a), Status(b))


def test_closed_case_accepts_no_message():
    assert not accepts_messages(Status.CLOSED)
    assert accepts_messages(Status.NEW)
