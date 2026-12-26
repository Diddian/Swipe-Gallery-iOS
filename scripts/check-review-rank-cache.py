#!/usr/bin/env python3
"""Exact Swift source ownership plus a deterministic Python shadow oracle.
The shadow exercises identical rank/set equations, not Swift/PhotoKit runtime.
"""
from pathlib import Path
from bisect import bisect_left
import random, sys
root = Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).resolve().parents[1]
s = (root/'SwipeGallery/GalleryStore.swift').read_text()
a = (root/'SwipeGallery/SwipeGalleryApp.swift').read_text()
select = s.partition('func select(_ asset:')[2].partition('func decide(')[0]
remove = s.partition('private func removeFromReview(')[2].partition('var canReturnLastDecision')[0]
refresh = s.partition('private func refresh(preferredID:')[2].partition('private func refill(')[0]
refill = s.partition('private func refill(')[2].partition('private func prependEarlier(')[0]
prepend = s.partition('private func prependEarlier(')[2].partition('private func find(')[0]
indices = s.partition('private func accessibleDecisionIndices(')[2].partition('private func lowerReviewBound(')[0]
bound = s.partition('private func lowerReviewBound(')[2].partition('func reviewProgress(')[0]
progress = s.partition('func reviewProgress(')[2].partition('private func updateReviewRemaining(')[0]
update = s.partition('private func updateReviewRemaining(')[2].partition('private func save(')[0]
save = s.partition('private func save(')[2].partition('private func openStorageError(')[0]
checks = {
 'O(1) deck membership, not repeated deck scan': 'private var reviewDeckIDs = Set<String>()' in s and 'reviewDeckIDs.contains(asset.localIdentifier)' in select and 'deck.contains' not in select,
 'all deck mutation paths maintain same membership': 'deck.removeAll { decidedIDs.contains($0.localIdentifier) }; reviewDeckIDs.subtract(decidedIDs)' in remove and 'deck = []; reviewDeckIDs.removeAll()' in refresh and 'deck.append(contentsOf: accepted); reviewDeckIDs = included' in refill and 'deck.insert(contentsOf: accepted.reversed(), at: 0); reviewDeckIDs = included' in prepend and 'var included = reviewDeckIDs' in refill and 'var included = reviewDeckIDs' in prepend and 'included.insert(asset.localIdentifier).inserted' in refill and 'included.insert(asset.localIdentifier).inserted' in prepend,
 'deck refill/prepend both reject decided assets': 'ledger.decisions[asset.localIdentifier] == nil' in refill and 'ledger.decisions[asset.localIdentifier] == nil' in prepend,
 'actual accessible source rank rebuilt and cleared together': 'reviewDecidedIndices = accessibleDecisionIndices(Array(ledger.decisions.keys), in: result).sorted()' in refresh and 'reviewRemaining = max(0, result.count - reviewDecidedIndices.count)' in refresh and 'reviewRemaining = nil; reviewDecidedIndices = []' in refresh and 'PHAsset.fetchAssets(withLocalIdentifiers: ids' in indices and 'source.index(of: asset)' in indices and 'index != NSNotFound' in indices,
 'binary lower bound counts only prior decided indices': 'while low < high' in bound and 'low + (high - low) / 2' in bound and 'reviewDecidedIndices[middle] < index' in bound and 'low = middle + 1' in bound and 'high = middle' in bound and 'return low' in bound,
 'header rank reads exact current accessibility, no decision ledger scan': 'ledger.decisions[asset.localIdentifier] == nil' in progress and 'source.index(of: asset)' in progress and 'index != NSNotFound' in progress and 'index + 1 - lowerReviewBound(index)' in progress and '(1...total).contains(position)' in progress and 'accessibleDecisionIndices' not in progress and 'ledger.decisions.keys' not in progress and 'store.reviewProgress(for: asset)' in a,
 'ordinary update diffs ledger identity only, sorted unique index insert': 'update.decisions.keys.filter { ledger.decisions[$0] == nil }' in update and 'ledger.decisions.keys.filter { update.decisions[$0] == nil }' in update and 'Set(accessibleDecisionIndices(removed, in: library))' in update and 'reviewDecidedIndices.removeAll { removedIndices.contains($0) }' in update and 'for index in accessibleDecisionIndices(added, in: library)' in update and 'let insertion = lowerReviewBound(index)' in update and 'reviewDecidedIndices[insertion] != index' in update and 'reviewDecidedIndices.insert(index, at: insertion)' in update,
 'rank cache only changes after durable save or confirmed physical deletion failure path': 'try JSONEncoder().encode(update).write(to: file' in save and save.index('try JSONEncoder().encode(update).write(to: file') < save.index('updateReviewRemaining(for: update)') < save.index('ledger = update') and 'if afterDeletion {\n                updateReviewRemaining(for: update)\n                ledger = update' in save and 'refresh(preferredID: first.localIdentifier)' in s,
}
for name,passed in checks.items(): print(('PASS ' if passed else 'FAIL ')+name)
print(f'{sum(checks.values())}/{len(checks)} exact rank/deck source contracts')
if not all(checks.values()): sys.exit(1)

