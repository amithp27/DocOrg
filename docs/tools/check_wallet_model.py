#!/usr/bin/env python3
"""Bounded documentation model: domain decisions, never app/platform implementation.

Python stdlib only. Symbolic source/render/auth/commit evidence is supplied, not proved.
Run from repository root: python3 docs/tools/check_wallet_model.py
"""
from __future__ import annotations

import copy
import itertools
import json
from dataclasses import asdict, dataclass, field, replace
from pathlib import Path

MIB = 1024 * 1024
EMAIL_RAW_CAP = 6 * MIB
LEASE_TICKS = 30
ALLOWED_CARD_FIELDS = frozenset({"nickname", "issuer", "last4", "expiry"})
SESSION_IDS = itertools.count(1)  # Symbolic uniqueness, not a cryptographic token.


class Rejected(ValueError):
    pass


def require(condition, code):
    if not condition:
        raise Rejected(code)


@dataclass(frozen=True, order=True)
class Asset:
    asset_id: str
    digest: str
    context: str
    transform: str = "demo:geometry-v1"
    byte_length: int = 128


@dataclass(frozen=True)
class AcceptedField:
    value: str
    provenance: str
    source: Asset | None
    stale: bool = False


@dataclass(frozen=True)
class Policy:
    intent: bool = False
    pending: bool = False
    published: bool = False
    uncertain: bool = False

    def __post_init__(self):
        require(not (self.pending or self.published) or self.intent, "invalid-policy-state")

    def badge(self):
        if self.pending:
            return "cloud-pending"
        if self.published:
            return "cloud-copies-may-remain"
        if self.uncertain:
            return "this-device-history-unknown"
        return "on-this-device"

    def promoted(self, explicit):
        require(explicit, "explicit-promotion-required")
        if self.intent:
            return self
        return replace(self, intent=True, pending=True)

    def acknowledged(self):
        require(self.intent, "publication-without-intent")
        return replace(self, published=True, pending=False)


def merge_policy(current, snapshot):
    """Monotonic evidence merge; does not prove global never-publication."""
    published = current.published or snapshot.published
    return Policy(current.intent or snapshot.intent,
                  (current.pending or snapshot.pending) and not published,
                  published,
                  current.uncertain or snapshot.uncertain)


@dataclass
class Item:
    item_id: str
    kind: str = "identity"
    revision: int = 1
    assets: tuple[Asset, ...] = ()
    fields: dict[str, AcceptedField] = field(default_factory=dict)
    policy: Policy = field(default_factory=Policy)
    active: bool = True
    body_ready: bool = True
    ancestry_ready: bool = True
    conflict: bool = False
    title: str = "Fictional document"
    thumbnail: str = "demo:private-thumbnail"
    subject: str = "Fictional person"


def durable_item(item):
    """Only accepted fields are representable here; candidate values are transient."""
    return {"item_id": item.item_id, "revision": item.revision,
            "fields": {key: asdict(value) for key, value in item.fields.items()}}


def review(item, candidates, decisions):
    updated = copy.deepcopy(item)
    codes = {}
    for key, (value, source) in candidates.items():
        decision, edited = decisions.get(key, ("unreviewed", None))
        require(decision in {"accept", "edit", "reject", "unreviewed"}, "invalid-decision")
        if decision in {"accept", "edit"}:
            require(source in item.assets, "candidate-source-stale")
            accepted = edited if decision == "edit" else value
            require(isinstance(accepted, str), "invalid-field-value")
            require(len(accepted.encode("utf-8")) <= 2048, "field-byte-limit")
            updated.fields[key] = AcceptedField(accepted, "user_confirmed_candidate", source)
        codes[key] = {"accept": "accepted", "edit": "edited",
                      "reject": "rejected", "unreviewed": "unreviewed"}[decision]
    updated.revision += 1
    return updated, codes


def replace_source(item, fresh_assets, retain_manual=False):
    updated = copy.deepcopy(item)
    updated.assets = tuple(fresh_assets)
    updated.revision += 1
    for key, value in updated.fields.items():
        if value.source is not None:
            updated.fields[key] = replace(value, stale=True)
        elif value.provenance == "manual_user_entered" and not retain_manual:
            updated.fields[key] = replace(value, stale=True)
    return updated


def safe_detail(item):
    return {"item_id": item.item_id,
            "fields": {key: "concealed" for key in item.fields},
            "source": "concealed"}


@dataclass(frozen=True)
class Lease:
    vault_id: str
    session_id: int
    serial: int
    item_id: str
    revision: int
    field_id: str
    action: str
    generation: int
    navigation: int
    assets: tuple[Asset, ...]
    expires: int


