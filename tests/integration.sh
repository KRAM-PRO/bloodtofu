#!/bin/sh
# Real provider, temporary project. No cloud account or IaC CLI required.
set -eu
umask 077
unset TF_WORKSPACE TF_DATA_DIR TF_CLI_ARGS TF_CLI_ARGS_init TF_CLI_ARGS_apply TF_CLI_ARGS_destroy TF_CLI_ARGS_plan
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
bin="$root/btofu"
[ -x "$bin" ] || { echo "Build btofu first" >&2; exit 1; }
scratch=$(mktemp -d "${TMPDIR:-/tmp}/bloodtofu-test.XXXXXXXX")
trap 'rm -rf "$scratch"' EXIT
trap 'exit 1' INT TERM
cd "$scratch"
cp "$root/examples/random_pet/main.tf" .
state=terraform.tfstate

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
jq -e '.version == 4 and .resources == []' "$state" >/dev/null

cat >main.tf <<'EOF'
resource "random_pet" "test" {
  length    = 3
  prefix    = "demo"
  separator = "_"
}
output "custom" { value = random_pet.test.id }
EOF
"$bin" apply >custom.log
cat custom.log
grep -Eq '^custom = "demo_[a-z]+_[a-z]+_[a-z]+"$' custom.log
"$bin" destroy --yes
jq -e '.version == 4 and .resources == []' "$state" >/dev/null
"$bin" destroy --yes

# All managed resources and both implicit and explicit edges.
cp "$root/examples/all/main.tf" main.tf
"$bin" validate
"$bin" plan >plan.log
grep -q '10 to add' plan.log
BTOFU_TRACE=1 "$bin" apply >all.log 2>rpc.log
test "$(grep -c 'rpc: ApplyResourceChange' rpc.log)" -eq 10
grep -q '^password = (sensitive)' all.log
jq -e '
  (.resources | length) == 10 and
  (.outputs.password.sensitive == true) and
  (.resources | map(select(.type=="random_password"))[0].instances[0] |
    .schema_version == 3 and (.sensitive_attributes|length)==2) and
  (.resources | map(select(.type=="random_bytes"))[0].instances[0] |
    (.sensitive_attributes|length)==2) and
  (.resources | map(select(.type=="random_shuffle"))[0].instances[0].dependencies |
    contains(["random_pet.label","random_id.tag","random_uuid.scope","random_integer.words"]))
' "$state" >/dev/null
jq -e --rawfile logs all.log --rawfile trace rpc.log '
  .outputs.password.value as $password |
  (($logs + $trace) | contains($password) | not)
' "$state" >/dev/null
cp "$state" before.json
"$bin" apply >again.log
grep -q 'No changes' again.log
cmp "$state" before.json

# A dependency-only edit must update the reverse deletion order without
# replacing the instances or rotating their generated values.
sed 's/resource "random_uuid7" "v7" {}/resource "random_uuid7" "v7" { depends_on = [random_uuid4.v4] }/' "$root/examples/all/main.tf" >main.tf
BTOFU_TRACE=1 "$bin" apply >graph.log 2>rpc.log
grep -q 'dependencies will change' graph.log
if grep -q 'ApplyResourceChange' rpc.log; then exit 1; fi
jq -e --slurpfile prev before.json '
  (.resources | map(.instances[0].attributes)) == ($prev[0].resources | map(.instances[0].attributes)) and
  (.resources | map(select(.type=="random_uuid7"))[0].instances[0].dependencies == ["random_uuid4.v4"])
' "$state" >/dev/null
cp "$root/examples/all/main.tf" main.tf
"$bin" apply >graph.log
grep -q 'dependencies will change' graph.log
cp "$state" before.json

# Invalid graphs, unsafe outputs and state conflicts fail before writing.
printf 'resource "random_uuid" "cycle" { depends_on = [random_uuid.cycle] }\n' >bad.tf
reject apply
grep -q 'cycle' out.log
printf 'resource "random_pet" "other" { prefix = random_id.missing.hex }\n' >bad.tf
reject apply
grep -q 'unknown resource' out.log
printf 'output "leak" { value = random_password.credential.result }\n' >bad.tf
reject plan
grep -q 'sensitive' out.log
: >bad.tf
touch .terraform.tfstate.lock.info
reject apply
grep -q 'locked' out.log
mv .terraform.tfstate.lock.info simulated-lock
cmp "$state" before.json

"$bin" destroy --yes >destroy.log
cmp "$state.backup" before.json
jq -e '.resources == [] and .outputs == {}' "$state" >/dev/null
# Require order along the full chain, independent of order among siblings.
awk '/^Created:/ {p[$2]=NR} END {exit !(p["random_uuid.scope"] > 0 &&
  p["random_uuid.scope"] < p["random_id.tag"] && p["random_id.tag"] < p["random_pet.label"] &&
  p["random_pet.label"] < p["random_shuffle.zones"])}' all.log
awk '/^Destroyed:/ {p[$2]=NR} END {exit !(p["random_shuffle.zones"] > 0 &&
  p["random_shuffle.zones"] < p["random_pet.label"] && p["random_pet.label"] < p["random_id.tag"] &&
  p["random_id.tag"] < p["random_uuid.scope"])}' destroy.log

# A modified provider must fail verification before any plugin code runs.
set -- .bloodtofu/random-3.9.1-*.zip
printf corrupt >>"$1"

reject schema
grep -q 'SHA-256 mismatch' out.log
echo "Integration passed."
