#!/usr/bin/env python3
"""Bounded documentation model; assumes authentication predicates. No app/crypto/disk/provider code."""
from dataclasses import dataclass, field
from itertools import permutations

@dataclass(frozen=True)
class Revision:
    id: str
    doc: str
    parents: tuple
    op: str
    payload: str = ''
    clock: int = 0
    authenticated: bool = True

@dataclass
class Archive:
    snapshot_id: str
    inventory: frozenset
    written: set = field(default_factory=set)
    parts: dict = field(default_factory=dict)
    part_count: int = 1
    inventory_authenticated: bool = False
    final_authenticated: bool = False

    def complete(self, expected_snapshot_id, expected_inventory):
        return (self.snapshot_id == expected_snapshot_id and self.inventory == expected_inventory and
                self.inventory == self.written and self.part_count > 0 and
                set(self.parts) == set(range(self.part_count)) and
                all(sid == self.snapshot_id for sid in self.parts.values()) and
                self.inventory_authenticated and self.final_authenticated)

class Receiver:
    def __init__(self):
        self.records = {}
        self.collisions = set()
        self.repair_docs = set()
        self.rejected_transport = []
        self.rejected_schema = []
        self.available = set()
        self.scan = None
        self.scan_generation = 0

    def receive(self, row):
        # Authenticate before a claimed ID or parent can acquire semantic authority.
        if not row.authenticated:
            self.rejected_transport.append(row.id)
            return
        if (row.op not in {'create','update','delete'} or len(row.parents)>16 or
            len(set(row.parents))!=len(row.parents) or row.id in row.parents or
            (row.op=='create') != (not row.parents) or
            (row.op=='delete' and bool(row.payload)) or
            (row.op in {'create','update'} and not row.payload)):
            self.rejected_schema.append(row.id)
            return
        existing = self.records.get(row.id)
        if existing is not None and existing != row:
            self.collisions.add(row.id)
            self.repair_docs.update((existing.doc,row.doc))
        else:
            self.records[row.id] = row

    def classify(self):
        rows = self.records
        valid, invalid = set(), set(self.collisions)
        visiting, done, cyclic = [], set(), set()
        def cycle(node):
            if node in visiting:
                cyclic.update(visiting[visiting.index(node):]); return
            if node in done:return
            visiting.append(node)
            for parent in rows[node].parents:
                if parent in rows:cycle(parent)
            visiting.pop();done.add(node)
        for node in rows:cycle(node)
        invalid.update(cyclic)
        for node,row in rows.items():
            if (row.op not in {'create','update','delete'} or len(row.parents)>16 or
                len(set(row.parents))!=len(row.parents) or row.id in row.parents or
                (row.op=='create') != (not row.parents) or
                (row.op=='delete' and bool(row.payload)) or
                (row.op in {'create','update'} and not row.payload) or
                any(p in rows and rows[p].doc!=row.doc for p in row.parents)):
                invalid.add(node)
        for doc in {row.doc for row in rows.values()}:
            roots=[i for i,row in rows.items() if row.doc==doc and row.op=='create' and not row.parents]
            if len([node for node in roots if node not in invalid])>1:
                invalid.update(roots)
                self.repair_docs.add(doc)
        changed=True
        while changed:
            changed=False
            for node,row in rows.items():
                if node in invalid or node in valid:continue
                if any(p in invalid for p in row.parents):
                    invalid.add(node);changed=True
                elif all(p in valid for p in row.parents):
                    if row.op=='update' and any(rows[p].op=='delete' for p in row.parents):invalid.add(node)
                    else:valid.add(node)
                    changed=True
        return valid,invalid,set(rows)-invalid-valid

    def heads(self,doc):
        valid,_,_=self.classify()
        here={i for i in valid if self.records[i].doc==doc}
        return here-{p for i in here for p in self.records[i].parents}

    def view(self,doc):
        self.classify()
        if doc in self.repair_docs:return 'repair-required'
        heads=self.heads(doc)
        if not heads:return 'unresolved'
        if {self.records[i].op for i in heads}=={'delete'}:return 'deleted'
        return 'live' if len(heads)==1 else 'conflict'

    def snapshot(self):
        valid,invalid,pending=self.classify()
        if invalid or pending or self.repair_docs:return None
        return frozenset(valid),frozenset(self.records[i].payload for i in valid if self.records[i].payload)

    def materializable(self,snapshot):
        return snapshot is not None and snapshot[1]<=self.available

    def begin_scan(self,query):
        self.scan_generation+=1
        self.scan={'generation':self.scan_generation,'query':query,'cursor':None,'seen':set(),'complete':False,'incomplete':False}
        return self.scan_generation

    def scan_page(self,generation,query,cursor,rows,next_cursor=None,incomplete=False):
        if self.scan is None or generation!=self.scan['generation'] or query!=self.scan['query'] or cursor!=self.scan['cursor'] or self.scan['complete']:
            return False
        for row in rows:
            self.receive(row)
            if row.authenticated:self.scan['seen'].add(row.id)
        self.scan['incomplete'] |= incomplete
        self.scan['cursor']=next_cursor
        self.scan['complete']=next_cursor is None and not self.scan['incomplete']
        return True

    def reject_cursor(self):
        return self.begin_scan(self.scan['query']) # trusted records persist; only discovery restarts