@dataclass
class Session:
    vault_id: str = "demo:vault-a"
    session_id: int = field(default_factory=lambda: next(SESSION_IDS))
    unlocked: bool = True
    foreground: bool = True
    capture: bool = False
    generation: int = 1
    navigation: int = 1
    tick: int = 0
    effects: list[tuple[str, str]] = field(default_factory=list)
    drafts: dict = field(default_factory=dict)
    authorized: dict[int, Lease] = field(default_factory=dict)
    serial: int = 0
    visible: dict[int, str] = field(default_factory=dict)
    batch_grants: dict = field(default_factory=dict)

    def invalidate(self, event):
        require(event in {"lock", "background", "navigate", "capture"}, "invalid-event")
        self.generation += 1
        self.drafts.clear()
        self.authorized.clear()
        self.visible.clear()
        self.batch_grants.clear()
        if event == "lock":
            self.unlocked = False
        elif event == "background":
            self.foreground = False
        elif event == "navigate":
            self.navigation += 1
        else:
            self.capture = True

    def authorize(self, item, field_id, action, local_proof):
        require(self.unlocked and self.foreground and not self.capture, "action-unavailable")
        require(local_proof, "local-presence-required")
        require(action in {"reveal", "copy"}, "invalid-action")
        value = item.fields.get(field_id)
        require(value is not None and not value.stale, "unconfirmed-or-stale-field")
        require(value.provenance in {"manual_user_entered", "user_confirmed_candidate"},
                "unconfirmed-or-stale-field")
        require(value.source is None or value.source in item.assets, "source-review-stale")
        self.serial += 1
        lease = Lease(self.vault_id, self.session_id, self.serial, item.item_id, item.revision,
                      field_id, action, self.generation, self.navigation,
                      item.assets, self.tick + LEASE_TICKS)
        self.authorized[lease.serial] = lease
        return lease

    def valid(self, lease, item, action, field_id):
        valid = (self.unlocked and self.foreground and not self.capture
                 and lease.vault_id == self.vault_id and lease.session_id == self.session_id
                 and self.authorized.get(lease.serial) == lease
                 and lease.generation == self.generation
                 and lease.navigation == self.navigation and self.tick < lease.expires
                 and lease.item_id == item.item_id and lease.revision == item.revision
                 and lease.assets == item.assets and lease.action == action
                 and lease.field_id == field_id)
        value = item.fields.get(field_id)
        return (valid and value is not None and not value.stale
                and value.provenance in {"manual_user_entered", "user_confirmed_candidate"}
                and (value.source is None or value.source in item.assets))

    def complete(self, lease, item, action, field_id):
        if not self.valid(lease, item, action, field_id):
            return "stale-action"
        self.effects.append((action, item.fields[field_id].value))
        if action == "copy":
            self.authorized.pop(lease.serial)  # Duplicate callback cannot write again.
        else:
            self.visible[lease.serial] = item.fields[field_id].value
        return "completed"

    def visible_value(self, lease, item):
        if not self.valid(lease, item, "reveal", lease.field_id):
            self.visible.pop(lease.serial, None)
            return "concealed"
        return self.visible.get(lease.serial, "concealed")

    def authorize_batch(self, batch, local_proof):
        require(self.unlocked and self.foreground and not self.capture, "action-unavailable")
        require(local_proof, "local-presence-required")
        self.serial += 1
        proof = BatchProof(self.vault_id, self.session_id, self.serial, self.generation,
                           self.navigation, self.tick + LEASE_TICKS, batch)
        self.batch_grants[proof.serial] = proof
        return proof

    def valid_batch(self, proof, batch):
        return (isinstance(proof, BatchProof) and self.unlocked and self.foreground
                and not self.capture and proof.vault_id == self.vault_id
                and proof.session_id == self.session_id
                and self.batch_grants.get(proof.serial) == proof
                and proof.generation == self.generation and proof.navigation == self.navigation
                and self.tick < proof.expires and proof.batch == batch)


@dataclass
class Trip:
    trip_id: str = "demo:trip-a"
    revision: int = 1
    title: str = "Fictional trip"
    cloud_members: set[str] = field(default_factory=set)
    local_members: set[str] = field(default_factory=set)
    overlay_generation: int = 1
    active: bool = True


def add_member(trip, item):
    if item.policy.intent:
        if item.item_id not in trip.cloud_members:
            trip.cloud_members.add(item.item_id)
            trip.revision += 1
    elif item.item_id not in trip.local_members:
        trip.local_members.add(item.item_id)
        trip.overlay_generation += 1


def cloud_projection(trip, items):
    allowed = sorted(key for key in trip.cloud_members
                     if key in items and items[key].active and items[key].policy.intent)
    return {"trip_id": trip.trip_id, "revision": trip.revision,
            "title": trip.title, "members": allowed, "member_count": len(allowed)}


def restore_policy(stored, known=None):
    restored = replace(stored, uncertain=True)
    return merge_policy(known, restored) if known is not None else restored


def offline_key(trip, items):
    require(trip.active, "trip-deleted")
    member_ids = trip.cloud_members | trip.local_members
    resolved = []
    for key in sorted(member_ids):
        item = items.get(key)
        require(item is not None and item.active and item.body_ready
                and item.ancestry_ready and not item.conflict, "member-unresolved")
        resolved.append((key, item.revision, item.assets))
    return (trip.trip_id, trip.revision, trip.overlay_generation, tuple(resolved))


def finish_offline(target, trip, items, committed_verified):
    try:
        current = offline_key(trip, items)
    except Rejected:
        return "incomplete"
    if current != target:
        return "stale"
    required = {asset for _, _, assets in current[3] for asset in assets}
    return "complete" if required <= committed_verified else "partial"


