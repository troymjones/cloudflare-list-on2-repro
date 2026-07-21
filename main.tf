variable "account_id" {
  type        = string
  description = "Cloudflare account ID. The API token needs Account Filter Lists: Edit."
}

variable "item_count" {
  type        = number
  default     = 3251
  description = "Number of inline IP items. Cost scales super-linearly; try 500, then 1000, then 3251."
}

locals {
  # Synthetic unique IPs so the repro needs no data file. cidrhost over a /8
  # yields item_count distinct addresses.
  items = [for i in range(var.item_count) : { ip = cidrhost("10.0.0.0/8", i) }]
}

resource "cloudflare_list" "repro" {
  account_id  = var.account_id
  name        = "on2_repro"
  description = "O(n^2) semantic-equality repro"
  kind        = "ip"

  items = local.items
}
