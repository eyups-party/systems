resource "netbird_group" "personal" {
  name = "personal"
}

resource "netbird_group" "thinky" {
  name = "thinky"
}

resource "netbird_group" "konata" {
  name = "konata"
}

resource "netbird_policy" "personal_to_thinky_tcp" {
  name = "personal-to-thinky-tcp"

  rule {
    name          = "personal-to-thinky-tcp"
    bidirectional = false
    protocol      = "tcp"
    ports         = ["22", "443"]
    sources       = [netbird_group.personal.id]
    destinations  = [netbird_group.thinky.id]
  }
}

resource "netbird_policy" "personal_to_thinky_udp" {
  name = "personal-to-thinky-udp"

  rule {
    name          = "personal-to-thinky-udp"
    bidirectional = false
    protocol      = "udp"
    ports         = ["443"]
    sources       = [netbird_group.personal.id]
    destinations  = [netbird_group.thinky.id]
  }
}

resource "netbird_policy" "personal_to_konata_tcp" {
  name = "personal-to-konata-tcp"

  rule {
    name          = "personal-to-konata-tcp"
    bidirectional = false
    protocol      = "tcp"
    ports         = ["22"]
    sources       = [netbird_group.personal.id]
    destinations  = [netbird_group.konata.id]
  }
}
