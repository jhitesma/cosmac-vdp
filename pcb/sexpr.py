"""Minimal S-expression reader/writer for KiCad files.

Atoms are str; quoted strings are Str (a str subclass) so they round-trip
with their quotes. Lists are Python lists."""
import re


class Str(str):
    pass


_TOK = re.compile(r'\s*(?:(\()|(\))|"((?:[^"\\]|\\.)*)"|([^\s()"]+))')


def parse(text):
    stack, cur = [], []
    pos = 0
    n = len(text)
    while pos < n:
        m = _TOK.match(text, pos)
        if not m:
            if text[pos:].strip() == '':
                break
            raise ValueError('bad s-expression at %d' % pos)
        pos = m.end()
        if m.group(1):
            stack.append(cur)
            cur = []
        elif m.group(2):
            done = cur
            cur = stack.pop()
            cur.append(done)
        elif m.group(3) is not None:
            cur.append(Str(m.group(3).replace('\\"', '"').replace('\\\\', '\\')))
        else:
            cur.append(m.group(4))
    return cur[0] if len(cur) == 1 else cur


def _atom(a):
    if isinstance(a, Str):
        return '"%s"' % a.replace('\\', '\\\\').replace('"', '\\"')
    if isinstance(a, float):
        s = ('%.4f' % a).rstrip('0').rstrip('.')
        return '0' if s in ('-0', '') else s
    return str(a)


def dump(x, indent=0):
    if not isinstance(x, list):
        return _atom(x)
    simple = all(not isinstance(e, list) for e in x)
    if simple or len(x) <= 2 and not any(isinstance(e, list) and any(isinstance(f, list) for f in e) for e in x):
        return '(' + ' '.join(dump(e, indent + 1) for e in x) + ')'
    head = []
    rest = list(x)
    while rest and not isinstance(rest[0], list):
        head.append(_atom(rest.pop(0)))
    pad = '\t' * (indent + 1)
    return '(' + ' '.join(head) + ''.join('\n' + pad + dump(e, indent + 1) for e in rest) + '\n' + '\t' * indent + ')'


def find(x, key):
    """First child list whose head is key."""
    for e in x:
        if isinstance(e, list) and e and e[0] == key:
            return e
    return None


def findall(x, key):
    return [e for e in x if isinstance(e, list) and e and e[0] == key]


def walk(x):
    yield x
    for e in x:
        if isinstance(e, list):
            yield from walk(e)
