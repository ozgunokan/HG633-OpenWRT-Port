#!/usr/bin/env python3
"""Minimal DHCPv6 lab peer (IA_NA + IA_PD + DNS) for the isolated network-namespace test.

Test fixture only: it runs on the Ubuntu host *inside a private network namespace* created
by `unshare -rn`, serves one fixed lease on a veth link and logs every client message as
JSON lines. It never touches the host's real interfaces. Not part of any HG633 image.

usage: dhcpv6-lab-server.py IFNAME MAC LOGFILE
"""
import json
import socket
import struct
import sys
import time

IF, MAC, LOG = sys.argv[1], sys.argv[2], sys.argv[3]
NA_ADDR = '2001:db8:1::1000'
PD_PREFIX, PD_LEN = '2001:db8:ff00::', 56
DNS = '2001:db8:1::53'
T1, T2, PREF, VALID = 8, 12, 60, 120
NAMES = {1: 'SOLICIT', 2: 'ADVERTISE', 3: 'REQUEST', 4: 'CONFIRM', 5: 'RENEW', 6: 'REBIND', 7: 'REPLY',
         8: 'RELEASE', 9: 'DECLINE', 11: 'INFORMATION-REQUEST'}

ifindex = socket.if_nametoindex(IF)
SERVER_DUID = struct.pack('!HH', 3, 1) + bytes.fromhex(MAC.replace(':', ''))

s = socket.socket(socket.AF_INET6, socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.setsockopt(socket.SOL_SOCKET, socket.SO_BINDTODEVICE, IF.encode())
s.bind(('::', 547))
mreq = socket.inet_pton(socket.AF_INET6, 'ff02::1:2') + struct.pack('@I', ifindex)
s.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_JOIN_GROUP, mreq)


def opts(data):
    out = []
    while len(data) >= 4:
        code, ln = struct.unpack('!HH', data[:4])
        out.append((code, data[4:4 + ln]))
        data = data[4 + ln:]
    return out


def opt(code, payload):
    return struct.pack('!HH', code, len(payload)) + payload


def ia_na(iaid):
    addr = opt(5, socket.inet_pton(socket.AF_INET6, NA_ADDR) + struct.pack('!II', PREF, VALID))
    return opt(3, iaid + struct.pack('!II', T1, T2) + addr)


def ia_pd(iaid):
    pfx = opt(26, struct.pack('!IIB', PREF, VALID, PD_LEN) + socket.inet_pton(socket.AF_INET6, PD_PREFIX))
    return opt(25, iaid + struct.pack('!II', T1, T2) + pfx)


with open(LOG, 'a') as log:
    while True:
        data, peer = s.recvfrom(4096)
        mtype, xid = data[0], data[1:4]
        o = opts(data[4:])
        codes = [c for c, _ in o]
        log.write(json.dumps({'t': time.time(), 'from': peer[0], 'msg': NAMES.get(mtype, mtype),
                              'options': codes}) + '\n')
        log.flush()
        reply_type = {1: 2, 3: 7, 5: 7, 6: 7, 8: 7, 11: 7}.get(mtype)
        if not reply_type:
            continue
        body = opt(2, SERVER_DUID)
        for code, val in o:
            if code == 1:
                body += opt(1, val)
            elif code == 3 and mtype != 8:
                body += ia_na(val[:4])
            elif code == 25 and mtype != 8:
                body += ia_pd(val[:4])
        if mtype == 8:
            body += opt(13, struct.pack('!H', 0) + b'released')
        else:
            body += opt(23, socket.inet_pton(socket.AF_INET6, DNS))
        s.sendto(bytes([reply_type]) + xid + body, peer)
