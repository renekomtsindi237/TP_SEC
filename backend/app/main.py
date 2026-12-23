from __future__ import annotations

from fastapi import FastAPI
from sqlalchemy.engine import Engine

from . import errors
from .config import Settings
from .db import Base, make_engine, make_session_factory, migrate
from .middleware import SecurityMiddleware
from .ratelimit import RateLimiter
from .routers import admin, public, referent
from .services import ensure_blob_dir
from . import models  # noqa: F401  (enregistre les tables)


def create_app(settings: Settings | None = None, engine: Engine | None = None) -> FastAPI:
    settings = settings or Settings.from_env()
    engine = engine or make_engine(settings.database_url)
    Base.metadata.create_all(engine)
    migrate(engine)
    ensure_blob_dir(settings)

    app = FastAPI(title="Sentinelle API", version="1.0.0",
                  docs_url="/docs" if settings.enable_docs else None,
                  redoc_url=None, openapi_url="/openapi.json" if settings.enable_docs else None)
    app.state.settings = settings
    app.state.session_factory = make_session_factory(engine)
    app.state.limiter = RateLimiter()
    app.state.pow_used = {}
    errors.install(app)
    app.include_router(public.router)
    app.include_router(referent.router)
    app.include_router(admin.router)

    @app.get("/healthz", include_in_schema=False)
    def healthz():
        return {"status": "ok"}

    app.add_middleware(SecurityMiddleware, settings=settings)
    return app
