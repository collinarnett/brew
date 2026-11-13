{ ... }:
{
  flake.modules.nixos.printing =
    { config, lib, ... }:
    let
      cfg = config.brew.printing;
    in
    {
      options.brew.printing.enable = lib.mkEnableOption "CUPS printing with mDNS printer discovery";
      config = lib.mkIf cfg.enable {
        services.printing.enable = true;
        # Network printers advertise themselves over DNS-SD; nss-mdns resolves
        # their .local names and the open firewall lets the mDNS replies in.
        services.avahi = {
          enable = true;
          nssmdns4 = true;
          openFirewall = true;
        };
      };
    };
}
