#!/usr/bin/env python3
"""Documentation links, delivery DAG/status/coverage and generated forecast; no app tests."""
import argparse
import copy
import json
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[2]
REQUIRED = {f'R{i:02}' for i in range(1, 23)}
STATES = {'planned', 'active', 'blocked', 'accepted', 'deferred'}
EXPECTED_TASKS = {f'T{i:02}' for i in range(17)}
DEFERRED_SCOPES = {'T13': 'later_browser', 'T15': 'later_sensitive_cards'}
BOUNDARY_GROUPS = {
    'SET': 'Setup and unlock', 'KEY': 'Keys and recovery material',
    'IMP': 'Import and metadata', 'LOC': 'Local durability and quota',
    'VIE': 'Preview and document safety', 'EXP': 'Sharing and export',
    'CLD': 'Cloud provider and tokens', 'SYN': 'Replication and deletion',
    'BAK': 'Backup and restore', 'IDN': 'Identity and sessions',
    'PAY': 'Payment and account lifecycle', 'OPS': 'Operations and trust',
    'UXR': 'UI and accessibility', 'WAL': 'Identity wallet records',
    'FLD': 'Structured fields and review', 'TRP': 'Trips and offline ownership',
    'MAS': 'Masking and sensitive actions', 'CRD': 'Payment reference cards',
    'RES': 'Replication policy and residency', 'PRF': 'Private profile',
    'EML': 'Bulk identity email handoff',
}

def check_backlog(data, root):
    errors = []
    if type(data.get('schemaVersion')) is not int or data.get('schemaVersion') != 1:
        errors.append('unsupported backlog schema')
    reserve = data.get('reservePercent')
    if type(reserve) is not int or not 0 <= reserve <= 100:
        errors.append('reservePercent must be integer 0..100')
    capacities = data.get('capacityHoursPerWeek')
    if (not isinstance(capacities, list) or not capacities or
        any(type(c) is not int or c <= 0 for c in capacities)):
        errors.append('capacities must be positive integer list')
    tasks = data.get('tasks')
    if not isinstance(tasks, list) or not tasks:
        return errors + ['tasks must be nonempty list']
    index = {}
    covered, current_covered = set(), set()
    for task in tasks:
        if not isinstance(task, dict):
            errors.append('task must be object')
            continue
        ident = task.get('id')
        if not isinstance(ident, str) or not re.fullmatch(r'T\d{2}', ident):
            errors.append('invalid task id')
            continue
        if ident in index:
            errors.append(f'{ident}: duplicate task id')
        index[ident] = task
        for field in ('title', 'phase'):
            if not isinstance(task.get(field), str) or not task[field].strip():
                errors.append(f'{ident}: invalid {field}')
        state = task.get('status')
        if not isinstance(state, str) or state not in STATES:
            errors.append(f'{ident}: invalid status')
        scope = task.get('releaseScope')
        if scope not in ('mobile_launch', 'later_browser', 'later_sensitive_cards'):
            errors.append(f'{ident}: invalid release scope')
        lo, hi = task.get('hoursLow'), task.get('hoursHigh')
        if state == 'deferred':
            if scope not in DEFERRED_SCOPES.values() or lo is not None or hi is not None:
                errors.append(f'{ident}: deferred work must be unestimated and excluded')
        elif scope != 'mobile_launch' or type(lo) is not int or type(hi) is not int or lo <= 0 or hi < lo:
            errors.append(f'{ident}: invalid current scope/hour range')
        if isinstance(state, str) and state in {'active', 'blocked'} and not task.get('owner'):
            errors.append(f'{ident}: active/blocked requires owner')
        deps = task.get('dependencies')
        if not isinstance(deps, list) or any(not isinstance(d, str) for d in deps):
            errors.append(f'{ident}: invalid dependencies')
        elif len(deps) != len(set(deps)):
            errors.append(f'{ident}: duplicate dependency')
        reqs = task.get('requirements')
        if not isinstance(reqs, list) or not reqs or any(not isinstance(r, str) or r not in REQUIRED for r in reqs):
            errors.append(f'{ident}: invalid requirement coverage')
        else:
            covered.update(reqs)
            if state != 'deferred':
                current_covered.update(reqs)
            if len(reqs) != len(set(reqs)):
                errors.append(f'{ident}: duplicate requirement')
        if ident in DEFERRED_SCOPES:
            if scope != DEFERRED_SCOPES[ident] or state != 'deferred':
                errors.append(f'{ident}: deferred package scope/status mismatch')
        elif scope != 'mobile_launch' or state == 'deferred':
            errors.append(f'{ident}: current package scope/status mismatch')
        evidence = task.get('evidence')
        if not isinstance(evidence, list) or any(not isinstance(e, str) for e in evidence):
            errors.append(f'{ident}: evidence must be list of paths')
        elif state == 'accepted':
            if not evidence:
                errors.append(f'{ident}: accepted requires evidence')
            for ref in evidence:
                path = (root / ref).resolve()
                if root.resolve() not in path.parents or not path.is_file():
                    errors.append(f'{ident}: missing/unsafe evidence path')
        if isinstance(state, str) and state in {'active', 'accepted'} and isinstance(deps, list):
            for dep in deps:
                match = next((t for t in tasks if isinstance(t, dict) and t.get('id') == dep), None)
                if match is None or match.get('status') != 'accepted':
                    errors.append(f'{ident}: dependency {dep} not accepted')
    if set(index) != EXPECTED_TASKS:
        errors.append('task ID baseline mismatch: expected T00..T16')
    for ident, task in index.items():
        deps = task.get('dependencies')
        if task.get('releaseScope') == 'mobile_launch' and isinstance(deps, list):
            for dep in deps:
                if isinstance(dep, str) and dep in index and index[dep].get('status') == 'deferred':
                    errors.append(f'{ident}: current package depends on deferred {dep}')
    if covered != REQUIRED:
        errors.append('missing requirements: ' + ','.join(sorted(REQUIRED - covered)))
    if current_covered != REQUIRED:
        errors.append('current release/core requirements uncovered: ' + ','.join(sorted(REQUIRED - current_covered)))
    visiting, visited = set(), set()
    def visit(ident):
        if ident in visiting:
            errors.append(f'{ident}: dependency cycle')
            return
        if ident in visited:
            return
        visiting.add(ident)
        deps = index[ident].get('dependencies')
        for dep in deps if isinstance(deps, list) else []:
            if not isinstance(dep, str) or dep not in index:
                errors.append(f'{ident}: missing dependency {dep}')
            else:
                visit(dep)
        visiting.remove(ident)
        visited.add(ident)
    for ident in index:
        visit(ident)
    return errors

