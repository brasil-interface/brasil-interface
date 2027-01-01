# Copyright 2023-2026 Pietro Bondioli
"""Requests with no retry (C-NET-3): a JSON POST, and one whose reply is a secret."""

import ssl

from brasil_interface_apis.errors import ApiErrorKind, BrasilInterfaceApiError
from brasil_interface_apis.http import (
    MAX_BODY,
    NOT_FOUND_STATUS,
    SUCCESS,
    Client,
    Reply,
    send,
)


def post(client: Client, path: str, body: str) -> Reply:
    """POST JSON with no retry (C-NET-3). Gives a 2xx or 404 reply, and raises for anything else."""
    reply = send(client, path, body, {"content-type": "application/json"})
    if reply.status in SUCCESS or reply.status == NOT_FOUND_STATUS:
        return reply
    raise BrasilInterfaceApiError(
        ApiErrorKind.UPSTREAM,
        client.fn,
        f"{client.fn}: HTTP {reply.status}",
        rule="C-ERR-2",
    )


def send_secret(
    client: Client,
    path: str,
    body: str | None = None,
    headers: dict[str, str] | None = None,
    max_body: int = MAX_BODY,
    tls: ssl.SSLContext | None = None,
) -> Reply:
    """Send one request, whose error has no cause.

    What it came from can hold part of the reply: a token (govbr.R8) or an invoice
    (receivedInvoice.R10).
    """
    try:
        return send(client, path, body, headers, max_body, tls)
    except BrasilInterfaceApiError as error:
        failure = error
    failure.__cause__ = failure.__context__ = None
    raise failure
