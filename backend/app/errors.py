"""Erreurs RFC 9457 (problem+json), messages génériques."""
from __future__ import annotations

import secrets

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from starlette.exceptions import HTTPException as StarletteHTTPException

GENERIC = {
    400: "Requête invalide",
    401: "Authentification requise",
    403: "Accès refusé",
    404: "Introuvable",
    405: "Méthode non autorisée",
    409: "Conflit",
    413: "Contenu trop volumineux",
    415: "Type de contenu non pris en charge",
    422: "Données invalides",
    429: "Trop de requêtes",
    503: "Service indisponible",
}


class ProblemError(Exception):
    def __init__(self, status: int, headers: dict[str, str] | None = None) -> None:
        self.status = status
        self.headers = headers or {}


def problem(status: int, request: Request, headers: dict[str, str] | None = None) -> JSONResponse:
    request_id = getattr(request.state, "request_id", secrets.token_hex(8))
    body = {"type": "about:blank", "title": GENERIC.get(status, "Erreur"), "status": status,
            "request_id": request_id}
    return JSONResponse(body, status_code=status, media_type="application/problem+json",
                        headers=headers or {})


def not_found() -> ProblemError:
    """Refus uniforme : même réponse que la ressource existe ou non (pas d'oracle)."""
    return ProblemError(404)


def install(app: FastAPI) -> None:
    @app.exception_handler(ProblemError)
    async def _problem(request: Request, exc: ProblemError):
        return problem(exc.status, request, exc.headers)

    @app.exception_handler(StarletteHTTPException)
    async def _http(request: Request, exc: StarletteHTTPException):
        return problem(exc.status_code, request)

    @app.exception_handler(RequestValidationError)
    async def _validation(request: Request, exc: RequestValidationError):
        return problem(422, request)  # jamais le détail du champ fautif

    @app.exception_handler(Exception)
    async def _unexpected(request: Request, exc: Exception):
        return problem(500, request)  # échec fermé, aucun détail
