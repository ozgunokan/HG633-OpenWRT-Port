/* HG633 RX-only flow steering parser. SPDX-License-Identifier: GPL-2.0 */
typedef int (*hg633_packet_read)(const void *, unsigned, void *, unsigned);
static int hg633_rx_flow_hash(const void *packet, unsigned proto,
                             hg633_packet_read read, unsigned *result)
{
    unsigned char header[40], keys[40];
    unsigned offset = 0, keylen = 0, transport = 0, i, hash = 2166136261u;
    int ports = 0;
    for (i = 0; i < 2 && (proto == 0x8100 || proto == 0x88a8); ++i) {
        if (!read(packet, offset, header, 4)) return 0;
        proto = ((unsigned)header[2] << 8) | header[3]; offset += 4;
    }
    if (proto == 0x8864) {
        if (!read(packet, offset, header, 8) || header[0] != 0x11 || header[1]) return 0;
        proto = ((unsigned)header[6] << 8) | header[7]; offset += 8;
        if (proto == 0x21) proto = 0x0800;
        else if (proto == 0x57) proto = 0x86dd;
        else return 0;
    }
    if (proto == 0x0800) {
        unsigned ihl;
        if (!read(packet, offset, header, 20) || header[0] >> 4 != 4) return 0;
        ihl = (header[0] & 15u) * 4; if (ihl < 20) return 0;
        for (i = 0; i < 8; ++i) keys[keylen++] = header[12+i];
        keys[keylen++] = header[9];
        ports = (header[9] == 6 || header[9] == 17) && !(header[6] & 0x3f) && !header[7];
        transport = offset + ihl;
    } else if (proto == 0x86dd) {
        if (!read(packet, offset, header, 40) || header[0] >> 4 != 6) return 0;
        for (i = 0; i < 32; ++i) keys[keylen++] = header[8+i];
        keys[keylen++] = header[6];
        /* Extension-header flows use address+next-header affinity. */
        ports = header[6] == 6 || header[6] == 17; transport = offset + 40;
    } else return 0;
    if (ports) {
        if (!read(packet, transport, header, 4)) return 0;
        for (i = 0; i < 4; ++i) keys[keylen++] = header[i];
    }
    for (i = 0; i < keylen; ++i) hash = (hash ^ keys[i]) * 16777619u;
    hash ^= hash >> 16; hash *= 0x85ebca6bu;
    hash ^= hash >> 13; hash *= 0xc2b2ae35u; hash ^= hash >> 16;
    *result = hash; return 1;
}
