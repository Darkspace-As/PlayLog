"""Opt-in Simkl OAuth discovery check. Never creates a client, requests a token or logs user data."""
import http.client
import json

HOST = "simkl.com"
PATH = "/.well-known/oauth-authorization-server"
MAX_SIZE = 65536
ENDPOINTS = {
    "issuer": "https://simkl.com",
    "authorization_endpoint": "https://simkl.com/oauth2/authorize",
    "device_authorization_endpoint": "https://api.simkl.com/oauth2/device",
    "token_endpoint": "https://api.simkl.com/oauth2/token",
    "revocation_endpoint": "https://api.simkl.com/oauth2/revoke",
}
GRANTS = {"authorization_code", "urn:ietf:params:oauth:grant-type:device_code", "refresh_token"}


def _exact_object(entries):
    if len(dict(entries)) != len(entries):
        raise ValueError("Duplicate discovery keys")
    return dict(entries)


def verify(data):
    if len(data) > MAX_SIZE:
        raise ValueError("Oversized discovery response")
    fields = json.loads(data, object_pairs_hook=_exact_object)
    if not isinstance(fields, dict) or any(fields.get(k) != v for k, v in ENDPOINTS.items()):
        raise ValueError("Unexpected OAuth endpoint")

    if fields.get("authorization_response_iss_parameter_supported") is not True:
        raise ValueError("Issuer validation unavailable")
    for key, required in (
        ("grant_types_supported", GRANTS),
        ("scopes_supported", {"media:read"}),
        ("response_types_supported", {"code"}),
        ("code_challenge_methods_supported", {"S256"}),
        ("token_endpoint_auth_methods_supported", {"none"}),
    ):
        options = fields.get(key)
        if (not isinstance(options, list) or not all(isinstance(opt, str) for opt in options)
                or not required.issubset(options)):
            raise ValueError("Missing required OAuth capability")


def main():
    # Use only this fixed public resource. A redirect is a failure, not a new destination.
    connection = http.client.HTTPSConnection(HOST, timeout=15)
    try:
        connection.request("GET", PATH, headers={"Accept": "application/json", "User-Agent": "PlayLog-Integration/1.0"})
        response = connection.getresponse()
        if response.status != 200:
            raise RuntimeError(f"Discovery unavailable (HTTP {response.status})")
        verify(response.read(MAX_SIZE + 1))
    finally:
        connection.close()
    print("PASS: Simkl public discovery, issuer, public code with S256, device, refresh and media:read. No account access.")


if __name__ == "__main__":
    main()
