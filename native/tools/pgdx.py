"""Decode the .pgdx files of pogodives.com: every win, tie and loss (CORE) and
every exact battle score (SCORES) of a dive. Needs numpy.

The contract is docs/meta_export_format.md in gopvpsim. Every check that it
asks of a decoder is made here; a file that fails one raises PgdxError.
"""
import json
import struct
import zlib

import numpy as np

DTYPES = {'u8': '<u1', 'u16': '<u2', 'i16': '<i2', 'u32': '<u4', 'f64': '<f8'}
COLUMNS = ('atk_iv', 'def_iv', 'hp_iv', 'level_x2', 'cp', 'hp', 'atk', 'def',
           'raw_atk', 'sp_rank')
ORDER_KEYS = [None, 'dah', 'adh', 'dha', 'hda', 'ahd']
# Header fields that a CORE file and its SCORES file do not share.
OWN_FIELDS = {'format', 'kind', 'sections', 'data_bytes'}
SCORES_FIELDS = {'core_file', 'core_header_crc32', 'order_keys', 'codes',
                 'decoded_scores_crc32'}
CORE_FIELDS = {'opponents', 'references'}
AS_REFERENCE = 0xFFFF


class PgdxError(Exception):
    pass


def require(condition, problem):
    if not condition:
        raise PgdxError(problem)


def aligned(offset):
    return (offset + 7) // 8 * 8


def inflate(stored, size, what):
    stream = zlib.decompressobj()
    try:
        raw = stream.decompress(stored) + stream.flush()
    except zlib.error as error:
        raise PgdxError(f'{what}: {error}') from None
    require(stream.eof and not stream.unused_data and len(raw) == size,
            f'{what}: wrong length')
    return raw


def pack(header, sections):
    """A container. sections: [(name, dtype, shape, bytes)]"""
    table, data = [], b''
    for name, dtype, shape, raw in sections:
        stored = zlib.compress(raw, 9)
        table.append({'name': name, 'dtype': dtype, 'shape': list(shape),
                      'offset': len(data), 'stored_bytes': len(stored),
                      'raw_bytes': len(raw), 'crc32': zlib.crc32(raw)})
        data += stored
        data += bytes(aligned(len(data)) - len(data))
    text = json.dumps({**header, 'sections': table, 'data_bytes': len(data)},
                      separators=(',', ':'), ensure_ascii=True,
                      allow_nan=False).encode('ascii')
    stored = zlib.compress(text, 9)
    head = b'PGDX' + struct.pack('<IIII', 1, len(stored), len(text),
                                 zlib.crc32(text)) + stored
    head += bytes(aligned(len(head)) - len(head))
    return head + data + struct.pack('<I', len(head) + len(data) + 8) + b'PEND'


def unpack(content):
    """(header, {section name: its entry and bytes}, header CRC32)"""
    size = len(content)
    require(size >= 28 and content[:4] == b'PGDX', 'not a .pgdx file')
    require(content[-4:] == b'PEND'
            and struct.unpack_from('<I', content, size - 8)[0] == size,
            'truncated')
    version, stored, raw, crc = struct.unpack_from('<IIII', content, 4)
    require(version == 1, f'container version {version}')
    end = size - 8
    require(20 + stored <= end, 'header too long')
    text = inflate(content[20:20 + stored], raw, 'header')
    require(zlib.crc32(text) == crc, 'header CRC32')
    header = json.loads(text)
    start = aligned(20 + stored)
    require(start + header['data_bytes'] == end, 'data length')
    sections, position = {}, 20 + stored
    for entry in sorted(header['sections'], key=lambda s: s['offset']):
        name, first = entry['name'], start + entry['offset']
        last = first + entry['stored_bytes']
        require(position <= first <= last <= end, f'{name}: out of bounds')
        require(not any(content[position:first]), 'non-zero padding')
        data = inflate(content[first:last], entry['raw_bytes'], name)
        require(zlib.crc32(data) == entry['crc32'], f'{name}: CRC32')
        sections[name] = entry, data
        position = last
    require(not any(content[position:end]), 'non-zero padding')
    return header, sections, crc


def array(sections, name, dtype, shape):
    require(name in sections, f'no section {name}')
    entry, raw = sections[name]
    require((entry['dtype'], entry['shape']) == (dtype, list(shape)),
            f'{name}: {entry["dtype"]} {entry["shape"]}')
    if dtype != 'bits':
        require(len(raw) == np.dtype(DTYPES[dtype]).itemsize
                * int(np.prod(shape)), f'{name}: length')
        return np.frombuffer(raw, DTYPES[dtype]).reshape(shape)
    row = (shape[-1] + 7) // 8
    require(len(raw) == int(np.prod(shape[:-1])) * row, f'{name}: length')
    bits = np.unpackbits(np.frombuffer(raw, np.uint8).reshape(-1, row), axis=1)
    require(not bits[:, shape[-1]:].any(), f'{name}: non-zero padding bits')
    return bits[:, :shape[-1]].reshape(shape)


def check_format(header, name):
    require((header['format'], header['version']) == (name, 2),
            f'{header["format"]} version {header["version"]}, not {name} 2')


