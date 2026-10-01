#!/usr/bin/env python3
"""Upload a package or run a script over SSH; credentials are supplied at runtime."""
import argparse
import getpass
import os
from pathlib import Path
import posixpath
import shlex
import sys
import paramiko

parser=argparse.ArgumentParser()
parser.add_argument('--host',required=True)
parser.add_argument('--user',default='chronos')
parser.add_argument('--auth',choices=['password','kbd'],default='kbd')
sub=parser.add_subparsers(dest='action',required=True)
u=sub.add_parser('upload'); u.add_argument('local'); u.add_argument('remote')
r=sub.add_parser('run'); r.add_argument('script'); r.add_argument('--sudo',action='store_true'); r.add_argument('arguments',nargs='*')
a=parser.parse_args()
password=os.environ.get('PC_SSH_PASSWORD') or getpass.getpass('SSH password: ')
transport=paramiko.Transport((a.host,22))
transport.start_client(timeout=15)
print('SSH server fingerprint:',transport.get_remote_server_key().get_fingerprint().hex())
try:
    if a.auth=='kbd':
        transport.auth_interactive(a.user,lambda title,instructions,prompts:[password for _ in prompts])
    else:
        transport.auth_password(a.user,password)
    sftp=paramiko.SFTPClient.from_transport(transport)
    def mkdir(path):
        if path in ('','/'): return
        try: sftp.stat(path)
        except FileNotFoundError:
            mkdir(posixpath.dirname(path)); sftp.mkdir(path)
    if a.action=='upload':
        local=Path(a.local)
        if local.is_dir():
            mkdir(a.remote)
            for f in sorted(local.rglob('*')):
                if not f.is_file(): continue
                remote=posixpath.join(a.remote,f.relative_to(local).as_posix())
                mkdir(posixpath.dirname(remote)); sftp.put(str(f),remote)
                print('uploaded',f.relative_to(local))
        else:
            mkdir(posixpath.dirname(a.remote)); sftp.put(str(local),a.remote)
    else:
        remote='/tmp/pc-script-'+Path(a.script).name
        with sftp.open(remote,'w') as uploaded:
            uploaded.write(Path(a.script).read_text(encoding='utf-8-sig'))
        command='bash '+shlex.quote(remote)+' '+ ' '.join(map(shlex.quote,a.arguments))
        if a.sudo: command='sudo -S -p "" '+command
        command='export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin; '+command
        channel=transport.open_session(); channel.set_combine_stderr(True); channel.exec_command(command)
        if a.sudo: channel.sendall(password+'\n')
        channel.shutdown_write()
        while True:
            data=channel.recv(65536)
            if not data: break
            sys.stdout.buffer.write(data); sys.stdout.buffer.flush()
        raise SystemExit(channel.recv_exit_status())
finally:
    transport.close()
