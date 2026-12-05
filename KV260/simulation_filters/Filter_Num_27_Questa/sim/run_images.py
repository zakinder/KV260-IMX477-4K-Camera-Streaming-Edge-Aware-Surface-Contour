"""Windows Questa image regression. Only testbench output becomes an actual BMP."""
from pathlib import Path
from datetime import datetime, timezone
import argparse, json, hashlib, shutil, sys, traceback
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
import simulate as drv
from sim.reconstruction import reconstruct
from sim.stage_report import report
import io
import filecmp


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def now():
    return datetime.now(timezone.utc).isoformat()


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__)
    group = p.add_mutually_exclusive_group()
    group.add_argument('--all', action='store_true')
    group.add_argument('--pic', type=int, nargs='+', choices=range(1,13))
    p.add_argument('--sim', choices=['questa','verilator'], default='questa')
    p.add_argument('--seed', type=int, default=401)
    stalls = p.add_mutually_exclusive_group()
    stalls.add_argument('--no-stalls', action='store_true')
    stalls.add_argument('--check-stalls', action='store_true')
    p.add_argument('--require-artwork-exact', '--require-exact', action='store_true', help='also fail if original artwork differs')
    p.add_argument('--trace', action='store_true', help='Save aligned portrait stage streams and a per-stage scorecard')
    modes = p.add_mutually_exclusive_group()
    modes.add_argument('--baseline', action='store_true', help='Use upstream Filter 26 without reconstruction')
    modes.add_argument('--texture-aware', action='store_true', help='Experimental dark-texture band cleanup; uses separate goldens')
    a = p.parse_args(argv)
    revised = not (a.baseline or a.texture_aware)
    golden_dir = ROOT/('golden_texture' if a.texture_aware else 'golden')
    pics = a.pic or list(range(1,13))
    if len(set(pics)) != len(pics): p.error('Use distinct image numbers')
    if not -(2**31) <= a.seed < 2**31: p.error('Seed must be signed 32-bit')
    result = ROOT/'results'; result.mkdir(exist_ok=True)
    run_id = datetime.now(timezone.utc).strftime('run_%Y%m%dT%H%M%S_%fZ')
    state = dict(run_id=run_id, started_utc=now(), status='PREFLIGHT', requested=pics,
                 completed=[], simulator=a.sim, seed=a.seed, no_stalls=a.no_stalls,
                 check_stalls=a.check_stalls, mode='texture_aware' if a.texture_aware else ('reconstruction' if revised else 'baseline'), golden_match=None, artwork_match=None)
    status_path = result/'status.json'
    status_archive = ROOT/'build'/'previous_results'/run_id
    artrows=[]; goldrows=[]
    arttotal=dict.fromkeys(('pixels','exact_pixels','sum_abs','sum_sq','max_abs'),0)
    goldtotal=arttotal.copy()
    def save_status():
        tmp=status_path.with_suffix('.tmp'); tmp.write_text(json.dumps(state,indent=2)+'\n',encoding='utf-8'); tmp.replace(status_path)
    # Archive previous run's generated files, not user's unrelated data. Do this before writing new status.
    try:
        old = [f for f in result.iterdir() if f.is_file() and (f.name in {'status.json','comparison.csv','golden_comparison.csv'} or (f.name.startswith('PIC') and f.name.endswith('_filtered.bmp')))]
        if old:
            status_archive.mkdir(parents=True,exist_ok=False)
            for f in old: shutil.move(str(f),str(status_archive/f.name))
            print('Previous generated results archived:',status_archive,flush=True)
        save_status()
        selected=drv.indexed_inputs(ROOT/'images',pics)
        for name, source in selected:
            for path in (source, ROOT/'reference'/f'{name}_filtered.jpg', golden_dir/f'{name}_filtered.png'):
                with Image.open(path) as im:
                    if im.size != (2048,1152): raise ValueError(f'{path}: expected 2048x1152, got {im.size}')
        simulator=drv.select_simulator(a.sim)
        print('Simulator:', simulator, flush=True)
        state['status']='COMPILING'; save_status()
        command,cwd=drv.build(simulator,2048,1152,run_id=run_id, texture_aware=a.texture_aware, reconstruct=revised)
        state['build_directory']=str(Path('build')/simulator/('2048x1152_reconstruct' if revised else '2048x1152_texture' if a.texture_aware else '2048x1152')/run_id)
        state['status']='RUNNING';save_status()
        for name, source in selected:
            n=int(name[3:]); profile='low-key' if n==1 else 'chart' if n>=11 else 'portrait'
            state['current_picture']=n;save_status()
            print(f'\n===== {name} ({len(state["completed"])+1}/{len(pics)}) =====',flush=True)
            trace_dir = result/'traces'/run_id/name if a.trace and profile != 'chart' else None
            with Image.open(source) as original:
                output=drv.simulate(command,cwd,name,original,profile,a.seed,a.no_stalls,trace_dir)
                if a.check_stalls:
                    second_trace = trace_dir.with_name(name+'_continuous') if trace_dir else None
                    other=drv.simulate(command,cwd,name+'_continuous',original,profile,a.seed,True,second_trace)
                    if second_trace:
                        for filename in ('index.u16le','classifier.rgb','median.rgb','vote.rgb'):
                            if not filecmp.cmp(trace_dir/filename, second_trace/filename, shallow=False):
                                raise RuntimeError(f'{name}: stalls changed stage trace {filename}')
                    if other.tobytes()!=output.tobytes(): raise RuntimeError(f'{name}: stalls changed RGB output')
            output_path=result/f'{name}_filtered.bmp'
            drv.save_capture(output,output_path)
            # Reference and golden files are opened only after the RTL capture is complete (apart from preflight dimensions).
            ac=drv.compare(output,(ROOT/'reference'/f'{name}_filtered.jpg').read_bytes())
            golden_file = golden_dir/f'{name}_filtered.png'
            expectation = golden_file.read_bytes()
            if revised and profile != 'chart':
                with Image.open(golden_file) as baseline:
                    buf = io.BytesIO()
                    reconstruct(baseline).save(buf, format='PNG')
                    expectation = buf.getvalue()
            gc=drv.compare(output,expectation)
            if trace_dir is not None:
                report(trace_dir, output, ROOT/'reference'/f'{name}_filtered.jpg',
                       golden_file, ROOT/'rtl'/'matte_portrait_colors.mem')
                state.setdefault('traces', {})[name] = trace_dir.relative_to(ROOT).as_posix()
            ar=drv.metrics(name,profile,ac);gr=drv.metrics(name,profile,gc)
            artrows.append(ar);goldrows.append(gr);drv.accumulate(arttotal,ac);drv.accumulate(goldtotal,gc)
            drv.write_csv([*artrows,drv.metrics('ALL_COMPLETED','',arttotal)],result/'comparison.csv')
            drv.write_csv([*goldrows,drv.metrics('ALL_COMPLETED','',goldtotal)],result/'golden_comparison.csv')
            state['completed'].append(dict(pic=n,file=output_path.name,sha256=sha(output_path),pixels=ac['pixels'],artwork_exact_pct=ar['exact_percent'],artwork_mae=ar['rgb8_mae'],golden_exact_pct=gr['exact_percent'],golden_mismatches=gr['different_pixels']))
            save_status()
            print(f'{name}: actual vs artwork {ar["exact_percent"]}% exact, MAE {ar["rgb8_mae"]}; actual vs golden {gr["exact_percent"]}% exact',flush=True)
        state.pop('current_picture',None)
        state['golden_match']=goldtotal['exact_pixels']==goldtotal['pixels']
        state['artwork_match']=arttotal['exact_pixels']==arttotal['pixels']
        failed=not state['golden_match'] or (a.require_artwork_exact and not state['artwork_match'])
        state.update(status='COMPLETED_MISMATCH' if failed else 'COMPLETED',finished_utc=now(),exit_code=2 if failed else 0)
        save_status()
        print(f'\nCompleted {len(state["completed"])}/{len(pics)} images. Golden exact: {state["golden_match"]}; artwork exact: {state["artwork_match"]}. Reports: results/',flush=True)
        return state['exit_code']
    except (Exception,KeyboardInterrupt) as exc:
        state.update(status='INTERRUPTED' if isinstance(exc,KeyboardInterrupt) else 'BLOCKED' if state['status']=='PREFLIGHT' else 'FAILED',error=str(exc) or type(exc).__name__,finished_utc=now(),exit_code=3)
        save_status()
        print(f'RUN FAILED: {state["error"]}',file=sys.stderr,flush=True)
        return 3

if __name__=='__main__': sys.exit(main())
