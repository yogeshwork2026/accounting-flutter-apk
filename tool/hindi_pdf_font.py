#!/usr/bin/env python3
"""Round 170: the Hindi PDF fonts.

package:pdf draws text letter by letter (no OpenType shaping), so Hindi matras and conjuncts come out broken. This
tool shapes every Hindi word of lib/core/print_hi.dart with HarfBuzz (Noto Sans Devanagari, Regular and Bold) and
writes:
  assets/fonts/HindiPdf-Regular.ttf, assets/fonts/HindiPdf-Bold.ttf
      each Hindi word as ONE composite glyph (its HarfBuzz glyphs at their HarfBuzz positions, the word's width as
      advance) under a private-use code (U+E400 up; Inter, the PDF's main font, has nothing there)
  lib/core/print_hi_glyphs.dart
      const HI_GLYPHS = {'<Hindi word>': '<private codes>', ...}
Both weights use the same code for a word, so one table serves regular and bold.

Run from the app folder after changing a Hindi word:  python3 tool/hindi_pdf_font.py
Needs: pip install uharfbuzz fonttools
"""
import os
import re
import sys

import uharfbuzz as hb
from fontTools import subset
from fontTools.ttLib import TTFont, newTable
from fontTools.ttLib.tables._c_m_a_p import cmap_format_4
from fontTools.ttLib.tables._g_l_y_f import Glyph, GlyphComponent

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, 'tool', 'fonts')
WEIGHTS = ['Regular', 'Bold']
PUA = 0xE400
PUA_END = 0xEDFF

DEVA = re.compile('[\u0900-\u097F\u200C\u200D]+')


def words():
    text = open(os.path.join(ROOT, 'lib', 'core', 'print_hi.dart'), encoding='utf-8').read()
    return sorted(set(DEVA.findall(text)))


def shape(path, ws):
    blob = hb.Blob.from_file_path(path)
    face = hb.Face(blob)
    font = hb.Font(face)
    names = TTFont(path).getGlyphOrder()
    out = {}
    for w in ws:
        buf = hb.Buffer()
        buf.add_str(w)
        buf.direction = 'ltr'
        buf.script = 'Deva'
        buf.language = 'hi'
        hb.shape(font, buf, {})
        out[w] = [(names[i.codepoint], p.x_advance, p.x_offset, p.y_offset) for i, p in zip(buf.glyph_infos, buf.glyph_positions)]
        if any(g[0] == '.notdef' for g in out[w]):
            sys.exit(f'{os.path.basename(path)} has no glyph for a letter of "{w}"')
    return out


def main():
    ws = words()
    shaped = {wt: shape(os.path.join(SRC, f'NotoSansDevanagari-{wt}.ttf'), ws) for wt in WEIGHTS}
    # one code per word: the word's glyphs, each at its HarfBuzz position, make one composite glyph (so a zero-width
    # mark never stands alone, and Regular and Bold may shape a word differently)
    codes = {w: PUA + i for i, w in enumerate(ws)}
    if PUA + len(ws) - 1 > PUA_END:
        sys.exit('too many words for the private range')
    table = {w: chr(c) for w, c in codes.items()}
    print(f'{len(ws)} words')

    for wt in WEIGHTS:
        f = TTFont(os.path.join(SRC, f'NotoSansDevanagari-{wt}.ttf'))
        glyf, hmtx = f['glyf'], f['hmtx']
        order = list(f.getGlyphOrder())
        cmap = {}
        new = []
        for w, code in codes.items():
            name = f'hp{code:04X}'
            g = Glyph()
            g.numberOfContours = -1
            g.components = []
            pen = 0
            for base, adv, xo, yo in shaped[wt][w]:
                if glyf[base].numberOfContours != 0:
                    c = GlyphComponent()
                    c.glyphName = base
                    c.x, c.y = pen + xo, yo
                    c.flags = 0x0002 | 0x0004  # ARGS_ARE_XY_VALUES | ROUND_XY_TO_GRID
                    g.components.append(c)
                pen += adv
            glyf.glyphs[name] = g
            order.append(name)
            new.append(name)
            cmap[code] = name
            hmtx.metrics[name] = (pen, 0)
        f.setGlyphOrder(order)
        glyf.glyphOrder = order
        for name in new:
            g = glyf[name]
            g.recalcBounds(glyf)
            hmtx.metrics[name] = (hmtx.metrics[name][0], g.xMin)
        sub = cmap_format_4(4)
        sub.platformID, sub.platEncID, sub.language = 3, 1, 0
        sub.cmap = cmap
        uni = cmap_format_4(4)
        uni.platformID, uni.platEncID, uni.language = 0, 3, 0
        uni.cmap = dict(cmap)
        t = newTable('cmap')
        t.tableVersion = 0
        t.tables = [uni, sub]
        f['cmap'] = t
        for tag in ('GSUB', 'GPOS', 'GDEF'):
            if tag in f:
                del f[tag]
        # keep only the new glyphs (and the outlines they use)
        o = subset.Options()
        o.glyph_names = True
        o.notdef_outline = True
        o.hinting = False
        o.layout_features = []
        o.name_IDs = ['*']
        o.drop_tables += ['GSUB', 'GPOS', 'GDEF', 'DSIG']
        s = subset.Subsetter(o)
        s.populate(glyphs=new)
        s.subset(f)
        for rec in f['name'].names:
            if rec.nameID in (1, 4, 16):
                rec.string = f'HindiPdf {wt}' if rec.nameID == 4 else 'HindiPdf'
            elif rec.nameID == 6:
                rec.string = f'HindiPdf-{wt}'
        out = os.path.join(ROOT, 'assets', 'fonts', f'HindiPdf-{wt}.ttf')
        f.save(out)
        print('wrote', os.path.relpath(out, ROOT), os.path.getsize(out), 'bytes')

    lines = [
        '// GENERATED by tool/hindi_pdf_font.py from lib/core/print_hi.dart - do not edit by hand.',
        '// Each Hindi word -> its glyphs in assets/fonts/HindiPdf-Regular.ttf / HindiPdf-Bold.ttf (shaped by HarfBuzz).',
        '// ignore_for_file: constant_identifier_names',
        'const HI_GLYPHS = <String, String>{',
    ]
    for w in ws:
        esc = ''.join(f'\\u{{{ord(ch):X}}}' for ch in table[w])
        lines.append(f"  '{w}': '{esc}',")
    lines.append('};')
    out = os.path.join(ROOT, 'lib', 'core', 'print_hi_glyphs.dart')
    open(out, 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
    print('wrote', os.path.relpath(out, ROOT))


if __name__ == '__main__':
    main()
