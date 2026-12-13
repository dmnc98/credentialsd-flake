self:
{
  config,
  options,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.programs.credentialsd;

  # Settings for Firefox-family browsers managed through home-manager's mkFirefoxModule
  # (programs.firefox, programs.zen-browser, ...).
  #
  # The native messaging host is registered through `mozilla.firefoxNativeMessagingHosts`
  # below rather than per browser: on Linux, browsers wrapped by nixpkgs' wrapFirefox
  # (Zen) symlink their hosts into ~/.mozilla/native-messaging-hosts on every launch,
  # replacing the link Home Manager owns there and breaking the next activation.
  browserConfig = {
    policies.ExtensionSettings.${cfg.package.firefoxExtension.addonId} = {
      installation_mode = "force_installed";
      install_url = "file://${cfg.package.firefoxExtension}";
    };
  };

  mkBrowserOption =
    name:
    lib.mkOption {
      type = lib.types.bool;
      default = options.programs ? ${name} && config.programs.${name}.enable;
      defaultText = lib.literalExpression "config.programs.${name}.enable";
      description = "Wire the credentialsd helper extension and native messaging host into `programs.${name}`.";
    };

  browsers = [
    "firefox"
    "zen-browser"
  ];

  wiredBrowsers = lib.filter (name: options.programs ? ${name}) browsers;

  manifest = "xyz.iinuwa.credentialsd_helper.json";
  manifestPath =
    if pkgs.stdenv.hostPlatform.isDarwin then
      "Library/Mozilla/NativeMessagingHosts/${manifest}"
    else
      ".mozilla/native-messaging-hosts/${manifest}";
in
{
  options.programs.credentialsd = {
    enable = lib.mkEnableOption "credentialsd browser integration";

    package = lib.mkOption {
      type = lib.types.package;
      default = self.packages.${pkgs.stdenv.hostPlatform.system}.credentialsd;
      defaultText = lib.literalExpression "credentialsd.packages.\${system}.credentialsd";
      description = "The credentialsd package to use.";
    };
  }
  // lib.genAttrs browsers mkBrowserOption;

  config = lib.mkIf cfg.enable {
    programs = lib.genAttrs wiredBrowsers (name: lib.mkIf cfg.${name} browserConfig);

    # One Home Manager-owned manifest in the directory every Firefox-family browser reads.
    mozilla.firefoxNativeMessagingHosts = lib.mkIf (lib.any (name: cfg.${name}) browsers) [
      cfg.package
    ];

    # Remove a manifest symlink left by a wrapFirefox launcher (older generations of
    # this module put the host in Zen's wrapper), so it isn't reported as clobbered.
    # Only a link straight into a credentialsd store path is touched.
    home.activation.credentialsdRemoveStaleManifest = lib.hm.dag.entryBefore [ "checkLinkTargets" ] ''
      manifest="$HOME/${manifestPath}"
      if [[ -L $manifest ]]; then
        case "$(readlink "$manifest")" in
          ${builtins.storeDir}/*-credentialsd-*/lib/mozilla/native-messaging-hosts/${manifest})
            run rm $VERBOSE_ARG "$manifest" ;;
        esac
      fi
    '';
  };
}
