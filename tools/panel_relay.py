#!/usr/bin/env python3
"""Private CSQTTR panel access via an explicitly enabled peer and TLS broker."""
import argparse
import asyncio
import hmac
import ipaddress
import json
import os
import re
import ssl
import stat

HEADER_TIMEOUT = 8
WAIT_TIMEOUT = 25
SESSION_TIMEOUT = 120
LIMIT = 64
OK = b'OK\n'
REJECTED = b'REJECTED\n'
ALIAS = re.compile(r'[a-z0-9][a-z0-9_-]{0,62}\Z')
TOKEN = re.compile(r'[A-Za-z0-9_-]{43,128}\Z')

def require(val, message):
    if not val:
        raise ValueError(message)
    return val

def load_config(path):
    with open(path, encoding='utf8') as file:
        mode = os.fstat(file.fileno()).st_mode
        require(stat.S_ISREG(mode) and mode & 0o077 == 0, 'use a private config file (chmod 600)')
        return json.load(file)

def verify_token(token):
    return require(isinstance(token, str) and TOKEN.fullmatch(token), 'invalid token')

def verify_alias(alias):
    return require(isinstance(alias, str) and ALIAS.fullmatch(alias), 'invalid panel alias')

def endpoint(config):
    ip = ipaddress.ip_address(config['panel_ip'])
    require(ip.is_global and not ip.is_multicast and not ip.is_reserved
            and not getattr(ip, 'ipv4_mapped', None)
            and not getattr(ip, 'teredo', None) and not getattr(ip, 'sixtofour', None),
            'the panel address must be a public unicast IP')
    port = config['panel_port']
    require(type(port) is int and 1 <= port <= 65535, 'invalid fixed panel port')
    return str(ip), port

def verify_authority(authority):
    # CONNECT uses one fixed ASCII host (or bracketed IPv6) and numeric port.
    require(isinstance(authority, str) and re.fullmatch(r'(?:[A-Za-z0-9.-]+|\[[0-9A-Fa-f:]+\]):[1-9][0-9]{0,4}', authority), 'invalid authority')
    require(int(authority.rsplit(':', 1)[1]) <= 65535, 'invalid authority port')
    return authority.lower()

async def close(writer):
    if writer:
        writer.close()
        try:
            await asyncio.wait_for(writer.wait_closed(), 2)
        except (OSError, TimeoutError):
            pass

async def line(reader, timeout=HEADER_TIMEOUT):
    result = await asyncio.wait_for(reader.readline(), timeout)
    require(result.endswith(b'\n') and len(result) <= 512, 'invalid control frame')
    return result

async def send(writer, data):
    writer.write(data)
    await asyncio.wait_for(writer.drain(), HEADER_TIMEOUT)

async def copy(reader, writer):
    while chunk := await reader.read(16384):
        await send(writer, chunk)

async def splice(r1, w1, r2, w2):
    # Opaque TLS records, not HTTP. When either side closes, stop the other.
    tasks = [asyncio.create_task(copy(r1, w2)), asyncio.create_task(copy(r2, w1))]
    try:
        await asyncio.wait(tasks, timeout=SESSION_TIMEOUT,
                           return_when=asyncio.FIRST_COMPLETED)
    finally:
        for task in tasks:
            task.cancel()
        await asyncio.gather(*tasks, return_exceptions=True)

class Hub:
    def __init__(self, panels):
        require(isinstance(panels, dict) and 1 <= len(panels) <= 32, 'invalid panel list')
        all_tokens = set()
        for alias, auth in panels.items():
            verify_alias(alias)
            for role in ('peer', 'owner'):
                token = auth[role]
                verify_token(token)
                require(token not in all_tokens, 'use separate tokens for every panel and role')
                all_tokens.add(token)
        self.panels = panels
        self.waiting = {alias: [] for alias in panels}
        self.active = 0

    async def accept(self, reader, writer):
        if self.active >= LIMIT:
            await close(writer)
            return
        self.active += 1
        pending = None
        try:
            role, alias, token = (await line(reader)).decode('ascii').strip().split(' ')
            if role in ('peer', 'owner') and alias in self.panels:
                if hmac.compare_digest(token, self.panels[alias][role]):
                    if role == 'peer':
                        peers = self.waiting[alias]
                        if len(peers) < 4:
                            pending = (reader, writer, asyncio.Event())
                            peers.append(pending)
                            try:
                                await asyncio.wait_for(pending[2].wait(), WAIT_TIMEOUT + SESSION_TIMEOUT)
                            finally:
                                if pending in peers:
                                    peers.remove(pending)
                            return
                    else:
                        peers = self.waiting[alias]
                        while peers:
                            rp, wp, finished = peers.pop(0)
                            try:
                                if wp.is_closing() or rp.at_eof():
                                    continue
                                await send(wp, OK)
                                if await line(rp) != OK:
                                    continue
                                await send(writer, OK)
                                await splice(reader, writer, rp, wp)
                                return
                            except (OSError, ValueError, TimeoutError):
                                continue
                            finally:
                                finished.set()
            await send(writer, REJECTED)
        except (OSError, ValueError, TimeoutError):
            pass
        finally:
            self.active -= 1
            await close(writer)

