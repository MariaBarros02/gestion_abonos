import hashlib
import hmac
import secrets


SCHEME = "scrypt-v1"


def _derive(password: str, salt: bytes) -> bytes:
    return hashlib.scrypt(password.encode(), salt=salt, n=2**15, r=8, p=3, maxmem=64 * 1024**2)


def hash_password(password: str) -> str:
    salt = secrets.token_bytes(16)
    return f"{SCHEME}${salt.hex()}${_derive(password, salt).hex()}"


def verify_password(password: str, encoded: str | None) -> bool:
    # Unknown accounts perform the same derivation as active accounts.
    try:
        scheme, salt_text, digest_text = (encoded or "").split("$")
        salt, digest = bytes.fromhex(salt_text), bytes.fromhex(digest_text)
        valid = scheme == SCHEME and len(salt) == 16 and len(digest) == 64
    except ValueError:
        valid = False
    if not valid:
        salt, digest = bytes(16), bytes(64)
    matches = hmac.compare_digest(_derive(password, salt), digest)
    return valid and matches
