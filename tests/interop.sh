#!/bin/sh
# The CLI below is an independent test oracle. BloodTofu never shells out to it.
set -eu
umask 077
unset TF_WORKSPACE TF_DATA_DIR TF_CLI_ARGS TF_CLI_ARGS_init TF_CLI_ARGS_apply TF_CLI_ARGS_destroy TF_CLI_ARGS_plan
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
bin="$root/btofu"
tofu=${TOFU:-tofu}
command -v "$tofu" >/dev/null
scratch=$(mktemp -d "${TMPDIR:-/tmp}/bloodtofu-interop.XXXXXXXX")
trap 'rm -rf "$scratch"' EXIT
trap 'exit 1' INT TERM
export CHECKPOINT_DISABLE=1 TF_IN_AUTOMATION=1
cd "$scratch"
cp "$root/examples/all/main.tf" .
"$tofu" version | head -1
"$bin" init
"$tofu" init -no-color -input=false >init.log

"$bin" apply >created.log
cp terraform.tfstate original.json
"$tofu" plan -no-color -input=false -detailed-exitcode >check.log
cmp original.json terraform.tfstate
"$tofu" destroy -auto-approve -input=false -no-color >destroy.log
jq -e '.resources==[]' terraform.tfstate >/dev/null
echo 'BloodTofu -> OpenTofu: unchanged plan and successful destruction.'

"$tofu" apply -auto-approve -input=false -no-color >apply.log
cp terraform.tfstate original.json
"$bin" plan >plan.log
grep -q 'No changes' plan.log
"$bin" apply >again.log
grep -q 'No changes' again.log
cmp original.json terraform.tfstate
# Add a resource in BloodTofu, retaining the existing instances byte-for-value.
printf 'resource "random_uuid4" "extra" { depends_on = [random_pet.label] }\n' >extra.tf
"$bin" apply >extend.log
jq -e --slurpfile prev original.json '
  .lineage == $prev[0].lineage and .serial > $prev[0].serial and
  .terraform_version == $prev[0].terraform_version and
  (.resources|map(select(.name!="extra"))) == $prev[0].resources
' terraform.tfstate >/dev/null
"$tofu" plan -no-color -input=false -detailed-exitcode >check.log
"$bin" destroy --yes >destroy.log
jq -e '.resources==[]' terraform.tfstate >/dev/null
echo 'OpenTofu -> BloodTofu -> OpenTofu: unchanged plan, extension and deletion passed.'

# Optional migration fixture from an actual v0.1.0 binary.
if [ -n "${BTOFU_V1:-}" ]; then
    mkdir migration
    cp -R .bloodtofu .terraform .terraform.lock.hcl migration/
    cd migration
    cp "$root/examples/random_pet/main.tf" .
    "$BTOFU_V1" apply >first.log
    cp .bloodtofu/state.json legacy.json
    "$bin" migrate-state
    cmp legacy.json .bloodtofu/state.json
    "$bin" plan >second.log
    test "$(grep '^name =' first.log)" = "$(grep '^name =' second.log)"
    "$tofu" plan -no-color -input=false -detailed-exitcode >check.log
    if "$bin" migrate-state >repeat.log 2>&1; then exit 1; fi
    echo 'Legacy migration preserved the ID and source state.'
fi
