from pathlib import Path

from brasil_interface_crypto import inspect_certificate

info = inspect_certificate(
    Path("certificate.pem").read_text(),
    intermediates_pem=[Path("intermediate.pem").read_text()],
    purpose="signing",
)
print(info.kind, info.status, info.failure_reason)