def archive_inventory(snapshot):
    return frozenset({'bootstrap','kit-selected-envelope'} | {'R:'+i for i in snapshot[0]} | {'P:'+i for i in snapshot[1]})

def reference_heads(rows,doc):
    """Separate complete-DAG ancestry traversal, without incremental receiver state."""
    index={row.id:row for row in rows if row.doc==doc}
    superseded=set()
    def ancestors(node):
        for parent in index[node].parents:
            if parent not in superseded:
                superseded.add(parent);ancestors(parent)
    for node in index:ancestors(node)
    return set(index)-superseded

def main():
    expectations=0
    def check(predicate):
        nonlocal expectations
        expectations+=1
        if not predicate:raise AssertionError('expectation '+str(expectations))
    schedules=0
    a=Revision('A','doc',(),'create','P0',clock=100)
    b=Revision('B','doc',('A',),'update','P1',clock=-100)
    c=Revision('C','doc',('A',),'update','P2',clock=999999)
    d=Revision('D','doc',('B',),'delete')
    da=Revision('DA','doc',('A',),'delete')
    m=Revision('M','doc',('B','C'),'update','P3')
    md=Revision('MD','doc',('B','DA'),'delete')
    for rows,expected in [([a,b,d],'deleted'),([a,b,c],'conflict'),([a,b,c,m],'live'),([a,b,da],'conflict'),([a,b,da,md],'deleted')]:
        oracle=reference_heads(rows,'doc')
        for order in permutations(rows):
            schedules+=1;r=Receiver()
            for row in order:
                r.receive(row);before=r.classify();r.receive(row)
                check(r.classify()==before)
                valid,invalid,pending=r.classify()
                check(not invalid and all(all(p in valid for p in r.records[i].parents) for i in valid))
            check(r.heads('doc')==oracle and r.view('doc')==expected)
    r=Receiver();r.receive(a);r.receive(d)
    check(r.heads('doc')=={'A'} and r.classify()[2]=={'D'})
    r.receive(b);check(r.heads('doc')=={'D'} and r.view('doc')=='deleted')
    forbidden=Revision('U','doc',('D',),'update','P4')
    for order in permutations([a,b,d,forbidden]):
        schedules+=1;r=Receiver()
        for row in order:r.receive(row)
        check('U' in r.classify()[1] and r.heads('doc')=={'D'})
    r=Receiver()
    for row in [a,b]:r.receive(row)
    before=r.heads('doc'),r.view('doc');r.available={'P0'};snapshot=r.snapshot()
    check(not r.materializable(snapshot) and (r.heads('doc'),r.view('doc'))==before)
    r.available.add('P1');check(r.materializable(snapshot))
    inventory=archive_inventory(snapshot)
    arc=Archive('S1',inventory)
    check(not arc.complete('S1',inventory)) # source availability is not archived bytes
    arc.written.update(inventory);arc.parts[0]='S1';arc.inventory_authenticated=True
    check(not arc.complete('S1',inventory)) # terminal completion absent
    arc.final_authenticated=True;check(arc.complete('S1',inventory))
    for mutation in ('missing-object','missing-part','mixed-snapshot','wrong-inventory','extra-part','wrong-snapshot','unauth-inventory','extra-object'):
        broken=Archive('S1',inventory,set(inventory),{0:'S1'},1,True,True)
        if mutation=='missing-object':broken.written.remove('P:P1')
        elif mutation=='missing-part':broken.parts.clear()
        elif mutation=='mixed-snapshot':broken.parts[0]='S2'
        elif mutation=='wrong-inventory':broken.inventory=frozenset({'bootstrap'})
        elif mutation=='extra-part':broken.parts[1]='S1'
        elif mutation=='wrong-snapshot':broken.snapshot_id='S2'
        elif mutation=='extra-object':broken.written.add('P:UNDECLARED')
        else:broken.inventory_authenticated=False
        check(not broken.complete('S1',inventory))
    r.receive(c);check(snapshot[0]==frozenset({'A','B'}) and 'C' not in snapshot[0])
    r.receive(Revision('R','doc',('B',),'update','P1'))
    check(r.snapshot()[1]==frozenset({'P0','P1','P2'})) # rename reuses body
    bad=[Revision('X','doc',('X',),'update','bad'),Revision('Y','doc',('Z',),'update','bad'),Revision('Z','doc',('Y',),'update','bad'),
         Revision('W','other',('A',),'update','bad'),Revision('Q','doc',('A','A'),'update','bad'),
         Revision('EMPTY','doc',(),'create'),Revision('BADDELETE','doc',('A',),'delete','forbidden'),
         Revision('TOOMANY','doc',tuple('head'+str(i) for i in range(17)),'update','bad')]
    for row in bad:
        r=Receiver();r.receive(a)
        if row.id in {'Y','Z'}:r.receive(bad[1]);r.receive(bad[2])
        else:r.receive(row)
        check(row.id in r.classify()[1] or row.id in r.rejected_schema)
    forged=Revision('B','doc',('A',),'update','junk',authenticated=False)
    fake_root=Revision('FAKE','doc',(),'create','junk',authenticated=False)
    for order in permutations([a,b,forged,fake_root]):
        schedules+=1;r=Receiver()
        for row in order:r.receive(row)
        check(r.heads('doc')=={'B'} and r.view('doc')=='live' and not r.collisions)
    divergent=Revision('B','doc',('A',),'update','different')
    for order in permutations([a,b,divergent]):
        schedules+=1;r=Receiver()
        for row in order:r.receive(row)
        check(r.view('doc')=='repair-required' and r.snapshot() is None)
    r=Receiver();r.receive(a)
    siblings=[Revision(f'H{i}','doc',('A',),'update',f'PH{i}') for i in range(17)]
    for row in siblings:r.receive(row)
    check(len(r.heads('doc'))==17)
    r.receive(Revision('MERGE1','doc',tuple(row.id for row in siblings[:16]),'update','PM1'))
    r.receive(Revision('MERGE2','doc',('MERGE1','H16'),'update','PM2'))
    check(r.heads('doc')=={'MERGE2'})
    r=Receiver();r.receive(a);saved=dict(r.records);gen1=r.begin_scan('root1')
    check(r.scan_page(gen1,'root1',None,[],next_cursor='p2') and not r.scan['complete'])
    gen2=r.reject_cursor();check(r.records==saved and not r.scan['complete'] and r.scan['cursor'] is None)
    check(not r.scan_page(gen2,'other-root',None,[b]))
    check(not r.scan_page(gen1,'root1',None,[b]) and not r.scan['complete'] and r.records==saved)
    check(r.scan_page(gen2,'root1',None,[],incomplete=True) and not r.scan['complete'])
    gen3=r.begin_scan('root1');check(r.scan_page(gen3,'root1',None,[b],next_cursor='p2') and not r.scan['complete'])
    check(r.scan_page(gen3,'root1','p2',[],next_cursor=None) and r.scan['complete'] and r.heads('doc')=={'B'})
    r=Receiver();r.receive(a);r.receive(Revision('EMPTY','doc',(),'create'))
    check(r.heads('doc')=={'A'} and r.view('doc')=='live')
    r.receive(b);r.receive(Revision('B','doc',('A',),'delete','bad'))
    check(r.heads('doc')=={'B'} and not r.collisions and r.view('doc')=='live')
    print(f'PASS: {schedules} complete delivery schedules, {expectations} explicit expectations, 17-head bounded merge and archive/scan negatives')
    print('Bounds: <=4 revision arrival permutations; duplicates/omissions/forged IDs/invalid edges, availability, abstract archive inventory and scan transitions')
    print('Not tested: crypto/canonical bytes/archive parser, disk durability, Drive/retries, UI/threads, arbitrary graphs or withholding liveness')

if __name__=='__main__':main()
