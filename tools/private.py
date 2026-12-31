"""Everything private in a build comes from one repository secret: the App Store Connect key in $APPLE_KEY.

  address          prints the public key that private.box is sealed to
  seal KEY FOLDER  packs a folder into private.box; anyone can seal, only a build holding the secret can open
  open FOLDER      unpacks private.box (the fonts, whose licence forbids publishing them, and a note for the coach)
  asc FILE         writes the App Store Connect key in the form Apple's tools expect
  certificate FILE writes the key of the signing certificate: always the same one for the same secret, so nothing is stored
"""
import base64, hashlib, hmac, io, math, os, re, sys, tarfile

from cryptography.hazmat.primitives import hashes, serialization as ser
from cryptography.hazmat.primitives.asymmetric import rsa, x25519
from cryptography.hazmat.primitives.ciphers.aead import ChaCha20Poly1305
from cryptography.hazmat.primitives.kdf.hkdf import HKDF

BOX = "private.box"
RAW = (ser.Encoding.Raw, ser.PublicFormat.Raw)


def pem():
    """The key as pasted: line breaks may have been lost on the way."""
    text = os.environ.get("APPLE_KEY", "")
    found = re.search(r"-----BEGIN PRIVATE KEY-----(.*?)-----END PRIVATE KEY-----", text, re.S)
    body = re.sub(r"[^A-Za-z0-9+/=]", "", (found.group(1) if found else text).replace("\\n", ""))
    if len(body) < 100:
        sys.exit("APPLE_KEY is missing or is not an App Store Connect key.")
    lines = "\n".join(body[i:i + 64] for i in range(0, len(body), 64))
    return f"-----BEGIN PRIVATE KEY-----\n{lines}\n-----END PRIVATE KEY-----\n"


def derive(what, size=32, secret=None, salt=None):
    if secret is None:
        secret = ser.load_pem_private_key(pem().encode(), None).private_numbers().private_value.to_bytes(32, "big")
    return HKDF(hashes.SHA256(), size, salt, b"sukkari " + what).derive(secret)


def box_key():
    return x25519.X25519PrivateKey.from_private_bytes(derive(b"box"))


def seal(address, folder):
    to = base64.b64decode(address)
    pack = io.BytesIO()
    with tarfile.open(fileobj=pack, mode="w:xz") as t:
        for name in sorted(os.listdir(folder)):
            t.add(os.path.join(folder, name), name)
    once = x25519.X25519PrivateKey.generate()
    mine = once.public_key().public_bytes(*RAW)
    key = derive(b"seal", secret=once.exchange(x25519.X25519PublicKey.from_public_bytes(to)), salt=mine + to)
    open(BOX, "wb").write(mine + ChaCha20Poly1305(key).encrypt(bytes(12), pack.getvalue(), None))


def unseal(folder):
    data, key = open(BOX, "rb").read(), box_key()
    mine, to = data[:32], key.public_key().public_bytes(*RAW)
    key = derive(b"seal", secret=key.exchange(x25519.X25519PublicKey.from_public_bytes(mine)), salt=mine + to)
    with tarfile.open(fileobj=io.BytesIO(ChaCha20Poly1305(key).decrypt(bytes(12), data[32:], None))) as t:
        t.extractall(folder, filter="data")


class Stream:
    """An endless, repeatable run of bytes from one secret (HMAC-SHA256 in counter mode)."""
    def __init__(self, key): self.key, self.n, self.left = key, 0, b""

    def take(self, size):
        while len(self.left) < size:
            self.left += hmac.new(self.key, self.n.to_bytes(8, "big"), hashlib.sha256).digest()
            self.n += 1
        out, self.left = self.left[:size], self.left[size:]
        return out


SMALL = [p for p in range(3, 2000) if all(p % q for q in range(2, int(p ** 0.5) + 1))]


def is_prime(n, stream):
    if any(n % p == 0 for p in SMALL):
        return False
    d, r = n - 1, 0
    while d % 2 == 0:
        d, r = d // 2, r + 1
    for _ in range(40):
        x = pow(int.from_bytes(stream.take(128), "big") % (n - 3) + 2, d, n)
        if x in (1, n - 1):
            continue
        for _ in range(r - 1):
            x = x * x % n
            if x == n - 1:
                break
        else:
            return False
    return True


def certificate_key():
    stream, primes, e = Stream(derive(b"certificate")), [], 65537
    while len(primes) < 2:
        n = int.from_bytes(stream.take(128), "big") | 3 << 1022 | 1
        if math.gcd(n - 1, e) == 1 and n not in primes and is_prime(n, stream):
            primes.append(n)
    p, q = max(primes), min(primes)
    d = pow(e, -1, math.lcm(p - 1, q - 1))
    numbers = rsa.RSAPrivateNumbers(p, q, d, d % (p - 1), d % (q - 1), pow(q, -1, p), rsa.RSAPublicNumbers(e, p * q))
    return numbers.private_key().private_bytes(ser.Encoding.PEM, ser.PrivateFormat.TraditionalOpenSSL, ser.NoEncryption())


def keep(path, data):
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    with os.fdopen(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "wb") as f:
        f.write(data)


if __name__ == "__main__":
    what, rest = sys.argv[1], sys.argv[2:]
    if what == "address":
        print(base64.b64encode(box_key().public_key().public_bytes(*RAW)).decode())
    elif what == "seal":
        seal(*rest)
    elif what == "open":
        unseal(*rest)
    elif what == "asc":
        keep(rest[0], pem().encode())
    elif what == "certificate":
        keep(rest[0], certificate_key())
