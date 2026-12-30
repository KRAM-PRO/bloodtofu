variable "zone" { type = string }

resource "random_id" "token" {
  prefix      = "${var.zone}-"
  byte_length = 2
}

output "tag" { value = random_id.token.hex }
