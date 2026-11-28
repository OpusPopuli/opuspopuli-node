# =============================================================================
# Public map shapes — edge cache and method guard (opuspopuli#1498)
# =============================================================================
#
# The region worker publishes each build of the map shapes to the node's
# Supabase Storage as content-addressed JSON:
#
#   shapes/<fingerprint>/region.json, county-<fips>.json   max-age 1 year
#   shapes/manifest.json  (names the current fingerprint)  max-age 60s
#
# A versioned file never changes, so the edge may keep it for as long as the
# origin says; only the manifest has to come back to the Studio. Cloudflare
# does not cache .json by default, hence the cache rule.
#
# NOTE: a zone has ONE ruleset per phase. If the zone already has a cache or
# custom-firewall ruleset made in the dashboard, `terraform plan` will
# conflict: import it (`terraform import cloudflare_ruleset.<name>
# zone/<zone_id>/<ruleset_id>`) and fold its rules in here instead.
# -----------------------------------------------------------------------------

resource "cloudflare_ruleset" "shapes_cache" {
  count       = local.shapes_assets ? 1 : 0
  zone_id     = var.cloudflare_zone_id
  name        = "${local.name_prefix} shapes cache"
  description = "Cache the published map shapes at the edge, honouring the origin's max-age"
  kind        = "zone"
  phase       = "http_request_cache_settings"

  rules {
    description = "Cache published shapes"
    expression  = "(http.host eq \"${local.assets_hostname}\" and starts_with(http.request.uri.path, \"${local.shapes_path}\"))"
    action      = "set_cache_settings"
    enabled     = true

    action_parameters {
      cache = true

      # The origin's Cache-Control decides: a year for a versioned file,
      # a minute for the manifest.
      edge_ttl {
        mode = "respect_origin"
      }
      browser_ttl {
        mode = "respect_origin"
      }

      # While the Studio is unreachable, keep serving the last good manifest
      # rather than failing the map; revalidation catches up when it returns.
      serve_stale {
        disable_stale_while_updating = false
      }
    }
  }
}

resource "cloudflare_ruleset" "shapes_methods" {
  count       = local.shapes_assets ? 1 : 0
  zone_id     = var.cloudflare_zone_id
  name        = "${local.name_prefix} assets read-only"
  description = "The assets host is read-only"
  kind        = "zone"
  phase       = "http_request_firewall_custom"

  # Storage already refuses an anonymous write to the bucket; this keeps
  # anything but a read from reaching the Studio at all.
  rules {
    description = "Block non-read methods on the assets host"
    expression  = "(http.host eq \"${local.assets_hostname}\" and not http.request.method in {\"GET\" \"HEAD\" \"OPTIONS\"})"
    action      = "block"
    enabled     = true
  }
}
