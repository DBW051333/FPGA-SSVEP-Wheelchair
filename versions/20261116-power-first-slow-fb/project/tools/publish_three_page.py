"""Publish only this source-matched 2-second FBCCA build. No hardware access."""
from pathlib import Path
import hashlib, json, re, shutil, subprocess, sys, zipfile
from PIL import Image

P = Path(__file__).resolve().parents[1]
R = P.parent

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def main():
    build = json.loads((P/'build/gowin/status.json').read_text())
    sim = json.loads((P/'build/sim/status.json').read_text())
    assert build.get('accepted') and sim.get('passed')
    assert len(sim['tests']) == 31
    gate=json.loads((R/'validation/post_synthesis_page/result.json').read_text())
    assert gate['passed'] and gate['advances']==300
    assert sha(P/'build/gowin/impl/gwsynthesis/fusion_single_board.vg')==gate['synthesis_netlist_sha256']
    assert json.loads((R/'validation/rotation_pixel_comparison.json').read_text())['passed']
    assert json.loads((R/'validation/old_auto_prev_reproduction.json').read_text())['reproduced']
    for state in (build, sim):
        for name, digest in state['source_sha256'].items():
            assert sha(P/name) == digest, 'Changed since validation: '+name
    profile = json.loads((P/'assets/profile.json').read_text())
    assert profile['samples'] == 250 and profile['seconds'] == 2
    assert profile['frequencies'] == [7, 9, 11, 15, 17]
    baseline = json.loads((R/'baseline_sha256.json').read_text())
    preserved = ['src/cyton_daisy_rx.sv', 'src/qmath.sv', 'src/uart.sv',
                 'src/panel_reader.v', 'src/panel_status.sv', 'src/motion_link.sv',
                 'src/panel_key_link.sv', 'src/dac_pair_driver.v', 'src/tmds_tx.v',
                 'src/video_timing.v', 'constraints/fusion.cst', 'constraints/fusion.sdc', 'src/ssvep_engine.sv',
                 'src/ssvep_memory.sv', 'src/ssvep_live_kernel.sv', 'src/ssvep_live_frontend.sv',
                 'src/ssvep_stimulus.v', 'src/diagnostic_stream.sv', 'src/ssvep_profile.vh',
                 'assets/program.hex', 'assets/data.hex', 'assets/data_low.hex',
                 'assets/data_high.hex', 'assets/reference.hex', 'assets/profile.json']
    for name in preserved:
        assert sha(P/name) == baseline['project/'+name], name
    for script in ['check_interfaces.py', 'audit_reports.py']:
        subprocess.run([sys.executable, str(P/'tools'/script)], cwd=P, check=True)
    subprocess.run([sys.executable, '-m', 'unittest', 'test_tools', '-v'], cwd=R/'pc', check=True)

    validation = R/'validation'
    fixture = validation/'replay_fixture'
    fixture.mkdir(parents=True, exist_ok=True)
    stage = Path(sim['stage'])
    shutil.copy2(stage/'output/trial_diagnostic_wire.bin', fixture/'wire.bin')
    (fixture/'metadata.json').write_text(json.dumps(dict(target='up', scope='Synthetic UART RTL fixture; not measured EEG')))
    subprocess.run([sys.executable, str(R/'pc/replay.py'), str(fixture)], check=True)
    sys.path.insert(0, str(R/'pc'))
    from protocol import Decoder
    decoder = Decoder()
    records = decoder.feed((fixture/'wire.bin').read_bytes())
    assert not any(decoder.integrity(records).values())
    samples = [r for r in records if r['trial'] == 1 and 'sample' in r['events']]
    raw = bytes(int(v,16) for v in (P/'sim/fixtures/replay_bytes.hex').read_text().split())
    expected = []
    for i in range(66, len(raw), 66):
        packet = raw[i:i+33]
        expected.append([(int.from_bytes(packet[2+3*c:5+3*c], 'big', signed=True)*96000011+8388608)>>24 for c in range(4)])
    assert len(samples) == len(expected) == 437
    assert [r['raw_q8'] for r in samples] == expected
    assert [r['sample_sequence'] for r in samples] == list(range(437))
    comparison = json.loads((fixture/'comparison.json').read_text())['trials'][0]
    assert comparison['valid_comparison'] and comparison['python_result'] == 'up'
    assert comparison['fpga_end'][0]['display_code'] == 1
    error = max(r['max_score_difference'] for r in comparison['aligned_checks'])
    assert error < 1e-6
    overflow = Decoder()
    loss = overflow.feed((stage/'output/diagnostic_wire.bin').read_bytes())
    assert overflow.crc_errors == 0 and overflow.index_gaps > 0 and max(r['dropped'] for r in loss) > 0

    report = (P/'build/gowin/impl/pnr/fusion_single_board.rpt.txt').read_text()
    resources = {}
    for key in ['Logic', 'Register', 'BSRAM', 'DSP']:
        m = re.search(r'^\s*'+key+r'\s*\|\s*([\d.]+)/([\d.]+)', report, re.M)
        assert m, key
        resources[key] = dict(used=float(m[1]), total=float(m[2]))
        assert resources[key]['used'] <= resources[key]['total']
    previews = R/'previews'
    previews.mkdir(exist_ok=True)
    for i in range(6):
        Image.open(stage/f'output/dashboard_{i}.ppm').save(previews/f'dashboard_{i}.png')
    sheet = Image.new('RGB', (1280, 240))
    for i in range(3):
        im = Image.open(previews/f'dashboard_{i}.png')
        im.thumbnail((426,240))
        sheet.paste(im, (i*426,0))
    sheet.save(previews/'three_pages.png')
    dest = R/'烧录文件'
    dest.mkdir(exist_ok=True)
    source = P/'build/gowin/impl/pnr/fusion_single_board.fs'
    assert sha(source) == build['bitstream_sha256']
    target = dest/'融合五频_严格123循环_180度_FBCCA_2s.fs'
    shutil.copy2(source, target)
    acceptance = dict(accepted=True, bitstream_sha256=sha(target),
        physical_board_tested=False, hardware_programmed=False, rotation_degrees=180,
        page_sequence=[1,2,3,1], result_edge_consumption=True, recognition_unchanged=True,
        automatic_manual_page_inputs_enabled=False, synthesized_page_advances_checked=300,
        hardware_skip_cause_confirmed=False,
        baseline='改进工程_五频三页_翻页修正_旋转180_20261030',
        algorithm='FBCCA', window_seconds=2, window_samples=250, sampling_hz=125,
        history_samples=62, confirmations=3, hop_samples=[63,62], max_round_seconds=18,
        frequencies=[7,9,11,15,17], center_target_hz=17,
        pages=[['forward','backward','left','right','next_page'],
               ['power','horn','mute','next_page'],['speed_up','speed_down','SOS','next_page']],
        automatic_start=True, automatic_rounds=True, cooldown_seconds=1, action_ms=500,
        emotion_included=False, protocol=dict(version=2, bytes=104, baud=230400),
        simulation_tests=len(sim['tests']), python_tests=5, exact_score_windows=18,
        replay_samples=437, replay_samples_exact=True, replay_max_score_error=error,
        timing=build['timing_violated_endpoints'], resources=resources,
        source_sha256=build['source_sha256'], preserved_baseline_files=preserved)
    (dest/'验收清单.json').write_text(json.dumps(acceptance, ensure_ascii=False, indent=2), encoding='utf8')
    (dest/'SHA256.txt').write_text(sha(target)+'  '+target.name+'\n', encoding='utf8')
    for source, name in [(P/'build/gowin/status.json','build_status.json'),
                         (P/'build/sim/status.json','simulation_status.json'),
                         (P/'build/report_audit.json','report_audit.json')]:
        shutil.copy2(source, validation/name)
    for suffix in ['.tr','.rpt.txt','.pin.html']:
        shutil.copy2(P/('build/gowin/impl/pnr/fusion_single_board'+suffix), validation/('fusion_single_board'+suffix))
    excluded = {'build','__pycache__','captures','work'}
    files = [p for p in R.rglob('*') if p.is_file() and not any(x in excluded for x in p.relative_to(R).parts) and p.suffix not in {'.zip','.wlf'} and p.name != 'SHA256SUMS.json']
    (R/'SHA256SUMS.json').write_text(json.dumps({p.relative_to(R).as_posix():sha(p) for p in files}, ensure_ascii=False, indent=2), encoding='utf8')
    archive = R.parent/(R.name+'.zip')
    with zipfile.ZipFile(archive, 'w', zipfile.ZIP_DEFLATED) as z:
        for p in [*files, R/'SHA256SUMS.json']:
            z.write(p, R.name+'/'+p.relative_to(R).as_posix())
    with zipfile.ZipFile(archive) as z:
        assert z.testzip() is None
    print('PUBLISHED', target)
    print('RESOURCES', resources)
    print('SHA256', sha(target))

if __name__ == '__main__':
    main()
