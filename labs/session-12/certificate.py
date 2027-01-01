"""Makes a self-signed certificate. Usage: certificate.py <folder> <days from now it starts> <days from now it ends>"""

import sys
from datetime import UTC, datetime, timedelta
from pathlib import Path

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.x509.oid import NameOID

folder, start, end = Path(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3])
host, now, key = (
    "taskflow.localtest.me",
    datetime.now(UTC),
    ec.generate_private_key(ec.SECP256R1()),
)
name = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, host)])
certificate = (
    x509.CertificateBuilder()
    .subject_name(name)
    .issuer_name(name)
    .public_key(key.public_key())
    .serial_number(x509.random_serial_number())
    .not_valid_before(now + timedelta(days=start))
    .not_valid_after(now + timedelta(days=end))
    .add_extension(x509.SubjectAlternativeName([x509.DNSName(host)]), critical=False)
    .add_extension(x509.BasicConstraints(ca=True, path_length=None), critical=True)
    .sign(key, hashes.SHA256())
)
folder.mkdir(parents=True, exist_ok=True)
(folder / "tls.crt").write_bytes(certificate.public_bytes(serialization.Encoding.PEM))
(folder / "tls.key").write_bytes(
    key.private_bytes(
        serialization.Encoding.PEM,
        serialization.PrivateFormat.PKCS8,
        serialization.NoEncryption(),
    )
)
