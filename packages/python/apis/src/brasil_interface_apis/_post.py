# Copyright 2023-2026 Pietro Bondioli
"""POST JSON helper with no retry (C-NET-3)."""

from brasil_interface_apis.errors import ApiErrorKind, BrasilInterfaceApiError
from brasil_interface_apis.http import (
    NOT_FOUND_STATUS,
    RATE_LIMIT_STATUS,
    SUCCESS,
    Client,
    Reply,
    send_request,
)


def post(client: Client, path: str, body: str) -> Reply:
    """POST JSON with no retry (C-NET-3). Gives a 2xx or 404 reply, and raises for anything else."""
    reply = send_request(client, path, "POST", body.encode("utf-8"))
    if reply.status in SUCCESS or reply.status == NOT_FOUND_STATUS:
        return reply
    if reply.status == RATE_LIMIT_STATUS:
        msg = f"{client.fn}: HTTP 429"
        raise BrasilInterfaceApiError(
            ApiErrorKind.RATE_LIMITED,
            client.fn,
            msg,
            rule="C-ERR-2",
            retry_after=reply.retry_after,
        )
    raise BrasilInterfaceApiError(
        ApiErrorKind.UPSTREAM,
        client.fn,
        f"{client.fn}: HTTP {reply.status}",
        rule="C-ERR-2",
    )
