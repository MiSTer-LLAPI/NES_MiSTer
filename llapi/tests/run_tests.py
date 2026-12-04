#!/usr/bin/env python3
"""Simulate production LLAPI RTL and literal NES top-level input/serial blocks."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
BASE = '153f7f5877cecd36643c9663056297cbc3d2131a'
MIGRATION_BASE = '6a535b98f34990088b25867ca01c55ba1e2d1a11'


def segment(text, first, last):
    begin = text.index(first)
    return text[begin:text.index(last, begin)]


def harnesses():
    top = (ROOT / 'NES.sv').read_text()
    shared = '''input wire clk, RESET, reset_nes,
input wire [127:0] status,
input wire [23:0] joyA, joyB, joyC, joyD,
input wire [7:0] pdl_usb[4],
input wire [2:0] joypad_out, input wire [1:0] joypad_clock,
input wire piano, raw_serial, mic, lightgun_en, trigger, light,
input wire [8:0] uart_data
'''
    pads = segment(top, 'reg  [23:0] joypad_bits', 'wire mic_button')
    swap = re.search(r'^wire joy_swap = .*$', top, re.M).group() + '\n'
    serial = segment(top, 'reg [7:0] paddle = 0;', '// Loader')
    llapi = segment(top, '//////////////////   LLAPI', '//////////////////  END LLAPI')
    full = '''module nes_input_harness (
input wire CLK_50M, OSD_STATUS, clock_locked,
input wire [6:0] USER_IN, output wire [6:0] USER_OUT,
''' + shared + ');\n' + swap + pads + llapi + serial + '\nendmodule\n'
    mapping = '''module nes_mapping_harness (
input wire use_llapi, use_llapi2,
input wire [7:0] llapi_type, llapi_type2,
input wire [31:0] llapi_buttons, llapi_buttons2,
input wire [71:0] llapi_analog, llapi_analog2,
''' + shared + ''');
reg [4:0] joypad1_data, joypad2_data;
''' + swap + pads
    mapping += segment(top, 'wire [7:0] joy_ll_a,', '// USER_IO: P1')
    mapping += segment(top, 'always @* begin\n    joypad1_data', '//////////////////  END LLAPI')
    mapping += serial + '\nendmodule\n'
    return full + mapping


def preserved_baseline():
    top = (ROOT / 'NES.sv').read_text()
    old = subprocess.check_output(['git', 'show', BASE + ':NES.sv'], cwd=ROOT, text=True)
    checks = {
        'menu': ('parameter CONF_STR = {', '\nwire [23:0] joyA,'),
        'clock_configuration': ('wire clock_locked;', '\nreg [7:0] download_reset_cnt;'),
        'serial_and_fourscore': ('always @(posedge clk) begin\n\tif (reset_nes)', '\n// Loader'),
        'usb_special_inputs': ('wire mic_button', '//////////////////   LLAPI'),
        'savestate_path': ('savestate_ui savestate_ui', '\nendmodule'),
    }
    for label, (first, last) in checks.items():
        if segment(top, first, last) != segment(old, first, last):
            raise SystemExit('Unexpected modification of preserved block: ' + label)
    for filename in ['NES.sdc', 'NES.qsf', 'NES_Q13.qsf', 'rtl/pll.v', 'sys/sys_top.sdc']:
        original = subprocess.check_output(['git', 'show', BASE + ':' + filename], cwd=ROOT)
        if original != (ROOT / filename).read_bytes():
            raise SystemExit('Unexpected modification of clock/build file: ' + filename)
    driver = ROOT / 'llapi/rtl/llapi_protocol.sv'
    assert hashlib.sha256(driver.read_bytes()).hexdigest() == 'e25b23648bab350b452ddf95bc0c02bc0d53407a7751d3ca95de125f6c5de88a', 'Noncanonical Enhanced1.2 engine'
    assert hashlib.sha256((ROOT / 'llapi/rtl/llapi_controller_port.sv').read_bytes()).hexdigest() == 'c049811ae75104598d4872e109aef84447cbd41024aec600795968194fb48e75', 'Unexpected controller adapter change'
    assert not (ROOT / 'rtl/llapi.sv').exists(), 'Legacy driver must not shadow Enhanced1.2'
    for port in (0, 1):
        instance = 'llapi2' if port else 'llapi'
        assert f'llapi_controller_port #(.EXTENDED_POLL_ACK({1-port})) {instance}' in top
    assert '.fast(' not in top, 'Enhanced1.2 uses immediate repoll, not the legacy fast input'
    for config in list(ROOT.rglob('*.qsf')) + list(ROOT.rglob('*.qip')):
        assert not re.search(r'SYSTEMVERILOG_FILE\s+rtl/llapi\.sv', config.read_text()), str(config)
    qip = (ROOT / 'files.qip').read_text()
    for path in ('llapi/rtl/llapi_protocol.sv', 'llapi/rtl/llapi_controller_port.sv'):
        assert f'SYSTEMVERILOG_FILE {path}' in qip
    return list(checks) + ['PLL/SDC/QSF unchanged', 'canonical Enhanced1.2 engine and controller adapter compiled',
                           'legacy Zapper fast input replaced by universal immediate repoll']



def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--output', type=Path)
    args = parser.parse_args()
    iv = os.environ.get('IVERILOG') or shutil.which('iverilog')
    vv = os.environ.get('VVP') or shutil.which('vvp')
    tcl = shutil.which('tclsh')
    if not all((iv, vv, tcl)):
        raise SystemExit('Install Icarus Verilog and Tcl, or set IVERILOG/VVP paths.')
    stable = preserved_baseline()
    sources = [ROOT / 'llapi/rtl/llapi_protocol.sv', ROOT / 'llapi/rtl/llapi_controller_port.sv']
    sources += [ROOT / 'rtl' / (name + '.sv') for name in
                ('llapi_snapshot_cdc', 'nes_llapi_profile')]
    hashed = sources + [ROOT / p for p in ('NES.sv', 'files.qip', 'rtl/nes_llapi_cdc.sdc')]
    cases = [('tb_nes_profiles', []), ('tb_nes_serial', []), ('tb_cdc_observer', [])]
    cases += [('tb_snapshot_cdc', ['-Ptb_snapshot_cdc.WIDTH=112',
                                  f'-Ptb_snapshot_cdc.DEST_HALF={half}'])
              for half in (7, 23, 24)]
    cases += [('tb_llapi12_port', [f'-Ptb_llapi12_port.EXTENDED_ACK={ack}']) for ack in (0, 1)]
    hashed += [ROOT / 'llapi/tests/tb_llapi12_port.sv', ROOT / 'llapi/tests/llapi_test_peer.sv']
    receipt = {'source': subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT, text=True).strip(),
               'driver_version': '1.2', 'driver_path': 'llapi/rtl/llapi_protocol.sv',
               'migration_base': MIGRATION_BASE, 'base': BASE, 'quartus_compiled': False, 'hardware_tested': False,
               'preserved_baseline': stable, 'cases': [],
               'source_sha256': {str(p.relative_to(ROOT)): hashlib.sha256(p.read_bytes()).hexdigest()
                                 for p in hashed}}
    with tempfile.TemporaryDirectory(prefix='nes-llapi-') as name:
        tmp = Path(name)
        harness = tmp / 'nes_input_harness.sv'
        harness.write_text(harnesses())
        for index, (case, parameters) in enumerate(cases):
            exe = tmp / f'{index}.vvp'
            command = [iv, '-g2012', '-s', case, *parameters, '-o', str(exe),
                       *(str(p) for p in sources), str(harness),
                       str(ROOT / 'llapi/tests/llapi_test_peer.sv'),
                       str(ROOT / 'llapi/tests' / (case + '.sv'))]
            result = subprocess.run(command, cwd=ROOT, text=True, capture_output=True)
            if result.returncode:
                raise SystemExit(result.stdout + result.stderr)
            result = subprocess.run([vv, str(exe)], cwd=ROOT, text=True,
                                    capture_output=True, timeout=180)
            print(result.stdout.strip(), flush=True)
            if result.returncode or 'PASS ' not in result.stdout:
                raise SystemExit(result.stderr or case + ' failed or missed its non-vacuous PASS checkpoint')
            receipt['cases'].append({'name': case, 'parameters': parameters,
                                     'result': 'PASS', 'log': result.stdout})
    result = subprocess.run([tcl, str(ROOT / 'llapi/tests/test_cdc_constraints.tcl'),
                             str(ROOT / 'rtl/nes_llapi_cdc.sdc')],
                            cwd=ROOT, text=True, capture_output=True)
    if result.returncode:
        raise SystemExit(result.stdout + result.stderr)
    print(result.stdout.strip())
    receipt['constraint_selection'] = {'result': 'PASS', 'log': result.stdout,
                                       'physical_timing_measured': False}
    receipt['accepted'] = True
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(json.dumps(receipt, indent=2) + '\n')
    print(f'PASS {len(cases)} simulation cases; Quartus and physical checks remain pending.')


if __name__ == '__main__':
    main()
