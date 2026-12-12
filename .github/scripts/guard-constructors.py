#!/usr/bin/env python3
"""Gate every source/Logos initializer; --check rejects unguarded or unknown forms."""
import argparse
import pathlib
import re
import sys
import subprocess

HEADER = 'DKRuntimeLoadGuard.h'
GATE = 'if (!DKRuntimeLoadGuardShouldInitialize()) return;'
LICENSE_GATE = 'if (!DKLicenseFeaturesEnabledAtLaunch()) return;'
SUFFIXES = {'.m', '.mm', '.xm', '.x', '.c', '.cc', '.cpp'}


def code_mask(source):
    # Preserve offsets while excluding comments, literals and escaped newlines in literals.
    token = re.compile(r'//[^\n]*|/\*[\s\S]*?\*/|@?"(?:\\[\s\S]|[^"\\])*"|\'(?:\\[\s\S]|[^\'\\])*\'')
    return token.sub(lambda match: ''.join('\n' if char == '\n' else ' ' for char in match[0]), source)


def needs_default_logos_init(mask):
    stack = []
    ungrouped = False
    for match in re.finditer(r'%(group|hookf|hook|subclass|end)\b', mask):
        kind = match[1]
        if kind in {'hook', 'subclass', 'hookf'}:
            ungrouped = ungrouped or 'group' not in stack
        if kind != 'hookf':
            if kind == 'end':
                if stack:
                    stack.pop()
            else:
                stack.append(kind)
    for match in re.finditer(r'%init\s*(;|\(([^;]*?)\))', mask):
        content = (match[2] or '').strip()
        if not content or content == '_ungrouped' or '=' in content.split(',')[0]:
            return False
    return ungrouped


def transform(source, suffix):
    mask = code_mask(source)
    positions = []
    logos = list(re.finditer(r'%ctor\b', mask))
    for match in logos:
        body = re.match(r'\s*\{', mask[match.end():])
        if not body:
            raise ValueError('unrecognized %ctor form')
        positions.append(match.end() + body.end())

    constructors = list(re.finditer(r'__attribute__\s*\(\(\s*constructor(?:\s*\(\s*\d+\s*\))?\s*\)\)', mask))
    all_constructor_words = list(re.finditer(r'\bconstructor\b', mask))
    if len(constructors) != len(all_constructor_words):
        raise ValueError('unrecognized constructor attribute; write an explicit supported initializer')
    for match in constructors:
        function = re.match(r'\s*(?:static\s+)?void\s+\w+\s*\([^;{}]*\)\s*\{', mask[match.end():])
        if not function:
            raise ValueError('constructor must be an explicit void function with a body')
        positions.append(match.end() + function.end())

    # Logos emits a separate _logosLocalInit even when a source already has %ctor,
    # unless its ungrouped hooks have an explicit %init. Add a guarded initializer
    # in the same position as that automatic initializer, preserving existing ctors.
    implicit = suffix in {'.xm', '.x'} and needs_default_logos_init(mask)
    if not positions and not implicit:
        return source, 0
    newline = '\r\n' if '\r\n' in source else '\n'
    for position in sorted(positions, reverse=True):
        following = mask[position:]
        if not re.match(r'\s*if\s*\(\s*!DKRuntimeLoadGuardShouldInitialize\(\)\s*\)\s*return\s*;', following):
            source = source[:position] + newline + '    ' + GATE + source[position:]
    if implicit:
        source = source.rstrip() + newline + newline + '%ctor {' + newline + '    ' + GATE + newline + '    %init;' + newline + '}' + newline
    if not re.search(r'^\s*#\s*(?:import|include)\s*["<]' + re.escape(HEADER) + r'[">]', source, re.M):
        directive = '#import' if suffix in {'.m', '.mm', '.xm', '.x'} else '#include'
        source = directive + ' "' + HEADER + '"' + newline + source
    return source, len(positions) + int(implicit)


