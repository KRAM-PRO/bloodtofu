terraform {
  required_providers {
    random = {
      source  = "hashicorp/random"
      version = "3.9.1"
    }
  }
}

variable "prefix" {
  type    = string
  default = "LAB"
}

variable "sizes" {
  type = map(number)
  default = {
    east = 2
    west = 1
  }
}

variable "zones" {
  type    = list(string)
  default = ["a", "b"]
}

module "pool" {
  source   = "./pool"
  for_each = var.sizes
  prefix   = lower("${var.prefix}-${each.key}")
  size     = each.value
}

module "id" {
  source = "./id"
  count  = length(var.zones)
  zone   = var.zones[count.index]
}

resource "random_pet" "edge" {
  for_each = toset(var.zones)
  prefix   = "${lower(var.prefix)}-${each.value}"
}

resource "random_pet" "replica" {
  count  = length(var.zones)
  prefix = module.id[count.index].tag
}

output "first" {
  value = module.pool["east"].names[0]
}

output "name" {
  value = upper(random_pet.edge["a"].id)
}

output "replicas" {
  value = random_pet.replica[*].id
}
