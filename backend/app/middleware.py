"""Middleware ASGI : identifiant de requête, plafond de taille de corps, en-têtes de sécurité."""
from __future__ import annotations

import json
import secrets

from .config import Settings
from .errors import GENERIC, ProblemError

SECURITY_HEADERS = [
    (b"strict-transport-security", b"max-age=63072000; includeSubDomains"),
    (b"x-content-type-options", b"nosniff"),
    (b"cache-control", b"no-store"),
    (b"referrer-policy", b"no-referrer"),
    (b"cross-origin-resource-policy", b"same-origin"),
    (b"content-security-policy", b"default-src 'none'; frame-ancestors 'none'"),
    (b"permissions-policy", b"camera=(), microphone=(), geolocation=()"),
]


class SecurityMiddleware:
    def __init__(self, app, settings: Settings) -> None:
        self.app = app
        self.settings = settings

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http":
            return await self.app(scope, receive, send)

        request_id = secrets.token_hex(8)
        scope.setdefault("state", {})["request_id"] = request_id
        headers = dict(scope["headers"])
        ctype = headers.get(b"content-type", b"").split(b";")[0].strip()
        limit = self.settings.max_blob_bytes if ctype == b"application/octet-stream" \
            else self.settings.max_json_bytes

        async def send_wrapper(message):
            if message["type"] == "http.response.start":
                kept = [(k, v) for k, v in message.get("headers", [])
                        if k.lower() not in (b"server", b"x-powered-by")
                        and k.lower() not in {h for h, _ in SECURITY_HEADERS}]
                kept += SECURITY_HEADERS + [(b"x-request-id", request_id.encode())]
                message = {**message, "headers": kept}
            await send(message)

        declared = headers.get(b"content-length", b"")
        if declared.isdigit() and int(declared) > limit:
            body = json.dumps({"type": "about:blank", "title": GENERIC[413], "status": 413,
                               "request_id": request_id}).encode()
            await send_wrapper({"type": "http.response.start", "status": 413, "headers": [
                (b"content-type", b"application/problem+json"),
                (b"content-length", str(len(body)).encode())]})
            await send_wrapper({"type": "http.response.body", "body": body})
            return

        received = 0

        async def receive_wrapper():
            nonlocal received
            message = await receive()
            if message["type"] == "http.request":
                received += len(message.get("body", b""))
                if received > limit:
                    raise ProblemError(413)  # corps en flux sans Content-Length honnête
            return message

        await self.app(scope, receive_wrapper, send_wrapper)
