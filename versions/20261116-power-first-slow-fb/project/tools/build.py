"""Fresh ASCII staging build; never programs hardware."""
import argparse,hashlib,json,re,shutil,subprocess,tempfile,stat,os
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
def copy_generated(source,destination):
 target=Path(destination)
 if target.exists():target.chmod(target.stat().st_mode|stat.S_IWRITE)
 return shutil.copyfile(source,destination)
def accept_build(stage,out,snapshot,tool):
 bit=stage/'impl/pnr/fusion_single_board.fs'
 report=stage/'impl/pnr/fusion_single_board.tr'
 if not bit.is_file() or not report.is_file():raise RuntimeError('Missing fresh bitstream/report')
 text=report.read_text(errors='replace');values={}
 for name in ['Setup','Hold']:
  match=re.search(r'Numbers of '+name+r' Violated Endpoints\s*>?\s*:?\s*(\d+)',text)
  if not match:raise RuntimeError('Missing timing summary: '+name)
  values[name]=int(match[1])
 if any(values.values()):raise RuntimeError('TIMING FAILED: '+str(values))
 for name,digest in snapshot.items():
  if hashlib.sha256((ROOT/name).read_bytes()).hexdigest()!=digest or hashlib.sha256((stage/name).read_bytes()).hexdigest()!=digest:
   raise RuntimeError('Inputs changed during build: '+name)
 shutil.copytree(stage/'impl',out/'impl',dirs_exist_ok=True,copy_function=copy_generated)
 result={'accepted':True,'tool':tool,'stage':str(stage),'timing_violated_endpoints':values,'bitstream_sha256':hashlib.sha256(bit.read_bytes()).hexdigest(),'source_sha256':snapshot,'scope':'Digital build only; not board tested'}
 (out/'status.json').write_text(json.dumps(result,indent=2))
 print('BUILD PASS',values,flush=True)
def main():
 import runpy,sys
 saved_hw_args=sys.argv
 try:
  for generator in ('generate_jacobi_rtl.py','generate_hardware_core.py'):
   sys.argv=[generator,'--check'];runpy.run_path(str(ROOT/'tools'/generator),run_name='__main__')
  runpy.run_path(str(ROOT/'tools/audit_dedicated_architecture.py'),run_name='__main__')
 finally:sys.argv=saved_hw_args
 saved_compact=sys.argv;sys.argv=['generate_compact_state.py','--check']
 try:runpy.run_path(str(ROOT/'tools/generate_compact_state.py'),run_name='__main__')
 finally:sys.argv=saved_compact
 saved=sys.argv;sys.argv=['generate_reference_dpb.py','--check']
 try:runpy.run_path(str(ROOT/'tools/generate_reference_dpb.py'),run_name='__main__')
 finally:sys.argv=saved
 ap=argparse.ArgumentParser();ap.add_argument('--gowin',default='C:/Gowin/Gowin_V1.9.12.03_x64/IDE/bin/gw_sh.exe');ap.add_argument('--output',type=Path,default=ROOT/'build/gowin');ap.add_argument('--phase',choices=['syn','pnr'],required=True);args=ap.parse_args()
 out=args.output.resolve();out.mkdir(parents=True,exist_ok=True)
 if args.phase=='pnr':
  previous=json.loads((out/'status.json').read_text())
  if not previous.get('synthesis_passed'):
   raise RuntimeError('Run synthesis and review resource use before placement')
  stage=Path(previous['stage'])
  snapshot=previous['source_sha256']
  for name,digest in snapshot.items():
   if hashlib.sha256((ROOT/name).read_bytes()).hexdigest()!=digest or hashlib.sha256((stage/name).read_bytes()).hexdigest()!=digest:
    raise RuntimeError('Inputs changed since synthesis: '+name)
  env=dict(os.environ,QIANSAI_GOWIN_PHASE='pnr')
  with (out/'pnr.log').open('w') as log:
   r=subprocess.run([args.gowin,'build.tcl'],cwd=stage,stdout=log,stderr=subprocess.STDOUT,env=env)
  if r.returncode:raise RuntimeError('Place and route failed: inspect pnr.log')
  accept_build(stage,out,snapshot,args.gowin);return 0
 stage=Path(tempfile.mkdtemp(prefix='fusion_'))
 if not str(stage).isascii():raise RuntimeError('TEMP must use ASCII path')
 snapshot={}
 for folder in ['src','assets','constraints']:
  shutil.copytree(ROOT/folder,stage/folder)
  for f in (ROOT/folder).rglob('*'):
   if f.is_file():snapshot[f.relative_to(ROOT).as_posix()]=hashlib.sha256(f.read_bytes()).hexdigest()
 for name in ['fusion.gprj','build.tcl']:
  shutil.copy2(ROOT/name,stage/name);snapshot[name]=hashlib.sha256((ROOT/name).read_bytes()).hexdigest()
 (out/'status.json').write_text(json.dumps({'accepted':False,'stage':str(stage),'source_sha256':snapshot},indent=2))
 print('BUILD',stage,flush=True)
 env=dict(os.environ,QIANSAI_GOWIN_PHASE='syn')
 with (out/'console.log').open('w') as log:
  r=subprocess.run([args.gowin,'build.tcl'],cwd=stage,stdout=log,stderr=subprocess.STDOUT,env=env)
 synth_report=stage/'impl/gwsynthesis/fusion_single_board_syn.rpt.html'
 netlist=stage/'impl/gwsynthesis/fusion_single_board.vg'
 if r.returncode or not synth_report.is_file() or not netlist.is_file():
  raise RuntimeError('Synthesis failed: inspect console.log')
 shutil.copyfile(synth_report,out/'synthesis.html')
 (out/'status.json').write_text(json.dumps({'accepted':False,'synthesis_passed':True,'stage':str(stage),'source_sha256':snapshot},indent=2))
 print('SYNTHESIS PASS',synth_report,flush=True)
 return 0
if __name__=='__main__':raise SystemExit(main())
