"""Decode the HG633 factory-page fields; no vendor services or secret output."""
def recover(page):
    assert len(page)==2048, 'Factory page must be exactly 2048 bytes'
    def field(offset,maximum):
        raw=page[offset:offset+maximum]
        end=raw.find(b'\0')
        assert end>0, 'Missing/unterminated factory field'
        value=raw[:end]
        assert all(32<=b<=126 and b!=44 for b in value), 'Invalid factory field'
        return value
    field(0x108,32);field(0x1f8,32)
    first,second=field(0x128,64),field(0x218,64)
    assert 8<=len(first)<=63 and first==second, 'Factory key fields differ or invalid'
    return first