def read_core(content):
    """{'header', 'crc', 'spreads': {column: array}, 'classes':
    u8[mode][opponent][scenario][spread], 0 loss, 1 tie, 2 win}"""
    header, sections, crc = unpack(content)
    check_format(header, 'pgdx-core')
    count, modes, opponents, scenarios = (
        header['n_' + k] for k in ('spreads', 'modes', 'opponents',
                                   'scenarios'))
    require(len(header['modes']) == modes
            and len(header['scenarios']) == scenarios
            and len(header['opponents']) == opponents
            and [o['name'] for o in header['opponents']]
            == header['opponent_names'], 'counts')
    require([m['index'] for m in header['modes']] == list(range(modes))
            and [s['index'] for s in header['scenarios']]
            == list(range(scenarios)), 'indices')
    kinds = {'cp': 'u16', 'hp': 'u16', 'sp_rank': 'u16', 'atk': 'f64',
             'def': 'f64', 'raw_atk': 'f64'}
    spreads = {c: array(sections, 'spread.' + c, kinds.get(c, 'u8'), [count])
               for c in COLUMNS}
    bits = array(sections, 'outcomes', 'bits',
                 [opponents, scenarios, 2, modes, count])
    array(sections, 'ref_scores', 'i16',
          [len(header['references']), modes, opponents, scenarios])
    win, not_loss = (bits[:, :, plane].transpose(2, 0, 1, 3)
                     for plane in (0, 1))
    require(not (win > not_loss).any(), 'a win that is also a loss')
    return {'header': header, 'crc': crc, 'spreads': spreads,
            'classes': win + not_loss}


def score(codes, own_hp, opponent_hp):
    """The scores that the outcome codes stand for."""
    kind, value = codes >> 12, (codes & 0xFFF).astype(np.int64)
    require(not (kind > 3).any() and not value[kind == 0].any(),
            'an invalid outcome code')
    win = np.floor(500 * opponent_hp / opponent_hp
                   + 500 * (own_hp - value) / own_hp)
    loss = np.floor(500 * value / opponent_hp + 500 * 0 / own_hp)
    return np.choose(kind, [500, win, loss, value]).astype(np.int64)


def read_scores(content, core):
    """i16[mode][opponent][scenario][spread], exact. `core` is what read_core
    gives for the CORE file that this one belongs to.
    """
    header, sections, _ = unpack(content)
    check_format(header, 'pgdx-scores')
    require(header['core_header_crc32'] == core['crc'], 'another CORE file')
    ours = header.keys() - OWN_FIELDS - SCORES_FIELDS
    theirs = core['header'].keys() - OWN_FIELDS - CORE_FIELDS
    require(ours == theirs, f'other header fields: {sorted(ours ^ theirs)}')
    for key in ours:
        require(header[key] == core['header'][key], f'other {key} than CORE')
    require(header['order_keys'] == ORDER_KEYS, 'unknown orders')
    count, modes = header['n_spreads'], header['modes']
    opponents, scenarios = header['n_opponents'], header['n_scenarios']
    cells = opponents * scenarios
    names = [mode['name'] for mode in modes]
    require([c['mode'] for c in header['codes']] == names, 'codes table')

    require('codes' in sections and sections['codes'][0]['dtype'] == 'gpxr',
            'no section codes')
    body, position = sections['codes'][1], 0

    def take(count, dtype):
        nonlocal position
        size = count * np.dtype(dtype).itemsize
        require(position + size <= len(body), 'codes end early')
        values = np.frombuffer(body, dtype, count, position)
        position += size
        return values

    heads = []
    for _ in modes:
        kinds = take(cells, '<u1')
        sizes = take(cells, '<u1').astype(int) + 1
        require(not (kinds & 0xF0).any()
                and not ((kinds & 7) >= len(ORDER_KEYS)).any(), 'cell kind')
        starts = np.concatenate([[0], np.cumsum(sizes)])
        heads.append((kinds, sizes, starts, take(int(starts[-1]), '<u2')))
    streams = {}
    for cell in range(cells):
        for mode, (_, sizes, _, _) in enumerate(heads):
            if sizes[cell] > 1:
                streams[mode, cell] = take(count, '<u1')
    require(position == len(body), 'codes go on after the last stream')

    spreads = core['spreads']
    column = {'a': spreads['atk'], 'd': spreads['def'], 'h': spreads['hp']}
    # lexsort is stable and its last key comes first.
    orders = [np.arange(count)] + [
        np.lexsort([column[k] for k in reversed(keys)])
        for keys in ORDER_KEYS[1:]]
    own_hp = spreads['hp'].astype(np.int64)
    codes = np.empty((len(modes), cells, count), np.uint16)
    scores = np.empty((len(modes), cells, count), '<i2')
    for mode, (kinds, sizes, starts, palette) in enumerate(heads):
        for cell in range(cells):
            colors = palette[starts[cell]:starts[cell + 1]]
            if sizes[cell] == 1:
                codes[mode, cell] = colors[0]
                continue
            values = streams[mode, cell]
            if kinds[cell] & 8:
                values = np.cumsum(values, dtype=np.uint8)
            require(values.max() < sizes[cell], 'palette index')
            codes[mode, cell, orders[kinds[cell] & 7]] = colors[values]
        reference = header['codes'][mode]['ref']
        if reference is not None:
            require(reference in names[:mode], 'reference to a later mode')
            same = codes[mode] == AS_REFERENCE
            codes[mode][same] = codes[names.index(reference)][same]
        ivs = modes[mode]['opp_iv_setting']
        opponent_hp = np.repeat(np.array(
            [o['by_iv_setting'][ivs]['hp'] for o in core['header']['opponents']],
            np.int64), scenarios)
        scores[mode] = score(codes[mode], own_hp, opponent_hp[:, None])
    require(zlib.crc32(scores.tobytes()) == header['decoded_scores_crc32'],
            'decoded scores CRC32')
    scores = scores.reshape(len(modes), opponents, scenarios, count)
    require(scores.min() >= 0 and scores.max() <= 1000, 'a score out of range')
    require(np.array_equal(np.sign(scores - 500) + 1, core['classes']),
            'a score of another class than in CORE')
    return scores