def apply_license_gate(source, suffix):
    newline = '\r\n' if '\r\n' in source else '\n'
    mask = code_mask(source)
    runtime = r'if\s*\(\s*!DKRuntimeLoadGuardShouldInitialize\(\)\s*\)\s*return\s*;'
    license_guard = r'\s*if\s*\(\s*!DKLicenseFeaturesEnabledAtLaunch\(\)\s*\)\s*return\s*;'
    positions = [match.end() for match in re.finditer(runtime, mask)
                 if not re.match(license_guard, mask[match.end():])]
    for position in reversed(positions):
        source = source[:position] + newline + '    ' + LICENSE_GATE + source[position:]
    if re.search(runtime, mask) and not re.search(r'^\s*#\s*(?:import|include)\s*["<]DKLicense\.h[">]', source, re.M):
        directive = '#import' if suffix in {'.m', '.mm', '.xm', '.x'} else '#include'
        source = directive + ' "DKLicense.h"' + newline + source
    return source


def verify_generated(source, license_required=False):
    mask = code_mask(source)
    attributes = list(re.finditer(r'__attribute__\s*\(\(\s*constructor(?:\s*\(\s*\d+\s*\))?\s*\)\)', mask))
    if len(attributes) != len(list(re.finditer(r'\bconstructor\b', mask))):
        raise ValueError('unknown constructor attribute in generated code')
    for match in attributes:
        function = re.match(r'\s*(?:static\s+)?void\s+\w+\s*\([^;{}]*\)\s*\{', mask[match.end():])
        if not function:
            raise ValueError('unknown constructor function in generated code')
        body = mask[match.end() + function.end():]
        runtime = re.match(r'\s*if\s*\(\s*!DKRuntimeLoadGuardShouldInitialize\(\)\s*\)\s*return\s*;', body)
        if not runtime:
            raise ValueError('generated constructor has no guard as its first statement')
        if license_required and not re.match(r'\s*if\s*\(\s*!DKLicenseFeaturesEnabledAtLaunch\(\)\s*\)\s*return\s*;', body[runtime.end():]):
            raise ValueError('generated feature constructor has no license guard after its image guard')
    return len(attributes)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=pathlib.Path, default=pathlib.Path(__file__).resolve().parents[2])
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument('--write', action='store_true')
    mode.add_argument('--check', action='store_true')
    parser.add_argument('--verify-logos', help='also verify every generated constructor using this Logos script')
    args = parser.parse_args()
    changed = []
    errors = []
    initializers = 0
    generated_initializers = 0
    for path in sorted((args.root / 'src').rglob('*')):
        if not path.is_file() or path.suffix not in SUFFIXES:
            continue
        raw = path.read_bytes()
        bom = raw.startswith(b'\xef\xbb\xbf')
        source = raw.decode('utf-8-sig')
        source_path = path.relative_to(args.root / 'src')
        # The single host settings entry can open the license UI before activation.
        license_required = source_path.parts[0] in {'Features', 'Debug', 'Integration'} and \
            source_path.as_posix() != 'Integration/DKThreeSourceSettings.xm'
        try:
            updated, count = transform(source, path.suffix)
            if license_required:
                updated = apply_license_gate(updated, path.suffix)
        except ValueError as error:
            errors.append(f'{path.relative_to(args.root)}: {error}')
            continue
        initializers += count
        if updated == source:
            pass
        else:
            changed.append(str(path.relative_to(args.root)))
            if args.write:
                path.write_bytes((b'\xef\xbb\xbf' if bom else b'') + updated.encode('utf-8'))
        if args.verify_logos and path.suffix in {'.xm', '.x'}:
            result = subprocess.run(['perl', args.verify_logos, '-c', 'generator=internal', path.relative_to(args.root).as_posix()],
                                    cwd=args.root, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            try:
                if result.returncode:
                    raise ValueError(result.stderr.decode('utf-8', errors='replace').strip())
                generated_initializers += verify_generated(result.stdout.decode('utf-8'), license_required)
            except ValueError as error:
                errors.append(f'{path.relative_to(args.root)}: {error}')
    for error in errors:
        print(error, file=sys.stderr)
    if changed and args.check:
        print('Unguarded initializer sources:', *changed, sep='\n', file=sys.stderr)
    print(f'Constructor guard: {initializers} initializers; {len(changed)} files {"updated" if args.write else "requiring update"}; {len(errors)} unsupported forms')
    if args.verify_logos:
        print(f'Generated Logos constructors verified: {generated_initializers}')
    return int(bool(errors or (changed and args.check)))


if __name__ == '__main__':
    sys.exit(main())
