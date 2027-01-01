# Copyright 2023-2026 Pietro Bondioli
"""POST JSON helper with no retry (C-NET-3)."""

from brasil_interface_apis.errors import ApiErrorKind, BrasilInterfaceApiError
from brasil_interface_apis.http import NOT_FOUND_STATUS, SUCCESS, Client, Reply, send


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
