"""Check final physical pins and active timing exceptions against source."""
from pathlib import Path
from html import unescape
import hashlib,json,re
ROOT=Path(__file__).resolve().parents[1]
def main():
 out=ROOT/'build/gowin';state=json.loads((out/'status.json').read_text())
 assert state.get('accepted'),'Build not accepted'
 report=(out/'impl/pnr/fusion_single_board.tr').read_text(errors='replace')
 pins=(out/'impl/pnr/fusion_single_board.pin.html').read_text(errors='replace')
 mapped={}
 for row in re.findall(r'<tr[^>]*>(.*?)</tr>',pins,re.S|re.I):
  cells=[unescape(re.sub('<[^>]+>','',x)).strip() for x in re.findall(r'<td[^>]*>(.*?)</td>',row,re.S|re.I)]
  if len(cells)>4:mapped[cells[0]]=cells
 expected=dict(re.findall(r'IO_LOC\s+"([^"]+)"\s+(\w+);',(ROOT/'constraints/fusion.cst').read_text()))
 for name,pad in expected.items():
  assert name in mapped,'Missing physical port '+name
  assert any(re.search(r'\b'+re.escape(pad)+r'\b',v) for v in mapped[name][2:4]),(name,pad,mapped[name])
 section=report.split('3.8 Timing Constraints Report')[-1]
 active=[]
 for line in (ROOT/'constraints/fusion.sdc').read_text().splitlines():
  if line.startswith(('set_','create_')):
   found=[x for x in section.splitlines() if line in x]
   assert found and any('Actived' in x for x in found),'Inactive or missing constraint: '+line
   active.append(line)
 for name in ['Recovery','Removal']:
  matches=list(re.finditer(r'3\.1\.\d '+name+r' Paths Table\s*(.*?)(?=3\.\d)',report,re.S))
  assert matches,'Missing '+name
  m=matches[-1]
  rows=re.findall(r'^\s*\d+\s+(-?\d+\.\d+)\s',m[1],re.M)
  assert rows or 'No' in m[1],'Missing path results: '+name
  assert not any(float(v)<0 for v in rows),'Negative '+name+' slack'
 pulse=report.split('3.2 Minimum Pulse Width Table')[-1].split('3.3 Timing Report')[0]
 assert not any(float(v)<0 for v in re.findall(r'^\s*\d+\s+(-?\d+\.\d+)\s',pulse,re.M)),'Negative pulse width'
 result={'passed':True,'physical_ports_checked':len(expected),'active_constraints':len(active),'timing_report_sha256':hashlib.sha256(report.encode()).hexdigest(),'scope':'Report audit, not electrical or board validation'}
 (ROOT/'build/report_audit.json').write_text(json.dumps(result,indent=2))
 print('REPORT AUDIT PASS:',len(expected),'physical ports;',len(active),'active timing constraints; recovery/removal/pulse tables nonnegative')
if __name__=='__main__':main()
