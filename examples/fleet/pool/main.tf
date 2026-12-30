variable "prefix" { type = string }
variable "size" { type = number }

resource "random_pet" "member" {
  count  = var.size
  prefix = format("%s-%02d", var.prefix, count.index + 1)
}

output "names" {
  value = random_pet.member[*].id
}
