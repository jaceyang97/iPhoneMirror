"""Report an incomplete certificate chain without fetching Apple certificates."""


class WWDRError(Exception):
    pass


def fetch(certificate_der: bytes) -> bytes:
    raise WWDRError("Supply a local signing identity with its Apple WWDR intermediate certificate.")
