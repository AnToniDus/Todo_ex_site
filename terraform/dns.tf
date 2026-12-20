# ---------------------------------------------------------------------------
# 4. Public access by name via Route53
#    After the first apply put the 4 name servers from the `name_servers`
#    output into the domain settings at the registrar (one-time step).
# ---------------------------------------------------------------------------

resource "aws_route53_zone" "this" {
  name          = var.domain_name
  force_destroy = true
}

resource "aws_route53_record" "apex" {
  zone_id = aws_route53_zone.this.zone_id
  name    = var.domain_name
  type    = "A"

  alias {
    name                   = aws_lb.this.dns_name
    zone_id                = aws_lb.this.zone_id
    evaluate_target_health = true
  }
}

resource "aws_route53_record" "www" {
  zone_id = aws_route53_zone.this.zone_id
  name    = "www.${var.domain_name}"
  type    = "A"

  alias {
    name                   = aws_lb.this.dns_name
    zone_id                = aws_lb.this.zone_id
    evaluate_target_health = true
  }
}