def forecast(data):
    tasks = data['tasks']
    current = [t for t in tasks if t['status'] != 'deferred']
    low = sum(t['hoursLow'] for t in current)
    high = sum(t['hoursHigh'] for t in current)
    percent = 100 + data['reservePercent']
    blo, bhi = (low * percent + 99) // 100, (high * percent + 99) // 100
    lines = [f'Current mobile release and portable core: **{low}–{high} focused hours** across {len(current)} estimated packages.',
             f'With one {data["reservePercent"]}% reserve: **{blo}–{bhi} hours**. External waits are additional.',
             f'Later browser vault: {sum(t["releaseScope"] == "later_browser" for t in tasks)} deferred package(s), **unestimated and excluded** from this forecast.',
             f'Later full payment-card extension: {sum(t["releaseScope"] == "later_sensitive_cards" for t in tasks)} deferred package(s), **unestimated and excluded** from this forecast.',
             '', '| Available focused hours/week | Buffered working weeks |', '| --- | --- |']
    for cap in data['capacityHoursPerWeek']:
        lines.append(f'| {cap} | {blo / cap:.1f}–{bhi / cap:.1f} |')
    lines += ['', '| Task | Base hours | Dependencies | Status | Scope |', '| --- | --- | --- | --- | --- |']
    for task in tasks:
        hours = 'Unestimated; excluded' if task['status'] == 'deferred' else f'{task["hoursLow"]}–{task["hoursHigh"]}'
        lines.append(f'| {task["id"]} | {hours} | {", ".join(task["dependencies"]) or "None"} | {task["status"]} | {task["releaseScope"]} |')
    return '\n'.join(lines)

