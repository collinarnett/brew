{ nixosConfigurations }:
{ lib, ... }:
let
  inherit (lib)
    any
    attrValues
    concatMap
    elem
    hasPrefix
    hasSuffix
    head
    listToAttrs
    mapAttrsToList
    nameValuePair
    removeSuffix
    replaceStrings
    unique
    ;

  homelabMachines = lib.filterAttrs (
    _: machine: machine.config.brew.homelab.enable
  ) nixosConfigurations;

  zoneKey = domain: replaceStrings [ "." ] [ "_" ] domain;

  # The addresses nginx binds for a virtual host, resolved in the order the
  # nginx module applies: the vhost's listen, the server's defaultListen,
  # the vhost's listenAddresses, the server's defaultListenAddresses.
  boundAddresses =
    nginx: vhost:
    if vhost.listen != [ ] then
      map (listen: listen.addr) vhost.listen
    else if nginx.defaultListen != [ ] then
      map (listen: listen.addr) nginx.defaultListen
    else if vhost.listenAddresses != [ ] then
      vhost.listenAddresses
    else
      nginx.defaultListenAddresses;

  # A vhost bound to an IPv6 address answers on the machine's yggdrasil
  # address, so its name gets an AAAA record for it. A vhost bound only to
  # IPv4 is reachable through the forwarded public address alone, which
  # r53-ddns keeps current: either under the vhost's own name, or under
  # the updater's first hostname, which the vhost's name then aliases.
  machineRecords =
    machineName: machine:
    let
      inherit (machine.config.services) nginx;
      inherit (machine.config.brew.homelab) domain;
      ddns = machine.config.brew.r53-ddns;
      yggdrasilAddress = machine.config.clan.core.vars.generators.yggdrasil.files.address.value;

      vhostRecords =
        name: vhost:
        let
          host = if vhost.serverName != null then vhost.serverName else name;
          label = removeSuffix ".${domain}" host;
          reachableOverIpv6 = any (hasPrefix "[") (boundAddresses nginx vhost);
          zone_id = lib.tf.ref "data.aws_route53_zone.${zoneKey domain}.zone_id";
        in
        if !(hasSuffix ".${domain}" host) then
          [ ]
        else if reachableOverIpv6 then
          [
            {
              key = "${zoneKey host}_aaaa";
              value = {
                inherit zone_id;
                name = host;
                type = "AAAA";
                ttl = 300;
                records = [ yggdrasilAddress ];
                allow_overwrite = true;
              };
            }
          ]
        else if !ddns.enable || ddns.domain != domain then
          throw "${machineName}: ${host} listens only on IPv4, which needs brew.r53-ddns to publish the address in ${domain}."
        else if elem label ddns.hostnames then
          [ ]
        else
          [
            {
              key = "${zoneKey host}_cname";
              value = {
                inherit zone_id;
                name = host;
                type = "CNAME";
                ttl = 300;
                records = [ "${head ddns.hostnames}.${domain}" ];
                allow_overwrite = true;
              };
            }
          ];
    in
    concatMap (entry: vhostRecords entry.name entry.value) (
      mapAttrsToList nameValuePair nginx.virtualHosts
    );

  records = concatMap (name: machineRecords name homelabMachines.${name}) (
    lib.attrNames homelabMachines
  );

  domains = unique (map (machine: machine.config.brew.homelab.domain) (attrValues homelabMachines));
in
{
  data.aws_route53_zone = listToAttrs (
    map (domain: nameValuePair (zoneKey domain) { name = domain; }) domains
  );

  resource.aws_route53_record = listToAttrs (
    map (record: nameValuePair record.key record.value) records
  );
}
