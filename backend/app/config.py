"""Configuration. Aucun secret par défaut : le démarrage échoue si un secret manque (échec fermé)."""
from __future__ import annotations

import os
from dataclasses import dataclass


class ConfigError(RuntimeError):
    pass


@dataclass(frozen=True)
class Settings:
    database_url: str
    blob_dir: str
    referent_jwt_secret: str
    admin_jwt_secret: str
    server_secret: str  # PoW, sel IP, poivre des codes d'établissement
    pow_bits: int = 16
    access_ttl_s: int = 600
    mfa_ttl_s: int = 300
    refresh_ttl_s: int = 12 * 3600  # durée absolue de session
    max_json_bytes: int = 64 * 1024
    max_blob_bytes: int = 25 * 1024 * 1024
    case_quota_bytes: int = 100 * 1024 * 1024
    max_envelopes_per_case: int = 2000
    cases_per_hour_per_ip: int = 3
    bundle_per_min_per_ip: int = 20
    search_per_min_per_ip: int = 30
    case_auth_per_min: int = 30
    staff_login_per_min_per_ip: int = 20
    enable_docs: bool = False
    issuer: str = "sentinelle"

    def __post_init__(self) -> None:
        for name in ("referent_jwt_secret", "admin_jwt_secret", "server_secret"):
            if len(getattr(self, name)) < 32:
                raise ConfigError(f"{name} doit contenir au moins 32 caractères")
        if self.referent_jwt_secret == self.admin_jwt_secret:
            raise ConfigError("les clés des surfaces référent et admin doivent être distinctes")

    @classmethod
    def from_env(cls) -> "Settings":
        def need(name: str) -> str:
            value = os.environ.get(name, "")
            if not value:
                raise ConfigError(f"variable d'environnement manquante : {name}")
            return value

        return cls(
            database_url=os.environ.get("SENTINELLE_DATABASE_URL", "sqlite:///./sentinelle.db"),
            blob_dir=os.environ.get("SENTINELLE_BLOB_DIR", "./blobs"),
            referent_jwt_secret=need("SENTINELLE_REFERENT_JWT_SECRET"),
            admin_jwt_secret=need("SENTINELLE_ADMIN_JWT_SECRET"),
            server_secret=need("SENTINELLE_SERVER_SECRET"),
            pow_bits=int(os.environ.get("SENTINELLE_POW_BITS", "16")),
            cases_per_hour_per_ip=int(os.environ.get("SENTINELLE_CASES_PER_HOUR", "3")),
            enable_docs=os.environ.get("SENTINELLE_ENABLE_DOCS", "0") == "1",
        )