def outbound_ssl(config):
    context = ssl.create_default_context(cafile=config.get('broker_ca'))
    context.minimum_version = ssl.TLSVersion.TLSv1_2
    return context

async def join(config, role, context):
    reader, writer = await asyncio.wait_for(asyncio.open_connection(
        config['broker_host'], config['broker_port'], ssl=context,
        ssl_handshake_timeout=HEADER_TIMEOUT, limit=1024), HEADER_TIMEOUT)
    try:
        await send(writer, f"{role} {config['alias']} {config['token']}\n".encode('ascii'))
        if await line(reader, WAIT_TIMEOUT + SESSION_TIMEOUT if role == 'peer' else WAIT_TIMEOUT) != OK:
            raise OSError('broker refused or no enabled peer')
        return reader, writer
    except BaseException:
        await close(writer)
        raise

async def peer(config):
    require(config.get('enabled') is True, 'peer access is disabled; opt in with enabled=true')
    ip, port = endpoint(config)
    context = outbound_ssl(config)
    while True:
        broker = panel = None
        try:
            rb, broker = await join(config, 'peer', context)
            rp, panel = await asyncio.wait_for(asyncio.open_connection(ip, port), HEADER_TIMEOUT - 1)
            await send(broker, OK)
            await splice(rb, broker, rp, panel)
        except (OSError, ValueError, TimeoutError):
            if broker and not panel:
                try:
                    await send(broker, REJECTED)
                except (OSError, TimeoutError):
                    pass
        finally:
            await close(panel)
            await close(broker)
        await asyncio.sleep(.8)

class Owner:
    def __init__(self, config):
        self.config = config
        self.authority = verify_authority(config['panel_authority'])
        self.context = outbound_ssl(config)
        self.active = 0

    async def accept(self, reader, writer):
        if self.active >= 8:
            await close(writer)
            return
        self.active += 1
        broker = None
        ready = False
        try:
            header = await asyncio.wait_for(reader.readuntil(b'\r\n\r\n'), HEADER_TIMEOUT)
            start = header.decode('ascii').split('\r\n', 1)[0].split(' ')
            require(len(start) == 3 and start[0] == 'CONNECT'
                    and start[1].lower() == self.authority
                    and start[2] in ('HTTP/1.1', 'HTTP/1.0'), 'unapproved CONNECT')
            rb, broker = await join(self.config, 'owner', self.context)
            await send(writer, b'HTTP/1.1 200 Connection Established\r\n\r\n')
            ready = True
            await splice(reader, writer, rb, broker)
        except (OSError, ValueError, asyncio.LimitOverrunError, asyncio.IncompleteReadError, TimeoutError):
            if not ready:
                try:
                    await send(writer, b'HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\n\r\n')
                except (OSError, TimeoutError):
                    pass
        finally:
            self.active -= 1
            await close(broker)
            await close(writer)

async def run(role, config):
    if role == 'hub':
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.minimum_version = ssl.TLSVersion.TLSv1_2
        context.load_cert_chain(config['certificate'], config['private_key'])
        server = await asyncio.start_server(Hub(config['panels']).accept,
            config['listen_host'], config['listen_port'], ssl=context,
            ssl_handshake_timeout=HEADER_TIMEOUT, limit=1024, backlog=32)
    else:
        verify_alias(config['alias'])
        verify_token(config['token'])
        if role == 'peer':
            await peer(config)
            return
        server = await asyncio.start_server(Owner(config).accept,
            '127.0.0.1', config.get('listen_port', 18743), limit=4096, backlog=8)
    async with server:
        await server.serve_forever()

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('role', choices=['hub', 'peer', 'owner'])
    parser.add_argument('config')
    opt = parser.parse_args()
    try:
        asyncio.run(run(opt.role, load_config(opt.config)))
    except KeyboardInterrupt:
        pass
    except (OSError, TypeError, KeyError, ValueError):
        parser.exit(1, 'Invalid relay configuration or unable to start.\n')

if __name__ == '__main__':
    main()
