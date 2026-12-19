#!/usr/bin/env python3
"""Rewrites Objective-C object subscripting (a[k], a[k]=v) into the equivalent method calls, so Foundation-only sources can be compiled and run with
GNUstep's gcc runtime on Linux (clang refuses subscripting there). Only used by the desktop tests; the shipped code is built by the real SDK."""
import re, sys
from pathlib import Path

def find_close(s, i):                      # s[i] == '[' -> index of matching ']'
    depth = 0; j = i; instr = False
    while j < len(s):
        c = s[j]
        if instr:
            if c == '\\': j += 1
            elif c == '"': instr = False
        elif c == '"': instr = True
        elif c == '[': depth += 1
        elif c == ']':
            depth -= 1
            if depth == 0: return j
        j += 1
    raise ValueError("unbalanced")

ARRAYS = {'lines', 'head'}            # object receivers with a non-literal subscript; every other [] without a @"key" is C and left alone
DICTS = {'all', 'components', 'doc'}

def is_subscript(s, i):
    if i == 0: return False
    p = s[i - 1]
    if s[i - 2:i] == '@' or p == '@': return False
    return p.isalnum() or p in '_])'

def rewrite(s):
    out = []; i = 0
    while i < len(s):
        c = s[i]
        if c == '"':                                   # copy string literal verbatim
            j = i + 1
            while s[j] != '"':
                j += 2 if s[j] == '\\' else 1
            out.append(s[i:j + 1]); i = j + 1; continue
        if c == "'" and i + 2 < len(s):
            j = s.index("'", i + 1 + (1 if s[i + 1] == '\\' else 0) + 1) if s[i+1]=='\\' else i + 2
            out.append(s[i:j + 1]); i = j + 1; continue
        if c == '/' and s[i:i + 2] == '//':
            j = s.find('\n', i); j = len(s) if j < 0 else j; out.append(s[i:j]); i = j; continue
        if c == '[' and is_subscript(s, i):
            # receiver = what we already emitted, back to the start of the expression (identifier/ ])/ casted paren chain)
            cur = ''.join(out); k = len(cur)
            ident = False
            while k > 0:
                ch = cur[k - 1]
                if ch.isalnum() or ch in '_.': k -= 1; ident = True
                elif ch == ')' and ident: break              # a cast in front of the receiver, not part of it
                elif ch in ')]':
                    d = 0; m = k - 1; op, cl = ('(', ')') if ch == ')' else ('[', ']')
                    while m >= 0:
                        if cur[m] == cl: d += 1
                        elif cur[m] == op:
                            d -= 1
                            if d == 0: break
                        m -= 1
                    k = m
                    if ch == ')' and k > 0 and (cur[k - 1].isalnum() or cur[k - 1] == '_'): continue   # function call args belong to the receiver
                    if ch == ')': break
                else: break
            receiver = cur[k:]; end = find_close(s, i); inner = rewrite(s[i + 1:end])
            if not (inner.lstrip().startswith('@"') or receiver in ARRAYS or receiver in DICTS):
                out.append(c); i += 1; continue
            after = s[end + 1:]
            m = re.match(r'\s*=(?!=)', after)
            out = [cur[:k]]
            if m:                                       # assignment: find end of statement
                j = end + 1 + m.end(); depth = 0; q = j; instr = False
                while True:
                    ch = s[q]
                    if instr:
                        if ch == '\\': q += 1
                        elif ch == '"': instr = False
                    elif ch == '"': instr = True
                    elif ch in '([{': depth += 1
                    elif ch in ')]}': depth -= 1
                    elif ch == ';' and depth == 0: break
                    q += 1
                value = rewrite(s[j:q]).strip()
                out.append(f'[{receiver} setObject:{value} forKey:{inner}]'); i = q; continue
            out.append(f'[{receiver} objectAtIndex:{inner}]' if receiver in ARRAYS or re.fullmatch(r'\s*\d+\s*', inner) else f'[{receiver} objectForKey:{inner}]'); i = end + 1; continue
        out.append(c); i += 1
    return ''.join(out)

if __name__ == '__main__':
    src, dst = sys.argv[1:3]; Path(dst).write_text(rewrite(Path(src).read_text()))
