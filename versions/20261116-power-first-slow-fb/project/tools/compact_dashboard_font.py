"""Pack only displayed glyphs; preserve the original assets for regression."""
from pathlib import Path
import hashlib,json
ROOT=Path(__file__).resolve().parents[1]

def main():
    assets=ROOT/'assets'
    text=[int(v,16) for v in (assets/'dashboard_text.hex').read_text().split()]
    font=[int(v,16) for v in (assets/'status_font.hex').read_text().split()]
    assert len(font)==4096 and len(text)==2048
    used=list(range(32))+sorted(set(text)-set(range(32)))
    assert len(used)<=160,'More glyphs require increasing the upper ROM bank'
    assert max(used)<256
    mapping={old:i for i,old in enumerate(used)}
    compact=[v for idx in used for v in font[idx*16:idx*16+16]]
    compact+=[0]*(2560-len(compact))
    (assets/'status_font_compact_low.hex').write_text(''.join(f'{v:04x}\n' for v in compact[:2048]))
    (assets/'status_font_compact_high.hex').write_text(''.join(f'{v:04x}\n' for v in compact[2048:]))
    (assets/'dashboard_text_compact.hex').write_text(''.join(f'{mapping[v]:02x}\n' for v in text))
    manifest=dict(glyph_count=len(used),old_indices=used,old_to_new=mapping,
                  original_font_sha256=hashlib.sha256((assets/'status_font.hex').read_bytes()).hexdigest(),
                  direct_codes_preserved=list(range(32)))
    (assets/'font_compaction_manifest.json').write_text(json.dumps(manifest,indent=2))
    print('Compacted glyphs:',len(used))

if __name__=='__main__':main()