def check_docs(root):
    errors = []
    # Validate owned documentation; SDK/cache/vendor Markdown is not our plan.
    files = sorted(p for p in (root / 'docs').rglob('*.md') if 'checkpoints' not in p.parts)
    files += [p for p in (root / 'README.md', root / 'AGENTS.md') if p.exists()]
    for path in files:
        if '.git' in path.parts or 'checkpoints' in path.parts:
            continue
        text = path.read_text()
        if '\x00' in text:
            errors.append(f'{path.name}: NUL byte')
        in_fence = False
        prose = []
        for line in text.splitlines():
            if line.startswith('```'):
                in_fence = not in_fence
            elif not in_fence:
                prose.append(line)
        if in_fence:
            errors.append(f'{path.name}: unclosed code fence')
        for target in re.findall(r'\[[^\]]*\]\(([^)]+)\)', '\n'.join(prose)):
            if re.match(r'^[a-zA-Z][a-zA-Z0-9+.-]*:', target) or target.startswith('#'):
                continue
            local = target.split('#')[0].split('?')[0]
            if local and not (path.parent / local).exists():
                errors.append(f'{path.relative_to(root)}: broken local link {target}')
    return files, errors

def check_boundaries(data, backlog, root):
    errors = []
    if not isinstance(data, dict) or type(data.get('schemaVersion')) is not int or data.get('schemaVersion') != 1:
        return ['unsupported boundary schema']
    cases = data.get('cases')
    if not isinstance(cases, list) or not cases:
        return ['boundary cases must be nonempty list']
    known_tasks = {t['id']: t for t in backlog['tasks']}
    seen, groups = set(), set()
    for case in cases:
        if not isinstance(case, dict):
            errors.append('boundary case must be object'); continue
        ident = case.get('id')
        if not isinstance(ident, str) or not re.fullmatch(r'[A-Z]{3}\d{2}', ident):
            errors.append('invalid boundary ID'); continue
        if ident in seen: errors.append('duplicate boundary ID: '+ident)
        seen.add(ident); groups.add(ident[:3])
        for key in ('category','trigger','decision'):
            if not isinstance(case.get(key), str) or not case[key].strip(): errors.append(ident+': missing '+key)
        if ident[:3] not in BOUNDARY_GROUPS or case.get('category') != BOUNDARY_GROUPS.get(ident[:3]):
            errors.append(ident+': category/prefix mismatch')
        task_id = case.get('task')
        if not isinstance(task_id, str) or task_id not in known_tasks:
            errors.append(ident+': unknown owning task')
        scope = case.get('releaseScope')
        if scope not in ('later_browser', 'later_sensitive_cards', 'mobile_launch_or_portable_core'):
            errors.append(ident+': invalid release scope')
        elif isinstance(task_id, str) and task_id in known_tasks:
            task_scope = known_tasks[task_id]['releaseScope']
            expected_scope = ('mobile_launch_or_portable_core'
                              if task_scope == 'mobile_launch' else task_scope)
            if scope != expected_scope:
                errors.append(ident+': task/scope mismatch')
        state = case.get('productVerification')
        if state not in ('unrun','passed','failed','blocked'): errors.append(ident+': invalid product verification')
        if state in ('passed','failed'):
            evidence = case.get('evidence')
            if not isinstance(evidence, str): errors.append(ident+': runtime evidence required')
            else:
                path=(root/evidence).resolve()
                if root.resolve() not in path.parents or not path.is_file(): errors.append(ident+': missing evidence')
    if groups != set(BOUNDARY_GROUPS): errors.append('boundary category coverage mismatch')
    return errors

