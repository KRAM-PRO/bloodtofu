#!/bin/sh
# Real provider, temporary project. No cloud account or IaC CLI required.
set -eu
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
bin="$root/btofu"
[ -x "$bin" ] || { echo "Build btofu first" >&2; exit 1; }
scratch=$(mktemp -d "${TMPDIR:-/tmp}/bloodtofu-test.XXXXXXXX")
trap 'rm -rf "$scratch"' EXIT
trap 'exit 1' INT TERM
cd "$scratch"
cp "$root/examples/random_pet/main.tf" .
state=.bloodtofu/state.json

reject() {
    if "$bin" "$@" >out.log 2>&1; then
        echo "Expected failure: $*" >&2
        exit 1
    fi
    grep -q '^error:' out.log || { cat out.log >&2; exit 1; }
}

reject plan
grep -q 'missing provider' out.log
"$bin" init
"$bin" schema >schema.log
grep -q 'random_pet' schema.log
"$bin" validate
BTOFU_TRACE=1 "$bin" plan >plan.log 2>rpc.log
cat plan.log
grep -q '1 to add' plan.log
grep -q 'rpc: PlanResourceChange' rpc.log
if grep -q 'ApplyResourceChange' rpc.log; then exit 1; fi
test ! -e "$state"

BTOFU_TRACE=1 "$bin" apply >first.log 2>rpc.log
cat first.log
grep -q 'rpc: ApplyResourceChange' rpc.log
grep -Eq '^name = "[a-z]+-[a-z]+"$' first.log
cp "$state" before.json
"$bin" plan >plan.log
grep -q 'No changes' plan.log
BTOFU_TRACE=1 "$bin" apply >again.log 2>rpc.log
cat again.log
grep -q 'No changes' again.log
grep -q 'rpc: ReadResource' rpc.log
if grep -q 'ApplyResourceChange' rpc.log; then exit 1; fi
test "$(grep '^name =' first.log)" = "$(grep '^name =' again.log)"
cmp "$state" before.json

reject destroy
grep -q 'confirm deletion' out.log
sed 's/length = 2/length = 3/' "$root/examples/random_pet/main.tf" >main.tf
reject apply
grep -q 'replacement' out.log
cmp "$state" before.json
printf '{invalid' >"$state"
reject apply
grep -q 'cannot decode' out.log
cp before.json "$state"
"$bin" destroy --yes
test ! -e "$state"

cat >main.tf <<'EOF'
resource "random_pet" "test" {
  length    = 3
  prefix    = "demo"
  separator = "_"
}
EOF
"$bin" apply >custom.log
cat custom.log
grep -Eq '^random_pet.test.id = "demo_[a-z]+_[a-z]+_[a-z]+"$' custom.log
"$bin" destroy --yes
test ! -e "$state"
"$bin" destroy --yes

# A modified provider must fail verification before any plugin code runs.
set -- .bloodtofu/random-3.9.1-*.zip
printf corrupt >>"$1"

reject schema
grep -q 'SHA-256 mismatch' out.log
echo "Integration passed."