# Independent shadow of the exact lower-bound loop compared against set oracle.
def lower(arr, index):
    lo, hi, count = 0, len(arr), 0
    while lo < hi:
        count += 1
        mid = lo + (hi-lo)//2
        if arr[mid] < index: lo = mid + 1
        else: hi = mid
    return lo, count

def rank(count, arr, index):
    if index < 0 or index >= count: return None
    n, comparisons = lower(arr,index)
    if n < len(arr) and arr[n] == index: return None
    return (index+1-n, count-len(arr), comparisons)

fixtures = 0
for n in range(1,11):
    for mask in range(1<<n):
        decided = {i for i in range(n) if mask & (1<<i)}
        arr = sorted(decided)
        survivors = [i for i in range(n) if i not in decided]
        for i in range(n):
            answer = rank(n,arr,i)
            if i in decided: assert answer is None
            else: assert answer[:2] == (survivors.index(i)+1,len(survivors))
            fixtures += 1
rng = random.Random(58)
count = 2_000_000
oracle = set(rng.sample(range(count), 100_000)); arr = sorted(oracle)
comparisons = 0; naive_candidates = 0
for _ in range(400):
    # Queue/Keep adds an accessible undecided identity, Return removes one.
    index = rng.randrange(count)
    j,c = lower(arr,index)
    assert j == bisect_left(arr,index)
    if index in oracle:
        oracle.remove(index); arr.pop(j)
    else:
        oracle.add(index); arr.insert(j,index)
    for _ in range(3):
        probe = rng.randrange(count)
        answer = rank(count,arr,probe)
        if answer is None:
            assert probe in oracle
        else:
            expected = (probe+1-sum(i<probe for i in oracle),count-len(oracle))
            assert answer[:2] == expected
            comparisons += answer[2]; naive_candidates += len(oracle)
        fixtures += 1
    assert arr == sorted(oracle)
# Access revocation/reset rebuilds exact source scope; inaccessible IDs aren't counted.
subset = sorted(i for i in oracle if i%7 == 0)
new_mapping = {i: k for k,i in enumerate(range(0,count,7))}
arr = sorted(new_mapping[i] for i in subset)
for probe in (0,1,100,10000,len(new_mapping)-1):
    result=rank(len(new_mapping),arr,probe)
    assert (result is None) == (probe in arr)
    if result is not None: assert result[:2] == (probe+1-sum(i<probe for i in arr),len(new_mapping)-len(arr))
    fixtures += 1
# Membership shadow: append/prepend excludes previously decided/present identities,
# removal subtracts, refresh clears. Never rely on display order for membership.
deck=[]; ids=set(); decided=set()
for _ in range(500):
    op=rng.randrange(4)
    values=[rng.randrange(5000) for _ in range(25)]
    if op in (0,1):
        accepted=[]
        for value in values:
            if value not in ids and value not in decided:
                ids.add(value); accepted.append(value)
        deck=deck+accepted if op==0 else accepted[::-1]+deck
    elif op==2:
        removed=set(values); decided|=removed; ids-=removed; deck=[v for v in deck if v not in removed]
    else:
        deck=[];ids=set()
    assert len(deck)==len(ids) and set(deck)==ids and not ids&decided
    fixtures += 1
print(f'PASS {fixtures:,} shadow cases; 2,000,000-index rank workload; {comparisons:,} binary comparisons vs {naive_candidates:,} linear candidate visits ({naive_candidates/max(1,comparisons):,.1f}× operation-count reduction in rank substep only). Not native wall time or PhotoKit index cost.')
