"""Exercise the API server's actual claim types with a short-lived k3d-only issuer."""

import base64
import ipaddress
import json
import ssl
import sys
import time
from datetime import UTC, datetime, timedelta
from http.client import HTTPSConnection
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from threading import Thread

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import padding, rsa

address, server, audience = sys.argv[1:]
issuer = f"https://{address}:8443"
signer = rsa.generate_private_key(65537, 2048)
now = datetime.now(UTC)
name = x509.Name([x509.NameAttribute(x509.NameOID.COMMON_NAME, "rehearsal")])
certificate = (
    x509.CertificateBuilder()
    .subject_name(name)
    .issuer_name(name)
    .public_key(signer.public_key())
    .serial_number(1)
    .not_valid_before(now - timedelta(minutes=1))
    .not_valid_after(now + timedelta(minutes=15))
    .add_extension(
        x509.SubjectAlternativeName([x509.IPAddress(ipaddress.ip_address(address))]),
        critical=False,
    )
    .sign(signer, hashes.SHA256())
)
pem = serialization.Encoding.PEM
Path("tls").write_bytes(
    signer.private_bytes(
        pem, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()
    )
)
Path("cert").write_bytes(certificate.public_bytes(pem))
tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
tls.load_cert_chain("cert", "tls")
Path("tls").unlink()


def encode(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=")


def part(data):
    return encode(json.dumps(data).encode())


class Discovery(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_GET(self):
        if self.path == "/.well-known/openid-configuration":
            data = {
                "issuer": issuer,
                "jwks_uri": issuer + "/keys",
                "id_token_signing_alg_values_supported": ["RS256"],
            }
        elif self.path == "/keys":
            modulus = signer.public_key().public_numbers().n
            data = {
                "keys": [
                    {
                        "kty": "RSA",
                        "kid": "fixture",
                        "alg": "RS256",
                        "use": "sig",
                        "n": encode(modulus.to_bytes(256)).decode(),
                        "e": "AQAB",
                    }
                ]
            }
        else:
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(json.dumps(data).encode())


http = HTTPServer((address, 8443), Discovery)
http.socket = tls.wrap_socket(http.socket, server_side=True)
Thread(target=http.serve_forever, daemon=True).start()
Path("ready").touch()
for _ in range(240):
    if Path("test").exists():
        break
    time.sleep(1)
else:
    sys.exit("API server did not start")

ca = ssl.create_default_context(cafile="server-ca.crt")
app = "jterrazz/example"
deploy = app + "/.github/workflows/deploy.yaml@"
workflow = "jterrazz/studio-actions/.github/workflows/deploy.yaml@"
infra = "jterrazz/studio-infrastructure"
watch = infra + "/.github/workflows/watch.yaml@refs/heads/main"


def review(expected, **changes):
    claims = {
        "sub": "proof",
        "iss": issuer,
        "aud": audience,
        "exp": int(time.time()) + 60,
        "repository": app,
        "repository_owner": "jterrazz",
        "repository_owner_id": "18480834",
        "repository_id": "101",
        "ref": "refs/heads/main",
        "workflow_ref": deploy + "refs/heads/main",
        "job_workflow_ref": workflow + "a" * 40,
        **changes,
    }
    body = (
        part({"alg": "RS256", "kid": "fixture"})
        + b"."
        + part({k: v for k, v in claims.items() if v is not None})
    )
    signature = signer.sign(body, padding.PKCS1v15(), hashes.SHA256())
    conn = HTTPSConnection(server, 6443, context=ca, timeout=10)
    conn.request(
        "POST",
        "/apis/authentication.k8s.io/v1/selfsubjectreviews",
        json.dumps(
            {"apiVersion": "authentication.k8s.io/v1", "kind": "SelfSubjectReview"}
        ),
        {
            "Authorization": "Bearer " + (body + b"." + encode(signature)).decode(),
            "Content-Type": "application/json",
        },
    )
    response = conn.getresponse()
    if response.status != (201 if expected else 401):
        sys.exit(
            f"Unexpected identity response {response.status} for fields {sorted(changes)}"
        )
    if expected:
        user = json.load(response)["status"]["userInfo"]
        if (
            user["username"] != "github:" + claims["repository"]
            or expected not in user["groups"]
        ):
            sys.exit("Wrong OIDC mapping")
    conn.close()


group = "github-actions:jterrazz"
review(group)
review(group, ref="refs/tags/v1.0.0", workflow_ref=deploy + "refs/tags/v1.0.0")
for ref in (None, watch):
    review("studio-watch", repository=infra, workflow_ref=watch, job_workflow_ref=ref)
review(None, repository=infra, workflow_ref=watch)
review(None, job_workflow_ref=None)
review(None, job_workflow_ref=workflow + "refs/heads/main")
review(None, workflow_ref=deploy.replace("deploy", "fork") + "refs/heads/main")
review(None, repository_owner_id="0")
review(None, repository_owner="elsewhere")
review(None, ref="refs/heads/topic", workflow_ref=deploy + "refs/heads/topic")
review(None, repository=infra)
review(None, aud="another-audience")
print("Four signed identities mapped correctly and nine received HTTP 401.")
