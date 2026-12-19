##! Fails when a tree that upstream owns differs from upstream.lock.json.

use fork

let drift = fork.drift(p".", "HEAD")?
for row in drift { eprint $row }
exit 1 unless drift.is_empty()
print "lint: antt, rattle, skills and x86-model match upstream"
