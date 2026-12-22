#!/usr/bin/env python3
"""A UDP relay that hands a rendezvous server's answers to the device late, as a slow link would.

  udpdelay.py <listen port> <server host> <server port> <delay ms> <stats file>

What the device sends goes on at once; what the server answers waits <delay ms>. The stats file
is rewritten every second with one line per datagram kind and direction: the count, and for the
answers the time each spent on the way.
"""
import heapq, os, select, socket, sys, time

NAMES = {6: 'register_peer', 7: 'register_peer_response', 15: 'register_pk', 16: 'register_pk_response',
         20: 'test_nat_request', 21: 'test_nat_response', 14: 'configure_update', 26: 'hc'}


def kind(data):
    """The field of the rendezvous message's union, read from its first tag."""
    tag, shift = 0, 0
    for b in data[:5]:
        tag |= (b & 0x7f) << shift
        if not b & 0x80:
            break
        shift += 7
    n = tag >> 3
    return NAMES.get(n, 'field %d' % n)


def main():
    port, host, sport, delay, stats = int(sys.argv[1]), sys.argv[2], int(sys.argv[3]), int(sys.argv[4]) / 1000.0, sys.argv[5]
    front = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    front.bind(('0.0.0.0', port))
    back = {}   # device address -> socket to the server
    owner = {}  # socket to the server -> device address
    due = []    # (time, seq, data, device address, kind)
    count = {}
    seq = 0
    last = 0
    while True:
        wait = max(0.0, min(1.0, due[0][0] - time.time())) if due else 1.0
        ready, _, _ = select.select([front] + list(owner), [], [], wait)
        now = time.time()
        for s in ready:
            try:
                data, addr = s.recvfrom(65535)
            except OSError:
                continue
            if s is front:
                up = back.get(addr)
                if up is None:
                    up = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
                    up.connect((host, sport))
                    back[addr], owner[up] = up, addr
                try:
                    up.send(data)
                except OSError:
                    pass
                k = 'to server   ' + kind(data)
                count[k] = count.get(k, 0) + 1
            else:
                seq += 1
                heapq.heappush(due, (now + delay, seq, data, owner[s], kind(data)))
        while due and due[0][0] <= time.time():
            _, _, data, addr, k = heapq.heappop(due)
            try:
                front.sendto(data, addr)
            except OSError:
                pass
            k = 'to device   ' + k
            count[k] = count.get(k, 0) + 1
        if now - last >= 1:
            last = now
            tmp = stats + '.tmp'
            with open(tmp, 'w') as f:
                f.write('answers held %d ms\n' % round(delay * 1000))
                for k in sorted(count):
                    f.write('%s %d\n' % (k, count[k]))
            os.replace(tmp, stats)


main()
