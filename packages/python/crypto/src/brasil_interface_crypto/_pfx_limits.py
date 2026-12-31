"""What a .pfx asks for, read before any key is derived from its password (cmsSign.R2)."""

from __future__ import annotations

from typing import Any

from asn1crypto import cms, pkcs12

MAX_KDF_ITERATIONS = 600_000
MAX_TOTAL_KDF_ITERATIONS = 2_000_000
_PBMAC1 = "1.2.840.113549.1.5.14"
_PRIVATE_BAGS = ("pkcs8_shrouded_key_bag", "key_bag")


def _iterations(algorithm: Any) -> int:
    """Return the iteration count of an encryption algorithm, or raise when it has none."""
    parameters = algorithm["parameters"]
    if algorithm["algorithm"].native != "pbes2":
        return int(parameters["iterations"].native)
    kdf = parameters["key_derivation_func"]
    if kdf["algorithm"].native != "pbkdf2":
        raise ValueError("unknown key derivation")
    return int(kdf["parameters"]["iteration_count"].native)


def is_within_limits(pfx: bytes) -> bool:
    """Whether counts are within the caps, with no second private key. Raise when malformed."""
    container = pkcs12.Pfx.load(pfx, strict=True)
    mac_algorithm = container["mac_data"]["mac"]["digest_algorithm"]["algorithm"]
    if mac_algorithm.dotted == _PBMAC1:
        raise ValueError("PBMAC1 has a count of its own")
    counts = [int(container["mac_data"]["iterations"].native)]
    found = 0
    for info in pkcs12.AuthenticatedSafe.load(container["auth_safe"]["content"].native):
        kind = info["content_type"].native
        if kind == "encrypted_data":
            content = cms.EncryptedData.load(info["content"].dump(), tag_type="explicit", tag=0)
            counts.append(
                _iterations(content["encrypted_content_info"]["content_encryption_algorithm"])
            )
            continue
        for bag in pkcs12.SafeContents.load(info["content"].native):
            bag_id = bag["bag_id"].native
            if bag_id == "safe_contents":
                raise ValueError("nested safe contents")
            if bag_id in _PRIVATE_BAGS:
                found += 1
            if bag_id == "pkcs8_shrouded_key_bag":
                counts.append(_iterations(bag["bag_value"]["encryption_algorithm"]))
    return (
        found <= 1
        and all(0 < count <= MAX_KDF_ITERATIONS for count in counts)
        and sum(counts) <= MAX_TOTAL_KDF_ITERATIONS
    )