@dataclass
class Pins:
    owners: dict[Asset, set[str]] = field(default_factory=dict)

    def add(self, asset, reason):
        self.owners.setdefault(asset, set()).add(reason)

    def release(self, reason):
        for owners in self.owners.values():
            owners.discard(reason)

    def removable(self, asset):
        return not self.owners.get(asset)


def unlink(trip, item_id):
    if item_id in trip.cloud_members:
        trip.cloud_members.remove(item_id)
        trip.revision += 1
    if item_id in trip.local_members:
        trip.local_members.remove(item_id)
        trip.overlay_generation += 1


def delete_trip(trip, pins):
    trip.active = False
    trip.cloud_members.clear()
    trip.local_members.clear()
    pins.release(trip.trip_id)


def validate_reference(fields, assets):
    require(type(fields) is dict and set(fields) <= ALLOWED_CARD_FIELDS
            and isinstance(assets, (list, tuple)) and len(assets) == 0,
            "unsupported-card-data")
    require(all(type(value) is str for value in fields.values()), "invalid-reference-field-value")
    try:
        field_bytes = [value.encode("utf-8") for value in fields.values()]
    except UnicodeEncodeError:
        raise Rejected("invalid-reference-field-value") from None
    require(all(len(value) <= 2048 for value in field_bytes), "reference-field-byte-limit")
    # Fixed allowlist and value caps make this ceiling redundant for current refs;
    # it remains the explicit aggregate ceiling, not a full WalletItem codec proof.
    encoded = json.dumps(fields, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    require(len(encoded) <= 64 * 1024, "reference-metadata-byte-limit")
    if "last4" in fields:
        value = fields["last4"]
        require(isinstance(value, str) and len(value) == 4
                and all("0" <= c <= "9" for c in value), "invalid-last4")
    if "expiry" in fields:
        expiry = fields["expiry"]
        require(isinstance(expiry, str) and len(expiry) == 7 and expiry[4] == "-"
                and all("0" <= c <= "9" for c in expiry[:4] + expiry[5:])
                and 1 <= int(expiry[5:]) <= 12, "invalid-expiry-month-year")
    return "accepted"


def convert_to_reference(item, fields):
    validate_reference(fields, item.assets)
    return Item(item.item_id, kind="card_reference", revision=item.revision + 1,
                fields={key: AcceptedField(value, "manual_user_entered", None)
                        for key, value in fields.items()})


@dataclass
class Profile:
    revision: int = 1
    fields: dict = field(default_factory=dict)


def update_profile(profile, values):
    allowed = {"display_name", "legal_name", "birth_date", "email", "phone", "address", "country"}
    require(set(values) <= allowed, "unsupported-profile-field")
    result = copy.deepcopy(profile)
    result.fields.update(values)
    result.revision += 1
    return result


def select_all_ids(items):
    return tuple(sorted(key for key, item in items.items() if item.kind == "identity" and item.active))


def select_ids(ids, items):
    unique = tuple(sorted(set(ids)))
    require(0 < len(unique) <= 10, "item-count-limit")
    require(all(key in items and items[key].kind == "identity" and items[key].active
                for key in unique), "not-active-identity")
    return unique


def email_limits(item_count, sizes):
    require(0 < item_count <= 10, "item-count-limit")
    require(0 < len(sizes) <= 10, "attachment-count-limit")
    require(all(isinstance(size, int) and not isinstance(size, bool) and size > 0 for size in sizes),
            "invalid-output-size")
    require(sum(sizes) <= EMAIL_RAW_CAP, "email-raw-limit")
    # Encoded body lower bound only: real MIME headers/line breaks increase this.
    return sum(4 * ((size + 2) // 3) for size in sizes)


@dataclass(frozen=True)
class BatchEntry:
    item_id: str
    revision: int
    assets: tuple[Asset, ...]
    plan: tuple[Asset, ...] | None


@dataclass(frozen=True)
class Batch:
    entries: tuple[BatchEntry, ...]
    mode: str
    selection_generation: int = 1


@dataclass(frozen=True)
class BatchProof:
    vault_id: str
    session_id: int
    serial: int
    generation: int
    navigation: int
    expires: int
    batch: Batch


@dataclass(frozen=True)
class Output:
    name: str
    covers: frozenset[tuple[str, Asset]]
    raw_size: int
    mode: str
    verified_renderer_evidence: bool
    rendered_page_pixels: tuple[int, ...] = ()


def freeze_batch(ids, items, mode, plans):
    require(mode in {"redacted", "original"}, "explicit-format-required")
    entries = []
    for key in select_ids(ids, items):
        item = items[key]
        require(item.body_ready and item.ancestry_ready and not item.conflict and item.assets,
                "member-unresolved")
        require(len(item.assets) <= 8 and all(0 < asset.byte_length <= 25 * MIB for asset in item.assets)
                and sum(asset.byte_length for asset in item.assets) <= 100 * MIB, "source-byte-limit")
        plan = plans.get(key)
        if mode == "redacted":
            require(plan == item.assets, "mask-review-required")
        entries.append(BatchEntry(key, item.revision, item.assets, plan))
    return Batch(tuple(entries), mode)


def prepare_batch(batch, items, plans, outputs, source_available,
                  current_selection_generation=1, capability="attachment-composer",
                  session=None, authorization=None):
    require(session is not None and session.valid_batch(authorization, batch),
            "batch-local-action-required")
    require(capability in {"attachment-composer", "attachment-share"},
            "attachment-capability-unavailable")
    require(batch.selection_generation == current_selection_generation, "selection-stale")
    for entry in batch.entries:
        item = items.get(entry.item_id)
        require(item is not None and item.active and item.body_ready and item.ancestry_ready
                and not item.conflict, "member-unresolved")
        require(item.revision == entry.revision and item.assets == entry.assets, "batch-stale")
        require(all(asset in source_available for asset in entry.assets), "source-unavailable")
        if batch.mode == "redacted":
            require(plans.get(entry.item_id) == entry.plan == entry.assets, "mask-review-required")
    required = {(entry.item_id, asset) for entry in batch.entries for asset in entry.assets}
    coverage = [pair for output in outputs for pair in output.covers]
    require(all(output.covers for output in outputs) and set(coverage) == required
            and len(coverage) == len(required), "output-coverage-mismatch")
    require(all(output.mode == batch.mode for output in outputs), "no-format-fallback")
    require(all(output.verified_renderer_evidence for output in outputs), "output-verification-failed")
    if batch.mode == "redacted":
        require(all(output.rendered_page_pixels for output in outputs), "render-evidence-missing")
    rendered = [pixels for output in outputs for pixels in output.rendered_page_pixels]
    require(len(rendered) <= 10, "rendered-page-limit")
    require(all(type(pixels) is int and 0 < pixels <= 12_000_000 for pixels in rendered),
            "rendered-pixel-limit")
    email_limits(len(batch.entries), [output.raw_size for output in outputs])
    return tuple(outputs)


def handoff(prepared, capability, observed):
    # Outcome/capability abstraction only. This function does NOT recheck fresh
    # session/action state before a native grant. T07/T16 must prove that race and
    # the deliberately narrow ExportLease across actual system handoff.
    require(bool(prepared), "batch-not-prepared")
    require(capability in {"attachment-composer", "attachment-share"},
            "attachment-capability-unavailable")
    require(observed in {"handedOff", "queuedByMailApp", "dismissed", "unknown", "failed"},
            "unobservable-outcome")
    return observed


class Checks:
    def __init__(self):
        self.count = 0
        self.labels = set()

    def equal(self, label, actual, expected):
        if label in self.labels:
            raise RuntimeError("duplicate expectation label: " + label)
        self.labels.add(label)
        self.count += 1
        if actual != expected:
            raise AssertionError(f"{label}: expected {expected!r}, got {actual!r}")

    def rejects(self, label, code, call):
        try:
            call()
        except Rejected as exc:
            self.equal(label, str(exc), code)
        else:
            self.equal(label, "accepted", code)


def demo_items():
    a = Asset("demo:asset-a", "demo:digest-a", "demo:context-a")
    b = Asset("demo:asset-b", "demo:digest-b", "demo:context-b")
    items = {"demo:id-a": Item("demo:id-a", assets=(a,)),
             "demo:id-b": Item("demo:id-b", assets=(b,))}
    for key, kind in [("demo:profile", "profile"), ("demo:travel", "travel_document"),
                      ("demo:card-reference", "card_reference"), ("demo:kit", "recovery_kit")]:
        items[key] = Item(key, kind=kind)
    return items


def run_fixtures(checks):
    data = json.loads((Path(__file__).resolve().parents[1] / "design/contracts/wallet-fixtures.json").read_text())
    require(data["fixture_version"] == 1, "unsupported-fixture-version")
    for case in data["cases"]:
        kind = case["kind"]
        try:
            if kind == "review":
                item = demo_items()["demo:id-a"]
                new, codes = review(item, {"number": (case["candidate"], item.assets[0])},
                                    {"number": (case["decision"], case.get("edited"))})
                actual = {"persisted": new.fields["number"].value if "number" in new.fields else None,
                          "code": codes["number"]}
            elif kind == "card_reference":
                actual = validate_reference(case["fields"], case["assets"])
            elif kind == "selection":
                actual = list(select_ids(case["ids"], demo_items()))
            elif kind == "limits":
                email_limits(case["items"], case["sizes"])
                actual = "accepted"
            elif kind == "route":
                actual = handoff(("symbolic-prepared-file",), case["capability"], case["observed"])
            else:
                raise RuntimeError("unrecognized fixture kind")
        except Rejected as exc:
            actual = str(exc)
        checks.equal("fixture: " + case["name"], actual, case["expected"])
    return len(data["cases"])


def main():
    checks = Checks()
    fixture_count = run_fixtures(checks)
    items = demo_items()
    item = items["demo:id-a"]
    asset = item.assets[0]
    candidates = {"accepted": ("DEMO-ACCEPTED-NOT-VALID", asset),
                  "rejected": ("DEMO-REJECTED-NOT-VALID", asset),
                  "pending": ("DEMO-PENDING-NOT-VALID", asset)}
    accepted, codes = review(item, candidates,
                             {"accepted": ("accept", None), "rejected": ("reject", None)})
    snapshot = json.dumps(durable_item(accepted), sort_keys=True)
    checks.equal("accepted subset only", set(accepted.fields), {"accepted"})
    checks.equal("rejected value absent from durable projection", candidates["rejected"][0] in snapshot, False)
    checks.equal("unreviewed value absent from durable projection", candidates["pending"][0] in snapshot, False)
    checks.equal("decision codes do not retain values", any(v[0] in json.dumps(codes) for v in candidates.values()), False)
    checks.equal("safe detail does not embed accepted value", candidates["accepted"][0] in json.dumps(safe_detail(accepted)), False)
    for event in ("lock", "background", "navigate", "capture"):
        session = Session(drafts=copy.deepcopy(candidates))
        session.invalidate(event)
        checks.equal("draft disposal " + event, session.drafts, {})
    checks.rejects("source-bound candidate stale", "candidate-source-stale", lambda: review(
        item, {"number": ("DEMO-NOT-VALID", replace(asset, digest="demo:other"))}, {"number": ("accept", None)}))
    discarded, _ = review(item, {"number": ("STALE-REJECTED-DEMO", replace(asset, digest="demo:old"))},
                          {"number": ("reject", None)})
    checks.equal("discarding stale candidate remains possible", discarded.fields, {})
    checks.rejects("field UTF8 bound", "field-byte-limit", lambda: review(
        item, {"number": ("é" * 1025, asset)}, {"number": ("accept", None)}))

    # Finite matrix: two accepted provenance states x two actions x seven invalidators.
    lease_cases = 0
    for provenance, action, event in itertools.product(
            ("manual_user_entered", "user_confirmed_candidate"), ("reveal", "copy"),
            ("lock", "background", "navigate", "capture", "revision", "source", "expiry")):
        lease_cases += 1
        current = copy.deepcopy(item)
        current.fields["number"] = AcceptedField("DEMO-NUMBER-NOT-VALID", provenance, asset)
        session = Session()
        lease = session.authorize(current, "number", action, True)
        prefix = f"lease {provenance}/{action}/{event}"
        checks.equal(prefix + " starts without exposure", session.effects, [])
        if event in {"lock", "background", "navigate", "capture"}:
            session.invalidate(event)
        elif event == "revision":
            current.revision += 1
        elif event == "source":
            current = replace_source(current, (replace(asset, transform="demo:geometry-v2"),))
        else:
            session.tick = lease.expires
        checks.equal(prefix + " late callback rejected", session.complete(lease, current, action, "number"), "stale-action")
        checks.equal(prefix + " no late effect", session.effects, [])
    current = copy.deepcopy(item)
    current.fields["number"] = AcceptedField("0000-DEMO-NOT-VALID", "manual_user_entered", asset)
    current.fields["other"] = AcceptedField("OTHER-DEMO-NOT-VALID", "manual_user_entered", asset)
    session = Session()
    lease = session.authorize(current, "number", "copy", True)
    checks.equal("scope mismatch field", session.complete(lease, current, "copy", "other"), "stale-action")
    checks.equal("scope mismatch action", session.complete(lease, current, "reveal", "number"), "stale-action")
    checks.equal("valid scoped copy", session.complete(lease, current, "copy", "number"), "completed")
    checks.equal("copy includes requested field only", session.effects, [("copy", "0000-DEMO-NOT-VALID")])
    checks.equal("duplicate copy callback cannot repeat write", session.complete(lease, current, "copy", "number"), "stale-action")
    checks.equal("duplicate callback preserves one external effect", len(session.effects), 1)
    checks.rejects("account session is not presence", "local-presence-required", lambda: session.authorize(current, "number", "copy", False))
    checks.rejects("capture already active blocks authorization", "action-unavailable", lambda: Session(capture=True).authorize(current, "number", "copy", True))
    stale = replace_source(current, (replace(asset, digest="demo:new-source"),))
    checks.rejects("stale confirmed source disables quick copy", "unconfirmed-or-stale-field", lambda: Session().authorize(stale, "number", "copy", True))
    manual = copy.deepcopy(current)
    manual.fields["number"] = replace(manual.fields["number"], source=None)
    checks.equal("manual retention needs explicit choice", replace_source(manual, (), False).fields["number"].stale, True)
    checks.equal("manual field explicitly retained", replace_source(manual, (), True).fields["number"].stale, False)
    owner = Session()
    owned = owner.authorize(current, "number", "reveal", True)
    checks.equal("uncompleted reveal exposes nothing", owner.visible_value(owned, current), "concealed")
    checks.equal("another vault cannot consume lease", Session(vault_id="demo:vault-b").complete(owned, current, "reveal", "number"), "stale-action")
    checks.equal("another session cannot consume lease", Session().complete(owned, current, "reveal", "number"), "stale-action")
    other = copy.deepcopy(current)
    other.item_id = "demo:other-item"
    checks.equal("another item cannot consume lease", owner.complete(owned, other, "reveal", "number"), "stale-action")
    checks.equal("unknown grant cannot consume lease", owner.complete(replace(owned, serial=999), current, "reveal", "number"), "stale-action")
    for event in ("lock", "background", "navigate", "capture", "revision", "source", "expiry"):
        shown, active_item = Session(), copy.deepcopy(current)
        token = shown.authorize(active_item, "number", "reveal", True)
        checks.equal("visible setup " + event, shown.complete(token, active_item, "reveal", "number"), "completed")
        checks.equal("visible value before " + event, shown.visible_value(token, active_item), "0000-DEMO-NOT-VALID")
        if event in {"lock", "background", "navigate", "capture"}:
            shown.invalidate(event)
        elif event == "revision":
            active_item.revision += 1
        elif event == "source":
            active_item = replace_source(active_item, (replace(asset, digest="demo:replacement"),))
        else:
            shown.tick = token.expires
        checks.equal("active reveal concealed after " + event, shown.visible_value(token, active_item), "concealed")

    cloud = copy.deepcopy(items["demo:id-b"])
    cloud.policy = Policy().promoted(True).acknowledged()
    items[cloud.item_id] = cloud
    trip = Trip()
    add_member(trip, cloud)
    baseline = cloud_projection(trip, items)
    local = items["demo:id-a"]
    add_member(trip, local)
    checks.equal("local member leaves cloud projection unchanged", cloud_projection(trip, items), baseline)
    checks.equal("local member belongs only to overlay", (trip.local_members, trip.cloud_members), ({local.item_id}, {cloud.item_id}))
    checks.equal("membership never promotes item", local.policy, Policy())
    for attr in ("title", "thumbnail", "subject"):
        setattr(local, attr, "LOCAL-ONLY-SENTINEL-" + attr)
        checks.equal("local derivative noninterference " + attr, cloud_projection(trip, items), baseline)
    local.assets = (Asset("LOCAL-ONLY-ASSET", "LOCAL-ONLY-HASH", "LOCAL-ONLY-CONTEXT"),)
    checks.equal("local source hashes excluded", cloud_projection(trip, items), baseline)
    stale_trip = copy.deepcopy(trip)
    stale_trip.cloud_members.add(local.item_id)
    checks.equal("outbox rechecks current policy", cloud_projection(stale_trip, items)["members"], [cloud.item_id])
    serialized = json.dumps(cloud_projection(stale_trip, items), sort_keys=True)
    checks.equal("no local IDs or derivatives in serialized projection", any(
        value in serialized for value in [local.item_id, local.title, local.thumbnail, local.subject,
                                          local.assets[0].asset_id, local.assets[0].digest]), False)
    checks.rejects("implicit promotion rejected", "explicit-promotion-required", lambda: local.policy.promoted(False))
    pending = local.policy.promoted(True)
    checks.equal("pending is not device-only", pending.badge(), "cloud-pending")
    checks.equal("uncertain restore is not global absence", restore_policy(Policy()).badge(), "this-device-history-unknown")
    known = pending.acknowledged()
    checks.equal("older local backup cannot downgrade known publication", restore_policy(Policy(), known).published, True)
    checks.equal("older local backup cannot downgrade known intent", restore_policy(Policy(), known).intent, True)
    checks.equal("old pending snapshot cannot downgrade published badge", restore_policy(pending, known).badge(), "cloud-copies-may-remain")
    checks.equal("promotion intent is idempotent", known.promoted(True), known)
    checks.equal("restore uncertainty retained", restore_policy(Policy(), known).uncertain, True)
    checks.equal("fresh restore preserves sync-off intent", restore_policy(Policy()).intent, False)
    checks.rejects("publication evidence requires intent", "invalid-policy-state", lambda: Policy(published=True))

    # Exact offline key: changing any member/source/version prevents old success.
    target = offline_key(trip, items)
    all_assets = {asset for _, _, assets in target[3] for asset in assets}
    checks.equal("verified current offline set complete", finish_offline(target, trip, items, all_assets), "complete")
    checks.equal("missing local bytes partial", finish_offline(target, trip, items, set()), "partial")
    changed_cases = 0
    for change in ("trip-revision", "overlay", "member-revision", "asset-id", "digest", "context", "geometry", "byte-length", "new-member"):
        changed_cases += 1
        t, it = copy.deepcopy(trip), copy.deepcopy(items)
        if change == "trip-revision":
            t.revision += 1
        elif change == "overlay":
            t.overlay_generation += 1
        elif change == "member-revision":
            it[local.item_id].revision += 1
        elif change == "new-member":
            added = Item("demo:new-member", assets=(Asset("demo:new-asset", "demo:new-digest", "demo:new-context"),))
            it[added.item_id] = added
            add_member(t, added)
        else:
            field_name = {"asset-id": "asset_id", "digest": "digest", "context": "context", "geometry": "transform", "byte-length": "byte_length"}[change]
            it[local.item_id].assets = (replace(it[local.item_id].assets[0], **{field_name: 256 if change == "byte-length" else "demo:changed"}),)
        checks.equal("old offline callback " + change, finish_offline(target, t, it, all_assets), "stale")
    for flag in ("body_ready", "ancestry_ready", "conflict", "active"):
        it = copy.deepcopy(items)
        setattr(it[local.item_id], flag, flag == "conflict")
        checks.equal("unresolved offline member " + flag, finish_offline(target, trip, it, all_assets), "incomplete")
    pins = Pins()
    source = local.assets[0]
    reasons = (trip.trip_id, "demo:trip-b", "manual", "reader", "export", "backup", "local-original")
    for reason in reasons:
        pins.add(source, reason)
    before_items = copy.deepcopy(items)
    unlink(trip, local.item_id)
    checks.equal("unlink never mutates canonical items", items, before_items)
    delete_trip(trip, pins)
    checks.equal("delete trip never mutates canonical items", items, before_items)
    checks.equal("delete one trip preserves other reasons", pins.owners[source], set(reasons) - {trip.trip_id})
    for reason in reasons[1:-1]:
        pins.release(reason)
        checks.equal("shared bytes retained after releasing " + reason, pins.removable(source), False)
    pins.release("local-original")
    checks.equal("cleanup only after every owner released", pins.removable(source), True)

    profile = update_profile(Profile(), {"legal_name": "Fictional Profile Name", "email": "fictional@example.invalid"})
    checks.equal("private profile edit never mutates IDs/travel", items, before_items)
    checks.equal("profile is a distinct record", profile.fields["legal_name"], "Fictional Profile Name")
    checks.rejects("profile cannot store authentication field", "unsupported-profile-field", lambda: update_profile(profile, {"cvv": "NOT-A-CODE"}))
    choices = demo_items()
    checks.rejects("source-bearing conversion cannot retain card image", "unsupported-card-data", lambda: convert_to_reference(choices["demo:id-a"], {"last4": "0427"}))
    checks.rejects("non-UI full PAN alias rejected", "unsupported-card-data", lambda: validate_reference({"number": "DEMO-NOT-A-CARD"}, ()))
    checks.rejects("non-JSON bytes cannot enter reference value", "invalid-reference-field-value", lambda: validate_reference({"issuer": b"DEMO-NOT-A-CARD"}, ()))
    checks.rejects("invalid UTF8 surrogate cannot enter reference", "invalid-reference-field-value", lambda: validate_reference({"issuer": "\ud800"}, ()))
    checks.rejects("reference assets must be an empty sequence", "unsupported-card-data", lambda: validate_reference({"last4": "0427"}, None))
    checks.rejects("reference expiry cannot be exact date", "invalid-expiry-month-year", lambda: validate_reference({"last4": "0427", "expiry": "2031-04-01"}, ()))
    checks.rejects("reference expiry month bounded", "invalid-expiry-month-year", lambda: validate_reference({"last4": "0427", "expiry": "2031-13"}, ()))
    choices["demo:deleted-id"] = Item("demo:deleted-id", active=False)
    checks.equal("select all excludes profile/card/travel/kit/deleted", select_all_ids(choices), ("demo:id-a", "demo:id-b"))
    checks.equal("base64 expansion counted as lower bound", email_limits(1, [EMAIL_RAW_CAP]), 8 * MIB)
    checks.rejects("zero attachment is not success", "attachment-count-limit", lambda: email_limits(1, []))
    checks.rejects("negative symbolic size rejected", "invalid-output-size", lambda: email_limits(1, [-1]))
    plans = {key: choices[key].assets for key in ("demo:id-a", "demo:id-b")}
    batch = freeze_batch(["demo:id-a", "demo:id-a", "demo:id-b"], choices, "redacted", plans)
    export_session = Session()
    export_proof = export_session.authorize_batch(batch, True)

    def prepare(*args, **kwargs):
        kwargs.setdefault("session", export_session)
        kwargs.setdefault("authorization", export_proof)
        return prepare_batch(*args, **kwargs)

    outputs = tuple(Output("Fictional ID copy.pdf", frozenset({(entry.item_id, asset)}), 128,
                           "redacted", True, (1000,)) for entry in batch.entries for asset in entry.assets)
    available = {asset for entry in batch.entries for asset in entry.assets}
    prepared = prepare(batch, choices, plans, outputs, available)
    checks.equal("batch contains unique canonical IDs", tuple(e.item_id for e in batch.entries), ("demo:id-a", "demo:id-b"))
    checks.equal("complete reviewed batch prepares exact outputs", prepared, outputs)
    checks.equal("one scoped proof covers entire batch", len(export_session.batch_grants), 1)
    checks.rejects("redacted export requires local proof", "batch-local-action-required", lambda: prepare_batch(batch, choices, plans, outputs, available))
    originals = freeze_batch(["demo:id-a", "demo:id-b"], choices, "original", {})
    original_outputs = tuple(replace(output, mode="original", rendered_page_pixels=()) for output in outputs)
    checks.rejects("original export requires same local proof gate", "batch-local-action-required", lambda: prepare_batch(originals, choices, {}, original_outputs, available))
    checks.rejects("redacted proof cannot authorize originals", "batch-local-action-required", lambda: prepare(originals, choices, {}, original_outputs, available))
    original_proof = export_session.authorize_batch(originals, True)
    checks.equal("explicit original proof allows bounded passthrough", prepare(originals, choices, {}, original_outputs, available, authorization=original_proof), original_outputs)
    checks.rejects("account session alone cannot authorize batch", "local-presence-required", lambda: export_session.authorize_batch(batch, False))
    ten_pages = (replace(outputs[0], rendered_page_pixels=(12_000_000,) * 5), replace(outputs[1], rendered_page_pixels=(12_000_000,) * 5))
    checks.equal("ten rendered pages across batch admitted", prepare(batch, choices, plans, ten_pages, available), ten_pages)
    eleven_pages = (replace(outputs[0], rendered_page_pixels=(1,) * 6), replace(outputs[1], rendered_page_pixels=(1,) * 5))
    checks.rejects("rendered page cap is aggregate not per item", "rendered-page-limit", lambda: prepare(batch, choices, plans, eleven_pages, available))
    checks.rejects("each rendered page pixel cap", "rendered-pixel-limit", lambda: prepare(batch, choices, plans, (replace(outputs[0], rendered_page_pixels=(12_000_001,)), outputs[1]), available))
    checks.rejects("redacted output cannot omit render accounting", "render-evidence-missing", lambda: prepare(batch, choices, plans, (replace(outputs[0], rendered_page_pixels=()), outputs[1]), available))
    original_eleven = tuple(replace(output, mode="original") for output in eleven_pages)
    checks.rejects("original choice never resets accumulated render page count", "rendered-page-limit", lambda: prepare(originals, choices, {}, original_eleven, available, authorization=original_proof))
    oversized = copy.deepcopy(choices)
    oversized["demo:id-a"].assets = (replace(oversized["demo:id-a"].assets[0], byte_length=25 * MIB + 1),)
    checks.rejects("original passthrough still source bounded", "source-byte-limit", lambda: freeze_batch(["demo:id-a"], oversized, "original", {}))
    for event in ("lock", "background", "navigate", "capture", "expiry"):
        late = Session()
        token = late.authorize_batch(batch, True)
        if event == "expiry":
            late.tick = token.expires
        else:
            late.invalidate(event)
        checks.rejects("late batch action " + event, "batch-local-action-required", lambda: prepare(batch, choices, plans, outputs, available, session=late, authorization=token))
    checks.rejects("no silent omission", "output-coverage-mismatch", lambda: prepare(batch, choices, plans, outputs[:-1], available))
    checks.rejects("no duplicate output coverage", "output-coverage-mismatch", lambda: prepare(batch, choices, plans, outputs + outputs[:1], available))
    checks.rejects("no undeclared empty-coverage output", "output-coverage-mismatch", lambda: prepare(batch, choices, plans, outputs + (Output("undeclared.pdf", frozenset(), 1, "redacted", True),), available))
    checks.rejects("missing original stops selected batch", "source-unavailable", lambda: prepare(batch, choices, plans, outputs, set()))
    checks.rejects("redaction verification failure stops batch", "output-verification-failed", lambda: prepare(batch, choices, plans, (replace(outputs[0], verified_renderer_evidence=False),) + outputs[1:], available))
    checks.rejects("redaction cannot fall back to original", "no-format-fallback", lambda: prepare(batch, choices, plans, tuple(replace(o, mode="original") for o in outputs), available))
    checks.rejects("absent mask stops preparation", "mask-review-required", lambda: freeze_batch(["demo:id-a"], choices, "redacted", {}))
    checks.rejects("changed mask invalidates frozen batch", "mask-review-required", lambda: prepare(batch, choices, {}, outputs, available))
    changed = copy.deepcopy(choices)
    changed["demo:id-a"].revision += 1
    checks.rejects("changed source or selection revision stops batch", "batch-stale", lambda: prepare(batch, changed, plans, outputs, available))
    checks.rejects("changed selection invalidates late preparation", "selection-stale", lambda: prepare(batch, choices, plans, outputs, available, current_selection_generation=2))
    checks.rejects("check actual attachment route before preparation", "attachment-capability-unavailable", lambda: prepare(batch, choices, plans, outputs, available, capability="mailto"))
    for flag in ("body_ready", "ancestry_ready", "conflict"):
        unresolved = copy.deepcopy(choices)
        setattr(unresolved["demo:id-a"], flag, flag == "conflict")
        checks.rejects("batch unresolved " + flag, "member-unresolved", lambda: prepare(batch, unresolved, plans, outputs, available))
    for capability in ("none", "mailto", "text-only"):
        checks.rejects("attachment capability " + capability, "attachment-capability-unavailable", lambda: handoff(prepared, capability, "handedOff"))
    for outcome in ("handedOff", "queuedByMailApp", "dismissed", "unknown", "failed"):
        checks.equal("observable handoff " + outcome, handoff(prepared, "attachment-composer", outcome), outcome)
    for outcome in ("Sent", "sent", "delivered"):
        checks.rejects("never invent delivery " + outcome, "unobservable-outcome", lambda: handoff(prepared, "attachment-composer", outcome))
    checks.rejects("no handoff before prepared batch", "batch-not-prepared", lambda: handoff((), "attachment-composer", "handedOff"))
    print(json.dumps({"status": "PASS", "explicit_helper_counted_expectations": checks.count,
                      "fixture_cases": fixture_count, "lease_matrix_cases": lease_cases,
                      "offline_mutation_cases": changed_cases,
                      "bounds": {"identity_items": 10, "attachments": 10,
                                 "email_raw_bytes": EMAIL_RAW_CAP, "lease_ticks": LEASE_TICKS,
                                 "rendered_pages_per_batch": 10, "pixels_per_rendered_page": 12_000_000},
                      "limits": "Documentation-only symbolic evidence; no app crypto, storage, network, provider or platform proof."}, indent=2))


if __name__ == "__main__":
    main()
