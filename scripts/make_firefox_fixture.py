#!/usr/bin/env python3
"""Builds the tiny Firefox profiles in ZigzagTests/Fixtures, the folder to give it, with known keys, written from NSS's
documented formats with Python's hashlib and the openssl command (not Zigzag's code), so the importer is tested against
an outside answer.

firefox-profile: no primary password, one login: https://example.com / octocat / zigzag-firefox-test.
firefox-two-keys: as updating to Firefox 144 leaves one, its AES key added after the 3DES one and a certificate's key.
One login under each cipher, and one deleted with Sync on.
firefox-primary-password: opens with "zigzag-primary", set in a Firefox new enough to hash it with SHA-384.
firefox-older: made before Firefox 72, which left its 3DES key sealed with SHA-1 and 3DES, then updated to 144."""
import base64, hashlib, hmac, json, os, sqlite3, subprocess, sys

def tlv(tag, value):
    n = len(value)
    if n < 0x80: length = bytes([n])
    else:
        b = n.to_bytes((n.bit_length() + 7) // 8, 'big'); length = bytes([0x80 | len(b)]) + b
    return bytes([tag]) + length + value
seq = lambda *items: tlv(0x30, b''.join(items))
octet = lambda b: tlv(0x04, b)
def integer(i): b = i.to_bytes(max(1, (i.bit_length() + 8) // 8), 'big'); return tlv(0x02, b)
def oid(dotted):
    parts = [int(p) for p in dotted.split('.')]
    body = bytes([parts[0] * 40 + parts[1]])
    for p in parts[2:]:
        chunk = [p & 0x7f]; p >>= 7
        while p: chunk.insert(0, 0x80 | (p & 0x7f)); p >>= 7
        body += bytes(chunk)
    return tlv(0x06, body)

def openssl(cipher, key, iv, data):
    return subprocess.run(['openssl', 'enc', '-' + cipher, '-K', key.hex(), '-iv', iv.hex()], input=data, capture_output=True, check=True).stdout

def pbes2(plain, global_salt, primary, entry_salt, iv14):
    k = (hashlib.sha384 if len(global_salt) == 48 else hashlib.sha1)(global_salt + primary).digest()
    iterations = 10000 if primary else 1
    key = hashlib.pbkdf2_hmac('sha256', k, entry_salt, iterations, 32)
    ct = openssl('aes-256-cbc', key, b'\x04\x0e' + iv14, plain)
    return seq(seq(oid('1.2.840.113549.1.5.13'),
                   seq(seq(oid('1.2.840.113549.1.5.12'), seq(octet(entry_salt), integer(iterations), integer(32), seq(oid('1.2.840.113549.2.9')))),
                       seq(oid('2.16.840.1.101.3.4.1.42'), octet(iv14)))),
               octet(ct))

def sha1_3des(plain, global_salt, primary, entry_salt):
    mac = lambda data: hmac.new(hashlib.sha1(hashlib.sha1(global_salt + primary).digest() + entry_salt).digest(), data, 'sha1').digest()
    bits = mac(entry_salt + entry_salt) + mac(mac(entry_salt) + entry_salt)
    ct = openssl('des-ede3-cbc', bits[:24], bits[-8:], plain)
    return seq(seq(oid('1.2.840.113549.1.12.5.1.3'), seq(octet(entry_salt), integer(1))), octet(ct))

LOGIN_KEY_ID = b'\xf8' + b'\x00' * 14 + b'\x01'  # The same for every login key, whichever its cipher.
DES3 = bytes(range(100, 124))
AES = bytes(range(130, 162))
CERTIFICATE = bytes(range(170, 202))  # As long as an AES key.

def field(text, key, iv):
    name, dotted = ('des-ede3-cbc', '1.2.840.113549.3.7') if len(key) == 24 else ('aes-256-cbc', '2.16.840.1.101.3.4.1.42')
    ct = openssl(name, key, iv, text.encode())
    return base64.b64encode(seq(octet(LOGIN_KEY_ID), seq(oid(dotted), octet(iv)), octet(ct))).decode()

def login(id, host, user, password, key):
    block = 8 if len(key) == 24 else 16
    return {'id': id, 'hostname': host, 'httpRealm': None, 'formSubmitURL': host,
            'encryptedUsername': field(user, key, bytes(range(block))), 'encryptedPassword': field(password, key, bytes(range(block, 2 * block))),
            'timeCreated': 1767225600000, 'timeLastUsed': 1767225600000, 'timePasswordChanged': 1767225600000, 'timesUsed': 1}

def profile(name, keys, logins, global_salt=bytes(range(20)), primary=b'', older=False):
    """`keys`: (id, key) in the order they were added. `older`: the first one and the check value from before Firefox 72."""
    out = os.path.join(sys.argv[1], name)
    os.makedirs(out, exist_ok=True)
    db = os.path.join(out, 'key4.db')
    if os.path.exists(db): os.remove(db)
    c = sqlite3.connect(db)
    c.execute('CREATE TABLE metaData (id PRIMARY KEY UNIQUE ON CONFLICT REPLACE, item1, item2)')
    check = sha1_3des(b'password-check', global_salt, primary, bytes(range(20))) if older \
        else pbes2(b'password-check\x02\x02', global_salt, primary, bytes(range(32)), bytes(range(14)))
    c.execute('INSERT INTO metaData VALUES (?, ?, ?)', ('password', global_salt, check))
    c.execute('CREATE TABLE nssPrivate (id PRIMARY KEY UNIQUE ON CONFLICT ABORT, a11, a102)')
    for i, (key_id, key) in enumerate(keys, 1):
        sealed = sha1_3des(key, global_salt, primary, bytes(range(20, 40))) if older and i == 1 \
            else pbes2(key, global_salt, primary, bytes(range(32 * i, 32 * i + 32)), bytes(range(14 * i, 14 * i + 14)))
        c.execute('INSERT INTO nssPrivate VALUES (?, ?, ?)', (i, sealed, key_id))
    c.commit(); c.close()
    json.dump({'nextId': len(logins) + 1, 'logins': logins}, open(os.path.join(out, 'logins.json'), 'w'))
    print('wrote', out)

profile('firefox-profile', [(LOGIN_KEY_ID, DES3)], [login(1, 'https://example.com', 'octocat', 'zigzag-firefox-test', DES3)])
profile('firefox-two-keys', [(LOGIN_KEY_ID, DES3), (bytes(range(20)), CERTIFICATE), (LOGIN_KEY_ID, AES)], [
    login(1, 'https://older.example', 'octocat', 'zigzag-3des-test', DES3),
    login(2, 'https://newer.example', 'hubot', 'zigzag-aes-test', AES),
    {'id': 3, 'guid': '{00000000-0000-4000-8000-000000000003}', 'deleted': True, 'everSynced': True, 'syncCounter': 1,
     'timePasswordChanged': 1767225600000}])
profile('firefox-primary-password', [(LOGIN_KEY_ID, AES)], [login(1, 'https://primary.example', 'octocat', 'zigzag-primary-test', AES)],
        global_salt=bytes(range(48)), primary=b'zigzag-primary')
profile('firefox-older', [(LOGIN_KEY_ID, DES3), (LOGIN_KEY_ID, AES)], [
    login(1, 'https://older.example', 'octocat', 'zigzag-3des-test', DES3),
    login(2, 'https://newer.example', 'hubot', 'zigzag-aes-test', AES)], older=True)
