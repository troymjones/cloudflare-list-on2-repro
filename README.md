# Minimal reproduction: `cloudflare_list` O(n²) slowness on large inline `items`

A `cloudflare_list` with a large inline `items` set is pathologically slow on every
plan and apply. The cost is client-side CPU in the provider, not the Cloudflare API.

Measured on a real 3,251-item IP list (provider v5.21.1, Terraform 1.15.8):

| Operation | Time |
|---|---|
| `terraform apply` (create) | **10m11s** |
| `terraform plan` (no-change refresh) | minutes, provider process >100% CPU |
| `terraform destroy` (`-refresh=false`) | 42s |

The Cloudflare API is healthy the whole time (individual list-item calls return in
seconds). The time is spent in local CPU inside the provider plugin.

## Requirements

- A Cloudflare account and an API token with **Account Filter Lists: Edit**.
- Terraform >= 1.5.

## Run it

```bash
export CLOUDFLARE_API_TOKEN='<token with Account Filter Lists: Edit>'
terraform init

# Start small to see it is already slow, then scale to watch it bend super-linearly.
time terraform apply -auto-approve -var account_id=<ACCOUNT_ID> -var item_count=1000
time terraform apply -auto-approve -var account_id=<ACCOUNT_ID> -var item_count=3251

# No-change refresh is also slow, and this is the daily cost:
time terraform plan -var account_id=<ACCOUNT_ID> -var item_count=3251
```

While a plan/apply runs, in another shell:

```bash
# The provider plugin process sits above 100% CPU (compute-bound, not waiting on the API):
ps -eo pid,%cpu,comm | grep terraform-provider-cloudflare
```

To see the mechanism directly:

```bash
TF_LOG_CORE=off TF_LOG_PROVIDER=debug TF_LOG_PATH=refresh.log \
  terraform plan -var account_id=<ACCOUNT_ID> -var item_count=3251
grep -c "semantic equality" refresh.log
```

For a 3,251-item list this prints ~6,510 lines of
`Value switched to prior value due to semantic equality logic`, roughly two per item.

## Root cause

`items` is a `schema.SetNestedAttribute` backed by
`customfield.NestedObjectSet[ListItemModel]`
(`internal/services/list/schema.go`, `internal/services/list/model.go`).

On every `ReadResource`, terraform-plugin-framework reconciles semantic equality for
the set. Sets have no positional index, so `ValueSemanticEqualitySetElements`
(`internal/fwschemadata/value_semantic_equality_set.go`) matches each of N proposed
elements against all N prior elements: O(n²), about 10.6M iterations for 3,251 items.
This runs even though no field in `ListItemModel` implements semantic equality, so
every comparison is a no-op. That dead work is the entire cost.

## Fixes

1. Upstream, preferred: short-circuit the framework's set/list/map semantic-equality
   reconciliation when no element type implements a `*ValuableWithSemanticEquals`
   interface. Behavior-preserving, fixes every large `SetNestedAttribute`, no provider
   schema change. (Companion terraform-plugin-framework issue linked from the tracking
   issue.)
2. Provider-side: generate `items` as an ordered `ListNestedAttribute`, as PR #7012
   already did for `cloudflare_account_token`/`cloudflare_api_token` policies (~90x).
   That needs canonical reordering on read plus a state migration, since the list-items
   API sorts by IP rather than config order.

## Prior symptom reports (never root-caused or fixed)

- #4566 (5,700 items = 7-10 min/plan) and its duplicate #4293, both v4-era, closed.
