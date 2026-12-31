# Phase 11 alert rules (knowledge 07 §4.6). Site down is the synthetic check's own alert, not here.
# Grafana compares: each query returns a number (A), a threshold expression (B) decides.
# Alerts go to the default notification policy, which emails the account address.

data "grafana_data_source" "prom" {
  name = "grafanacloud-nightstalker5699-prom"
}

resource "grafana_folder" "fitnessbuddy" {
  title = "fitnessbuddy"
}

locals {
  rules = {
    "Backup failed" = {
      expr = "max(cnpg_collector_last_failed_backup_timestamp) - max(cnpg_collector_last_available_backup_timestamp)"
      op   = "gt", threshold = 0, for = "0s"
      text = "The last CNPG backup failed. Check kubectl cnpg status fitnessbuddy-db -n fitnessbuddy."
    }
    "Backup stale" = {
      expr = "time() - max(cnpg_collector_last_available_backup_timestamp)"
      op   = "gt", threshold = 93600, for = "30m" # 26 h: daily backup plus 2 h slack
      text = "No successful CNPG backup in 26 hours."
    }
    "DB disk above 80%" = {
      expr = "sum(container_fs_usage_bytes{id=\"/\", device=\"/dev/root\", pool=\"db\"}) / sum(container_fs_limit_bytes{id=\"/\", device=\"/dev/root\", pool=\"db\"})"
      op   = "gt", threshold = 0.8, for = "15m"
      text = "The DB node's root disk is over 80% full."
    }
    "High 5xx rate" = {
      expr = "(sum(rate(http_server_requests_seconds_count{outcome=\"SERVER_ERROR\"}[5m])) or vector(0)) / sum(rate(http_server_requests_seconds_count[5m]))"
      op   = "gt", threshold = 0.05, for = "10m"
      text = "Over 5% of API requests return 5xx."
    }
    "Swap high on app node" = {
      expr = "sum(node_swap_usage_bytes{pool=\"app\"})"
      op   = "gt", threshold = 1e9, for = "15m"
      text = "The app node uses over 1 GB of swap. Spring is short of RAM."
    }
    "App memory above 90%" = {
      expr = "max(pod_memory_working_set_bytes{namespace=\"fitnessbuddy\", pod=~\"fitnessbuddy-.*\", pod!~\"fitnessbuddy-db-.*\"})"
      op   = "gt", threshold = 566231040, for = "15m" # 90% of the 600Mi limit in deployment.yaml: change both together
      text = "Spring uses over 90% of its memory limit. On 2026-12-31 it froze and restarted at 99%."
    }
    "Metrics gone" = {
      expr = "count(up{job=\"prometheus.scrape.kubelet\"} == 1) or vector(0)"
      op   = "lt", threshold = 1, for = "10m"
      text = "No kubelet scrape succeeds. Alloy or its node is down, so no other rule can fire."
    }
  }
}

resource "grafana_rule_group" "fitnessbuddy" {
  name             = "fitnessbuddy"
  folder_uid       = grafana_folder.fitnessbuddy.uid
  interval_seconds = 60

  dynamic "rule" {
    for_each = local.rules
    content {
      name           = rule.key
      condition      = "B"
      for            = rule.value.for
      no_data_state  = "OK" # a query with no data stays quiet; "Metrics gone" catches silence
      exec_err_state = "Error"
      annotations    = { summary = rule.value.text }

      data {
        ref_id         = "A"
        datasource_uid = data.grafana_data_source.prom.uid
        relative_time_range {
          from = 600
          to   = 0
        }
        model = jsonencode({ refId = "A", expr = rule.value.expr, instant = true })
      }
      data {
        ref_id         = "B"
        datasource_uid = "__expr__"
        relative_time_range {
          from = 0
          to   = 0
        }
        model = jsonencode({
          refId      = "B"
          type       = "threshold"
          expression = "A"
          conditions = [{ evaluator = { type = rule.value.op, params = [rule.value.threshold] } }]
        })
      }
    }
  }
}
