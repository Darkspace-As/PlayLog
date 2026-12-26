import json
import unittest

from tests.integration.simkl_discovery import ENDPOINTS, GRANTS, MAX_SIZE, verify


class DiscoveryTests(unittest.TestCase):
    def test_capabilities_and_exact_endpoints(self):
        metadata = dict(ENDPOINTS, scopes_supported=["media:read", "media:write"],
                        grant_types_supported=sorted(GRANTS), response_types_supported=["code"],
                        authorization_response_iss_parameter_supported=True,
                        code_challenge_methods_supported=["S256"], token_endpoint_auth_methods_supported=["none"])
        data = json.dumps(metadata).encode()
        verify(data)
        for invalid in [b"[]", b"x" * (MAX_SIZE + 1), b'{"token_endpoint":"other",' + data[1:],
                        data.replace(b"api.simkl.com", b"example.invalid"),
                        data.replace(b"https:", b"http:"), data.replace(b"refresh_token", b"other"),
                        data.replace(b"media:read", b"other"),
                        data.replace(b"authorization_code", b"unknown"),
                        data.replace(b"S256", b"plain"),
                        data.replace(b'"none"', b'"client_secret_basic"'),
                        data.replace(b'"code"', b'"token"'),
                        data.replace(b'true', b'1'),
                        data.replace(b"https://simkl.com", b"https://simkl.com.invalid"),
                        json.dumps(dict(metadata, scopes_supported="media:read")).encode()]:
            with self.subTest(invalid=invalid[:20]), self.assertRaises(ValueError):
                verify(invalid)
