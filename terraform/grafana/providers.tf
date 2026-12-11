terraform {
  required_version = "~> 1.17"
  required_providers {
    grafana = { source = "grafana/grafana", version = "~> 5.2" }
  }
}

# Auth: export GRAFANA_AUTH=<service account token> (Editor role). Never in a file.
provider "grafana" {
  url = "https://nightstalker5699.grafana.net"
}
