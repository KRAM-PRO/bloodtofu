#!/bin/sh
# Exercise real providers only in this test's private local workspaces.
set -eu
umask 077
unset TF_WORKSPACE TF_DATA_DIR TF_CLI_ARGS TF_CLI_ARGS_init TF_CLI_ARGS_apply TF_CLI_ARGS_destroy TF_CLI_ARGS_plan
unset TF_VAR_prefix TF_VAR_sizes TF_VAR_zones TF_VAR_word TF_VAR_secret
export CHECKPOINT_DISABLE=1 TF_IN_AUTOMATION=1
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
bin="$root/btofu"
tofu=${TOFU:-tofu}
command -v "$tofu" >/dev/null
scratch=$(mktemp -d "${TMPDIR:-/tmp}/bloodtofu-language.XXXXXXXX")
trap 'rm -rf "$scratch"' EXIT
trap 'exit 1' INT TERM
cd "$scratch"
cp "$root/examples/fleet/main.tf" .
cp -R "$root/examples/fleet/pool" "$root/examples/fleet/id" .
state=terraform.tfstate

reject() {
    if "$bin" "$@" >reject.log 2>&1; then
        echo 'Expected a rejected operation.' >&2
        exit 1
    fi
}

check_tofu() {
    "$tofu" plan -no-color -detailed-exitcode -input=false >tofu.log
}

cat >collections.tf <<'EOF'
output "keys" { value = keys(var.sizes) }
output "values" { value = values(var.sizes) }
output "zones" { value = concat(var.zones, var.zones) }
output "nested" { value = { names = [var.zones] } }
output "merged" { value = merge(var.sizes, var.sizes) }
output "unique" { value = toset(var.zones) }
output "empty" { value = tolist([]) }
EOF
"$bin" init
"$tofu" init -no-color -input=false >init.log
"$bin" validate >validate.log
grep -q 'Valid graph: 9 resources' validate.log
"$bin" plan >plan.log
grep -q '9 to add' plan.log
test ! -e "$state"
"$bin" apply >apply.log
jq -e '
  ([.resources[].instances[]] | length) == 9 and
  (.resources | map(select(.name=="edge"))[0].instances | map(.index_key)) == ["a","b"] and
  (.resources | map(select(.module=="module.pool[\"east\"]"))[0].instances | map(.index_key)) == [0,1] and
  (.resources | map(select(.name=="replica"))[0].instances[1].dependencies) == ["module.id.random_id.token"] and
  (.outputs.first.value | startswith("lab-east-01-")) and
  .outputs.replicas.type == ["tuple", ["string","string"]]
' "$state" >/dev/null
cp "$state" nine.json
"$bin" apply >again.log
grep -q 'No changes' again.log
check_tofu
cmp "$state" nine.json

# Grow one child, then remove keys at all four repetition sites.
"$bin" apply -var='sizes={west=1,east=3}' >grow.log
grep -q '1 to add' grow.log
cp "$state" ten.json
printf 'sizes = { east = 1 }\nzones = ["a"]\n' >scale.auto.tfvars
"$bin" plan >reduce.log
grep -q '6 to destroy' reduce.log
reject apply
grep -q 'apply --yes' reject.log
cmp "$state" ten.json
"$bin" apply --yes >reduced.log
cmp "$state.backup" ten.json
jq -e --slurpfile prev nine.json '
  def instances:
    [.resources[] as $r | $r.instances[] |
      {module:$r.module,type:$r.type,name:$r.name,key:.index_key,attributes:.attributes}];
  instances as $now | ($prev[0] | instances) as $old |
  ($now | length) == 4 and ($now - $old) == [] and .lineage == $prev[0].lineage
' "$state" >/dev/null
awk '/^Destroyed:/ {p[$2]=NR} END {exit !(p["random_pet.replica[1]"] > 0 &&
    p["random_pet.replica[1]"] < p["module.id[1].random_id.token"])}' reduced.log
check_tofu
mv scale.auto.tfvars scaled.inputs
"$bin" apply >restore.log
grep -q '5 to add' restore.log
check_tofu
echo 'Stable count and for_each addresses passed growth, removal and restoration.'

# Read a fresh OpenTofu state and leave it completely unchanged.
"$tofu" destroy -auto-approve -input=false -no-color >destroy.log
"$tofu" apply -auto-approve -input=false -no-color >create.log
cp "$state" imported.json
"$bin" plan >plan.log
"$bin" apply >again.log
grep -q 'No changes' plan.log
grep -q 'No changes' again.log
cmp "$state" imported.json
reject apply -var 'zones=42'
grep -q 'invalid type' reject.log
reject apply -var 'unknown=x'
grep -q 'undeclared' reject.log
reject apply --yes -var 'sizes={east=0}'
grep -q 'index out of range' reject.log
printf 'module "bad" { source = "./bad" }\n' >bad.tf
mkdir bad
printf 'module "again" { source = "../bad" }\n' >bad/main.tf
reject apply
grep -q 'recursive module' reject.log
: >bad.tf
cmp "$state" imported.json
"$bin" destroy --yes >destroy.log
echo 'Bidirectional state compatibility and invalid configuration checks passed.'

# A project written by 0.2.0 needs no conversion or refresh of IDs.
if [ -n "${BTOFU_V2:-}" ]; then
    mkdir previous
    cp -R .bloodtofu previous/
    cp "$root/examples/all/main.tf" previous/
    (
        cd previous
        "$BTOFU_V2" apply >old.log
        cp "$state" before.json
        "$bin" apply >current.log
        grep -q 'No changes' current.log
        cmp "$state" before.json
    )
    echo 'The ten resources from 0.2.0 retained their original state.'
fi

# Check each layer, including command line order, with no resource side effects.
mkdir inputs
cp -R .bloodtofu inputs/
cd inputs
cat >main.tf <<'EOF'
variable "word" {
  type    = string
  default = "default"
}
output "word" { value = upper(var.word) }
EOF
expect_word() {
    expected=$1
    shift
    "$bin" plan "$@" >word.log
    # Apply once to examine the value, then require a stable plan.
    "$bin" apply "$@" >word.log
    grep -Fxq "word = \"$expected\"" word.log
    "$bin" plan "$@" >word.log
    grep -q 'No changes' word.log
}
expect_word DEFAULT
export TF_VAR_word=env
expect_word ENV
printf 'word = "tfvars"\n' >terraform.tfvars
expect_word TFVARS
printf '{"word":"json"}\n' >terraform.tfvars.json
expect_word JSON
printf 'word = "first"\n' >01.auto.tfvars
printf '{"word":"auto"}\n' >02.auto.tfvars.json
expect_word AUTO
printf 'word = "file"\n' >explicit.tfvars
expect_word FILE -var word=cli -var-file=explicit.tfvars
expect_word CLI -var-file explicit.tfvars -var=word=cli
printf 'variable "secret" { type = string sensitive = true }\noutput "secret" { value = lower(var.secret) }\n' >private.tf
reject plan -var secret=never-print-this
grep -q 'sensitive' reject.log
if grep -q 'never-print-this' reject.log; then exit 1; fi
printf 'variable "secret" { type = string sensitive = true }\noutput "secret" { value = lower(var.secret) sensitive = true }\n' >private.tf
BTOFU_TRACE=1 "$bin" apply -var secret=never-print-this >private.log 2>&1
grep -q '^secret = (sensitive)' private.log
if grep -q 'never-print-this' private.log; then exit 1; fi
jq -e '.outputs.secret.sensitive == true' "$state" >/dev/null
echo 'Variable precedence, typed overrides and sensitive outputs passed.'