def boundary_view(data):
    cases=data['cases']
    categories=list(dict.fromkeys(c['category'] for c in cases))
    lines=['# Boundary-case decisions','',
           f'Revised {data["updated"]}. This is the generated readable view of [boundary-cases.json](boundary-cases.json), the single authority for case IDs/triggers/outcomes. All product verification is **unrun** unless linked actual runtime evidence says otherwise. This is a finite design baseline, not a claim that every possible failure is known. Add cases as research, implementation or user evidence exposes behavior; reconcile concept authorities together.','',
           f'{len(cases)} specified cases in {len(categories)} categories. [Platform scope](../planning/platform-scope.md) distinguishes current mobile/portable-core gates from later browser work. [Validation](../implementation/validation.md) owns runtime evidence; [the causal model](../tools/check_causal_model.py) checks a bounded abstract subset only.']
    for category in categories:
        lines+=['','## '+category,'','| ID | Trigger | Required outcome | Gate / scope |','| --- | --- | --- | --- |']
        for c in cases:
            if c['category']==category:
                scope = {'later_browser': 'later browser', 'later_sensitive_cards': 'later sensitive cards',
                         'mobile_launch_or_portable_core': 'mobile/core'}[c['releaseScope']]
                lines.append(f'| {c["id"]} | {c["trigger"]} | {c["decision"]} | {c["task"]} / {scope} |')
    return '\n'.join(lines)+'\n'

def boundary_self_test(data, backlog):
    def case(b, ident):
        return next(c for c in b['cases'] if c['id'] == ident)
    mutations=[
      ('duplicate ID', lambda b:b['cases'].append(copy.deepcopy(case(b, 'SET01')))),
      ('unknown task', lambda b:case(b, 'SET01').update(task='T99')),
      ('non-string task', lambda b:case(b, 'SET01').update(task=[])),
      ('empty decision', lambda b:case(b, 'SET01').update(decision='')),
      ('passed without evidence', lambda b:case(b, 'SET01').update(productVerification='passed')),
      ('invented verification', lambda b:case(b, 'SET01').update(productVerification='invented')),
      ('missing category', lambda b:b.update(cases=[c for c in b['cases'] if not c['id'].startswith('KEY')])),
      ('missing new category', lambda b:b.update(cases=[c for c in b['cases'] if not c['id'].startswith('EML')])),
      ('wrong current scope', lambda b:case(b, 'SET01').update(releaseScope='later_browser')),
      ('wrong deferred card scope', lambda b:case(b, 'CRD03').update(releaseScope='later_browser')),
      ('wrong category label', lambda b:case(b, 'EML01').update(category='Setup and unlock')),
      ('boolean schema', lambda b:b.update(schemaVersion=True)),
    ]
    for name, mutate in mutations:
        trial=copy.deepcopy(data);mutate(trial)
        if not check_boundaries(trial,backlog,ROOT):
            raise AssertionError('invalid boundary metadata accepted: '+name)
    print(f'PASS: {len(mutations)} adversarial boundary-metadata cases')

