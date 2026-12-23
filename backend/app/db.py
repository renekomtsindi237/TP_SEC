from __future__ import annotations

import uuid

from sqlalchemy import create_engine, inspect, text
from sqlalchemy.engine import Engine
from sqlalchemy.orm import DeclarativeBase, Session, sessionmaker
from sqlalchemy.pool import StaticPool


class Base(DeclarativeBase):
    pass


def make_engine(url: str) -> Engine:
    if url.startswith("sqlite"):
        kwargs: dict = {"connect_args": {"check_same_thread": False}}
        if url in ("sqlite://", "sqlite:///:memory:"):
            kwargs["poolclass"] = StaticPool
        return create_engine(url, **kwargs)
    return create_engine(url, pool_pre_ping=True)


def make_session_factory(engine: Engine) -> sessionmaker[Session]:
    return sessionmaker(bind=engine, autoflush=False, expire_on_commit=False)


def migrate(engine: Engine) -> None:
    """Migration légère et idempotente (pas d'Alembic) : colonne `cases.referent_pub` et registre des clés."""
    insp = inspect(engine)
    if "cases" not in insp.get_table_names():
        return
    cols = {c["name"] for c in insp.get_columns("cases")}
    with engine.begin() as cx:
        if "referent_pub" not in cols:
            cx.execute(text("ALTER TABLE cases ADD COLUMN referent_pub BLOB" if engine.dialect.name == "sqlite"
                            else "ALTER TABLE cases ADD COLUMN referent_pub BYTEA"))
        cx.execute(text("UPDATE cases SET referent_pub = (SELECT referent_pub FROM establishments e "
                        "WHERE e.id = cases.establishment_id) WHERE referent_pub IS NULL"))
        rows = cx.execute(text("SELECT id, referent_pub, created_at FROM establishments "
                               "WHERE referent_pub IS NOT NULL AND id NOT IN "
                               "(SELECT establishment_id FROM referent_keys)")).all()
        for eid, pub, created in rows:
            cx.execute(text("INSERT INTO referent_keys (id, establishment_id, pub, rank, created_at) "
                            "VALUES (:i, :e, :p, 1, :c)"),
                       {"i": str(uuid.uuid4()), "e": eid, "p": pub, "c": created})
