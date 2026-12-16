import argparse
import hashlib
import hmac
import json
import os
import secrets
import socket
import tempfile
from pathlib import Path
from getpass import getpass

PORT = 53317
CHUNK = 1024 * 1024


def receive(directory):
    directory.mkdir(parents=True, exist_ok=True)
    token = secrets.token_urlsafe(24)
    print('Pairing token:', token, flush=True)
    with socket.create_server(('0.0.0.0', PORT)) as server:
        print(f'Listening on port {PORT}', flush=True)
        conn, addr = server.accept()
        with conn, conn.makefile('rb') as stream:
            conn.settimeout(60)
            header = json.loads(stream.readline(8192))
            if not hmac.compare_digest(header['token'], token):
                raise ValueError('Invalid pairing token')
            name = header['name']
            if not name or name in ('.', '..') or any(c in name for c in '/\\:\x00'):
                raise ValueError('Invalid filename')
            size = header['size']
            if type(size) is not int or size < 0:
                raise ValueError('Invalid size')
            target = directory / name
            digest = hashlib.sha256()
            fd, temp = tempfile.mkstemp(dir=directory)
            try:
                with os.fdopen(fd, 'wb') as out:
                    remaining = size
                    while remaining:
                        data = stream.read(min(CHUNK, remaining))
                        if not data:
                            raise EOFError('Transfer interrupted')
                        out.write(data)
                        digest.update(data)
                        remaining -= len(data)
                if not hmac.compare_digest(stream.read(64), digest.hexdigest().encode()):
                    raise ValueError('Integrity check failed')
                os.link(temp, target)
                conn.sendall(b'OK\n')
                print('Received:', target)
            finally:
                os.unlink(temp)


def send(host, path):
    token = getpass('Receiver pairing token: ')
    digest = hashlib.sha256()
    with path.open('rb') as source, socket.create_connection((host, PORT), timeout=60) as conn:
        size = os.fstat(source.fileno()).st_size
        conn.sendall(json.dumps(dict(token=token, name=path.name, size=size)).encode() + b'\n')
        remaining = size
        while remaining:
            data = source.read(min(CHUNK, remaining))
            if not data:
                raise EOFError('Source changed during transfer')
            conn.sendall(data)
            digest.update(data)
            remaining -= len(data)
        conn.sendall(digest.hexdigest().encode())
        with conn.makefile('rb') as response:
            if response.readline(16) != b'OK\n':
                raise RuntimeError('Receiver did not confirm transfer')
        print('Transfer verified')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description='FlowDrop networking prototype')
    sub = parser.add_subparsers(dest='command', required=True)
    r = sub.add_parser('receive')
    r.add_argument('--directory', type=Path, default=Path('downloads'))
    s = sub.add_parser('send')
    s.add_argument('host')
    s.add_argument('path', type=Path)
    args = parser.parse_args()
    if args.command == 'receive':
        receive(args.directory)
    else:
        send(args.host, args.path)