def self_test(data):
    def task(b, ident):
        return next(t for t in b['tasks'] if t['id'] == ident)
    mutations = [
        ('duplicate id', lambda b: b['tasks'].append(copy.deepcopy(task(b, 'T00')))),
        ('missing task', lambda b: b.update(tasks=[t for t in b['tasks'] if t['id'] != 'T16'])),
        ('cycle', lambda b: task(b, 'T00')['dependencies'].append('T12')),
        ('missing dep', lambda b: task(b, 'T00')['dependencies'].append('T99')),
        ('reversed range', lambda b: task(b, 'T00').update(hoursHigh=1)),
        ('boolean hours', lambda b: task(b, 'T00').update(hoursLow=True)),
        ('bad status', lambda b: task(b, 'T00').update(status='done-ish')),
        ('accepted no evidence', lambda b: task(b, 'T00').update(status='accepted')),
        ('active unmet deps', lambda b: task(b, 'T01').update(status='active', owner='test')),
        ('active no owner', lambda b: task(b, 'T00').update(status='active', owner=None)),
        ('bad reserve', lambda b: b.update(reservePercent=-1)),
        ('zero capacity', lambda b: b.update(capacityHoursPerWeek=[0])),
        ('missing newest requirement', lambda b: [t.update(requirements=[x for x in t['requirements'] if x != 'R22']) for t in b['tasks']]),
        ('unknown requirement', lambda b: task(b, 'T16')['requirements'].append('R99')),
        ('duplicate requirement', lambda b: task(b, 'T16')['requirements'].append('R22')),
        ('bad schema', lambda b: b.update(schemaVersion=99)),
        ('boolean schema', lambda b: b.update(schemaVersion=True)),
        ('duplicate dep', lambda b: task(b, 'T01').update(dependencies=['T00','T00'])),
        ('deferred browser invented estimate', lambda b: task(b, 'T13').update(hoursLow=1,hoursHigh=2)),
        ('deferred cards invented estimate', lambda b: task(b, 'T15').update(hoursLow=1,hoursHigh=2)),
        ('current unestimated', lambda b: task(b, 'T00').update(hoursLow=None,hoursHigh=None)),
        ('deferred browser wrongly in launch', lambda b: task(b, 'T13').update(releaseScope='mobile_launch')),
        ('deferred card wrongly in launch', lambda b: task(b, 'T15').update(releaseScope='mobile_launch')),
        ('deferred scopes exchanged', lambda b: task(b, 'T15').update(releaseScope='later_browser')),
        ('current cannot depend on deferred extension', lambda b: task(b, 'T16')['dependencies'].append('T15')),
        ('current requirement only deferred', lambda b: [t.update(requirements=[x for x in t['requirements'] if x != 'R13']) for t in b['tasks'] if t['status'] != 'deferred']),
    ]
    for name, mutate in mutations:
        trial = copy.deepcopy(data)
        mutate(trial)
        if not check_backlog(trial, ROOT):
            raise AssertionError('validator accepted invalid case: ' + name)
    trial = copy.deepcopy(data)
    trial['tasks'] = [copy.deepcopy(task(data, 'T00'))]
    trial['tasks'][0].update(hoursLow=444, hoursHigh=740)
    trial['reservePercent'] = 35
    assert '**600–999 hours**' in forecast(trial), 'integer reserve rounding regression'
    reversed_tasks = copy.deepcopy(data)
    reversed_tasks['tasks'].reverse()
    assert not check_backlog(reversed_tasks, ROOT), 'task order cannot change metadata validity'
    print(f'PASS: {len(mutations)} adversarial metadata cases, 1 exact-arithmetic regression and 1 task-order regression')

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--write-forecast', action='store_true')
    parser.add_argument('--self-test', action='store_true')
    parser.add_argument('--write-boundaries', action='store_true')
    args = parser.parse_args()
    data = json.loads((ROOT / 'docs/implementation/backlog.json').read_text())
    errors = check_backlog(data, ROOT)
    if errors:
        print('\n'.join(errors), file=sys.stderr)
        return 1
    if args.self_test:
        self_test(data)
    roadmap = ROOT / 'docs/implementation/roadmap.md'
    body = roadmap.read_text()
    pattern = r'(?s)(<!-- forecast:start -->).*?(<!-- forecast:end -->)'
    if len(re.findall(pattern, body)) != 1:
        errors.append('roadmap forecast markers missing/duplicated')
    else:
        expected = re.sub(pattern, lambda m: m[1] + '\n' + forecast(data) + '\n' + m[2], body)
        if args.write_forecast:
            roadmap.write_text(expected)
        elif expected != body:
            errors.append('stale roadmap; run with --write-forecast')
    boundary_data=json.loads((ROOT/'docs/design/boundary-cases.json').read_text())
    boundary_errors=check_boundaries(boundary_data,data,ROOT)
    errors.extend(boundary_errors)
    if not boundary_errors:
        if args.self_test:boundary_self_test(boundary_data,data)
        boundary_path=ROOT/'docs/design/boundary-cases.md'
        expected_boundary=boundary_view(boundary_data)
        if args.write_boundaries:boundary_path.write_text(expected_boundary)
        elif boundary_path.read_text()!=expected_boundary:errors.append('stale boundary view; run --write-boundaries')
    files, doc_errors = check_docs(ROOT)
    errors.extend(doc_errors)
    if errors:
        print('\n'.join(errors), file=sys.stderr)
        return 1
    print(f'PASS: {len(files)} Markdown files, local file links/fences, delivery DAG/status/requirements and forecast')
    print(f'PASS: {len(boundary_data["cases"])} boundary-case IDs/outcomes/task ownership/verification and generated view')
    print('Limits: no anchor/external-link conformance, Mermaid render, product build/test or security validation')
    return 0

if __name__ == '__main__':
    sys.exit(main())
