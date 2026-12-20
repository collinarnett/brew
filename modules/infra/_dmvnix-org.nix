{ lib, ... }:
let
  domain = "dmvnix.org";
  zone_id = lib.tf.ref "data.aws_route53_zone.dmvnix_org.zone_id";

  # GitHub Pages serves the dmvnix/dmvnix.org repository at these addresses:
  # https://docs.github.com/en/pages/configuring-a-custom-domain-for-your-github-pages-site/managing-a-custom-domain-for-your-github-pages-site
  pagesIpv4 = [
    "185.199.108.153"
    "185.199.109.153"
    "185.199.110.153"
    "185.199.111.153"
  ];
  pagesIpv6 = [
    "2606:50c0:8000::153"
    "2606:50c0:8001::153"
    "2606:50c0:8002::153"
    "2606:50c0:8003::153"
  ];
in
{
  resource.aws_route53domains_registered_domain.dmvnix_org = {
    domain_name = domain;
    auto_renew = true;
  };

  data.aws_route53_zone.dmvnix_org.name = domain;

  resource.aws_route53_record = {
    dmvnix_org_a = {
      inherit zone_id;
      name = domain;
      type = "A";
      ttl = 3600;
      records = pagesIpv4;
      allow_overwrite = true;
    };
    dmvnix_org_aaaa = {
      inherit zone_id;
      name = domain;
      type = "AAAA";
      ttl = 3600;
      records = pagesIpv6;
      allow_overwrite = true;
    };
    www_dmvnix_org_cname = {
      inherit zone_id;
      name = "www.${domain}";
      type = "CNAME";
      ttl = 3600;
      records = [ "dmvnix.github.io" ];
      allow_overwrite = true;
    };
  };
}
