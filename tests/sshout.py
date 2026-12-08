#!/usr/bin/env python3
"""SSH servers on this machine for `./sshout.sh` (docs/ssh-client.md, section 5): asyncssh's, whose key exchange and
signatures are not cancho's.

  python3 tests/sshout.py LOG PORT:HOSTKEY [PORT:HOSTKEY ...]

Each PORT listens on 127.0.0.1 with the OpenSSH private key HOSTKEY as its only host key, and lets nobody in. Every
connection and every step of a login the client takes is a line of LOG: `connect PORT`, `kex PORT <name>` once keys
are agreed, `auth PORT <user>` when a USERAUTH_REQUEST arrives (the board's `known` must never send one), `key PORT`
when a public key is offered, and `closed PORT`. Runs until it is killed.
"""
import asyncio
import sys

import asyncssh

LOG = open(sys.argv[1], "a", buffering=1)


def say(text):
    LOG.write(text + "\n")


class Server(asyncssh.SSHServer):
    def __init__(self, port):
        self.port = port

    def connection_made(self, conn):
        self.conn = conn
        say("connect %d" % self.port)

    def connection_lost(self, exc):
        try:
            name = self.conn.get_extra_info("kex_alg") if hasattr(self, "conn") else None
        except Exception:
            name = None
        if name:
            say("kex %d %s" % (self.port, name))
        say("closed %d" % self.port)

    def begin_auth(self, username):
        say("auth %d %s" % (self.port, username))
        return True

    def public_key_auth_supported(self):
        return True

    def validate_public_key(self, username, key):
        say("key %d" % self.port)
        return False


async def main():
    for spec in sys.argv[2:]:
        port, key = spec.split(":", 1)
        port = int(port)
        await asyncssh.create_server(lambda port=port: Server(port), "127.0.0.1", port,
                                     server_host_keys=[key], reuse_address=True)
    say("listening")
    await asyncio.Event().wait()


asyncio.run(main())
