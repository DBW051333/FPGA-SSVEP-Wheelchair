"""Run source-snapshotted RTL regression in a fresh ASCII directory."""
import argparse,hashlib,json,shutil,subprocess,tempfile,time
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
TESTS=[('tb_panel_fix', 'PANEL FIX PASS'), ('tb_uart_recovery', 'UART RECOVERY PASS'), ('tb_attention_welch', 'ATTENTION WELCH PASS'), ('tb_continuous_links', 'CONTINUOUS LINKS PASS'), ('tb_periodic_product', 'PERIODIC PRODUCT PASS'), ('tb_profile', 'COMPUTE PASS'), ('tb_divider_exact', 'DIVIDER EXACT PASS'), ('tb_batch_sos', 'BATCH SOS PASS'), ('tb_matrix_hardware', 'MATRIX HARDWARE PASS'), ('tb_tensor_ram', 'TENSOR RAM PASS'), ('tb_compute', 'COMPUTE PASS'), ('tb_attention_equivalence', 'ATTENTION EQUIVALENCE PASS'), ('tb_typed_state', 'TYPED STATE PASS'), ('tb_reference_dpb', 'REFERENCE DPB PASS'), ('tb_shared_uart', 'SHARED UART PASS'), ('tb_ram_compact', 'COMPACT RAM PASS'), ('tb_emotion_core', 'EMOTION CORE PASS'), ('tb_emotion_rx8', 'EMOTION RX8 PASS'), ('tb_brainflow_rx', 'BRAINFLOW RX PASS'), ('tb_continuous_eeg', 'CONTINUOUS EEG PASS'), ('tb_page_router', 'PAGE ROUTER PASS'), ('tb_startup_handshake', 'STARTUP HANDSHAKE PASS'), ('tb_status_cdc', 'STATUS CDC PASS'), ('tb_dac_pair', 'PASS: 16 combinations')]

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
 runpy.run_path(str(ROOT/'tools/check_emotion_fixtures.py'),run_name='__main__')
 saved=sys.argv;sys.argv=['generate_reference_dpb.py','--check']
 try:runpy.run_path(str(ROOT/'tools/generate_reference_dpb.py'),run_name='__main__')
 finally:sys.argv=saved
 ap=argparse.ArgumentParser();ap.add_argument('--modelsim',default='C:/modeltech64_10.6d/win64');ap.add_argument('--gowin',default='C:/Gowin/Gowin_V1.9.12.03_x64/IDE');ap.add_argument('--tests',nargs='*');a=ap.parse_args()
 model=Path(a.modelsim);out=ROOT/'build/sim';out.mkdir(parents=True,exist_ok=True)
 stage=Path(tempfile.mkdtemp(prefix='fusion_sim_'));snapshot={}
 for folder in ['src','assets','sim']:
  shutil.copytree(ROOT/folder,stage/folder)
  for f in (ROOT/folder).rglob('*'):
   if f.is_file():snapshot[f.relative_to(ROOT).as_posix()]=hashlib.sha256(f.read_bytes()).hexdigest()
 (stage/'output').mkdir()
 def run(exe,args,log,timeout=1800):
  with (out/log).open('w') as f:r=subprocess.run([str(model/exe),*map(str,args)],cwd=stage,stdout=f,stderr=subprocess.STDOUT,timeout=timeout)
  text=(out/log).read_text(errors='replace')
  if r.returncode or '** Error' in text or '** Fatal' in text:raise RuntimeError(log+'\n'+text[-1800:])
  return text
 run('vlib.exe',['work'],'vlib.log');run('vmap.exe',['-c'],'vmap.log')
 sources=sorted((stage/'src').glob('*.v'))+sorted((stage/'src').glob('*.sv'))+sorted((stage/'sim').glob('*.sv'))
 run('vlog.exe',['+define+SIM','+incdir+src','-sv',Path(a.gowin)/'simlib/gw5a/prim_sim.v',*sources],'compile.log')
 if a.tests:
  unknown=set(a.tests)-{n for n,m in TESTS}
  if unknown:raise ValueError('Unknown tests: '+str(sorted(unknown)))
 tests=[(n,m) for n,m in TESTS if not a.tests or n in a.tests];results=[]
 (out/'status.json').write_text(json.dumps({'passed':False,'stage':str(stage)},indent=2))
 for name,marker in tests:
  print('RUN',name,flush=True);start=time.time()
  try:text=run('vsim.exe',['-c','-l',f'output/{name}.log','-wlf',f'output/{name}.wlf','-do',f'vsim -voptargs=+acc -onfinish exit work.{name}; run -all'],name+'.log')
  except Exception as exc:
   (out/'status.json').write_text(json.dumps({'passed':False,'tests':results,'failed_test':name,'error':str(exc),'source_sha256':snapshot,'stage':str(stage)},indent=2))
   raise
  if marker not in text:raise RuntimeError('Missing PASS '+name)
  results.append({'test':name,'passed':True,'seconds':time.time()-start});print('PASS',name,flush=True)
  (out/'status.json').write_text(json.dumps({'passed':False,'tests':results,'source_sha256':snapshot,'stage':str(stage),'scope':'Partial run; remaining tests pending'},indent=2))
 for name,digest in snapshot.items():
  if hashlib.sha256((ROOT/name).read_bytes()).hexdigest()!=digest:raise RuntimeError('Inputs changed during simulation: '+name)
 (out/'status.json').write_text(json.dumps({'passed':True,'tests':results,'source_sha256':snapshot,'stage':str(stage),'scope':'RTL only, no physical validation'},indent=2))
 print('SIMULATION PASS',len(results),flush=True)
if __name__=='__main__':main()


