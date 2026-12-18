#!/usr/bin/env python3
"""Local-only fixture certs and end-to-end TLS through a consenting peer."""
import asyncio
import contextlib
import secrets
import ssl
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from panel_relay import Hub, Owner, endpoint, peer, run

class RelayTests(unittest.IsolatedAsyncioTestCase):
    def test_denies_unsafe_ips(self):
        for addr in ('127.0.0.1', '169.254.169.254', '10.0.0.2', '::1',
                     '::ffff:8.8.8.8', '224.1.1.1', '2002:a00:1::'):
            with self.subTest(addr=addr), self.assertRaises(ValueError):
                endpoint({'panel_ip': addr, 'panel_port': 443})

    async def test_real_https_only_for_fixed_panel(self):
        with tempfile.TemporaryDirectory() as d:
            cert = Path(d)/'cert.pem'
            key = Path(d)/'key.pem'
            subprocess.run(['openssl', 'req', '-new', '-x509', '-nodes',
                '-days', '1', '-newkey', 'rsa:2048', '-keyout', str(key),
                '-out', str(cert), '-subj', '/CN=localhost',
                '-addext', 'subjectAltName=DNS:localhost'], check=True, capture_output=True)
            ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
            ctx.load_cert_chain(cert, key)
            requests = []
            async def handle(r, w):
                requests.append(await r.readuntil(b'\r\n\r\n'))
                w.write(b'HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nOK')
                await w.drain()
                w.close()
                await w.wait_closed()
            peer_token, owner_token = secrets.token_urlsafe(32), secrets.token_urlsafe(32)
            hub = Hub({'demo': {'peer': peer_token, 'owner': owner_token}})
            async with (await asyncio.start_server(hub.accept, '127.0.0.1', 0, ssl=ctx, limit=1024)) as hs, \
                       (await asyncio.start_server(handle, '127.0.0.1', 0, ssl=ctx)) as ps:
                hport, pport = [s.sockets[0].getsockname()[1] for s in (hs, ps)]
                config = {'broker_host': 'localhost', 'broker_port': hport,
                          'broker_ca': str(cert), 'alias':'demo', 'token': peer_token}
                owner = Owner(dict(config, token=owner_token, panel_authority=f'localhost:{pport}'))
                async with await asyncio.start_server(owner.accept, '127.0.0.1', 0, limit=4096) as os:
                    oport = os.sockets[0].getsockname()[1]
                    with self.assertRaises(ValueError):
                        await peer(config)
                    with patch('panel_relay.endpoint', return_value=('127.0.0.1', pport)):
                        task = asyncio.create_task(peer(dict(config, enabled=True)))
                        try:
                            async def connect(authority):
                                r,w = await asyncio.open_connection('127.0.0.1', oport)
                                try:
                                    w.write(f'CONNECT {authority} HTTP/1.1\r\n\r\n'.encode())
                                    await w.drain()
                                    return await asyncio.wait_for(r.readline(), 3)
                                finally:
                                    w.close()
                                    await w.wait_closed()
                            self.assertEqual(await connect('localhost:9000'), b'HTTP/1.1 502 Bad Gateway\r\n')
                            self.assertFalse(requests)
                            while not hub.waiting['demo']:
                                await asyncio.wait_for(asyncio.sleep(.01), 1)
                            p = await asyncio.create_subprocess_exec('curl','-fsS','--max-time','4',
                                '--noproxy','','--proxy',f'http://127.0.0.1:{oport}','--cacert',str(cert),
                                '-X','PUT','-d','{"name":"fixture"}', f'https://localhost:{pport}/api/groups/test',
                                stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.PIPE)
                            self.assertEqual(await p.communicate(), (b'OK', b''))
                            self.assertIn(b'PUT /api/groups/test HTTP/1.1', requests[0])
                        finally:
                            task.cancel()
                            with contextlib.suppress(asyncio.CancelledError):
                                await task

if __name__ == '__main__':
    unittest.main()
