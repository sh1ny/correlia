#!/usr/bin/env python3
"""Manage the teams of this computer's Correlia as a signed-in admin.

Asks for your address and a new sign-in code. Then type one call per line, for example

    teams/search {"prefix":"Pay"}

An empty line ends the session. So does the first call that fails, so prepared lines after it do
not run. A caller without a terminal writes the address, the code and the calls to stdin.
"""

import argparse
import getpass
import http.client
import json
import re
import signal
import sys

CALLS = {'teams/create', 'teams/rename', 'teams/search', 'teams/listMembers', 'teams/setMember',
         'people/invite'}


class Failed(Exception):
    """Ends the session with a message that repeats nothing from a sign-in reply."""


def call(port, path, body, token=None):
    headers = {'Content-Type': 'application/json'}
    if token:
        headers['Authorization'] = f'Bearer {token}'
    api = http.client.HTTPConnection('127.0.0.1', port, timeout=30)
    try:
        api.request('POST', f'/{path}', json.dumps(body), headers)
        reply = api.getresponse()
        return reply.status, reply.read()
    except (OSError, http.client.HTTPException):
        raise Failed('Correlia did not answer. The call may still have worked. '
                     'Read the team in a new session before you repeat it.') from None
    finally:
        api.close()


def ask(prompt):
    print(prompt, end='', file=sys.stderr, flush=True)
    return sys.stdin.readline().strip()


def sign_in(port):
    email = ask('Your address: ')
    if call(port, 'codeSignIn/requestCode', {'email': email})[0] != 200:
        raise Failed('Correlia did not accept the code request.')
    print('Code requested.', file=sys.stderr, flush=True)
    code = getpass.getpass('Code: ') if sys.stdin.isatty() else sys.stdin.readline()
    if not re.fullmatch('[0-9]{6}', code.strip()):
        raise Failed('That is not a six-digit code.')
    status, reply = call(port, 'codeSignIn/signIn', {'email': email, 'code': code.strip()})
    if status != 200:
        raise Failed('Sign-in failed.')
    return json.loads(reply)['token']


def parse(line):
    path, _, text = line.partition(' ')
    if path not in CALLS:
        raise Failed('Not sent. Use one of: ' + ', '.join(sorted(CALLS)))
    try:
        body = json.loads(text)
    except ValueError:
        body = None
    if not isinstance(body, dict):
        raise Failed('Not sent. Put one JSON object after the name of the call.')
    if path == 'teams/setMember' and body.get('role') not in ('viewer', 'operator', 'remove'):
        raise Failed('Not sent. Set "role" to "viewer", "operator" or "remove". '
                     '"remove" ends the membership.')
    return path, body


def run(port, token):
    status, reply = call(port, 'me/get', {}, token)
    me = json.loads(reply) if status == 200 else {}
    if me.get('role') != 'admin':
        raise Failed('This address does not belong to an admin.')
    print(f'Signed in as {me["email"]}. One call per line. An empty line signs out.', flush=True)
    while line := ask('> '):
        path, body = parse(line)
        status, reply = call(port, path, body, token)
        try:
            # Escaped, so look-alike and invisible characters show.
            text = json.dumps(json.loads(reply))
        except ValueError:
            text = ''
        print(status, text, flush=True)
        if status != 200:
            raise Failed(f'{path} was refused. Later lines were not sent.')


def sign_out(port, token):
    try:
        if call(port, 'serverpod_auth_core.status/signOutDevice', {}, token)[0] == 200:
            print('Signed out.', file=sys.stderr)
            return
    except (Failed, KeyboardInterrupt):
        pass
    raise SystemExit('Could not sign out. The session stays valid until it expires.')


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--port', type=int, default=18080, help='the API port on 127.0.0.1')
    port = parser.parse_args().port
    # A background shell job starts with Ctrl+C ignored, which would skip the sign-out.
    signal.signal(signal.SIGINT, signal.default_int_handler)
    try:
        token = sign_in(port)
        try:
            run(port, token)
        finally:
            sign_out(port, token)
    except Failed as failure:
        raise SystemExit(str(failure)) from None
    except KeyboardInterrupt:
        raise SystemExit(130) from None


if __name__ == '__main__':
    main()
