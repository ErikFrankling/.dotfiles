# Built-in front camera for Samsung Galaxy Book6 Pro (NP944XJG-KG4SE):
# SmartSens SC200PC sensor (ACPI HID SSLC2000) on Intel Panther Lake IPU7.
#
# Upstream Linux 7.3.x ships intel_ipu7 / intel_ipu7_isys, but lacks both
# the SC200PC V4L2 subdev driver and the SSLC2000 entry in ipu-bridge.c.
# Source driver from https://github.com/z4ziggy/galaxybook6-camera (GPL-2.0);
# WirePlumber hide-raw-V4L2 rule from https://github.com/Jabbslad/sc200pc-linux.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  kernel = config.boot.kernelPackages.kernel;

  sc200pc-driver = pkgs.stdenv.mkDerivation {
    pname = "sc200pc-camera";
    version = "0.1.0-${kernel.version}";
    __structuredAttrs = true;

    src = ./camera;

    nativeBuildInputs = kernel.moduleBuildDependencies;

    hardeningDisable = [
      "format"
      "pic"
    ];

    postUnpack =
      lib.optionalString (lib.versionAtLeast kernel.version "7.4") ''
        # nix-update-doctor: 2026-12-30 Linux 7.4 passes a struct v4l2_subdev_client_info
        # as the second argument of the pad ops set_fmt and get_selection (the
        # build failed with "incompatible pointer type" on 7.4).
        sed -i -E '/^static int sc200pc_(set_format|get_selection)\(/ s/struct v4l2_subdev \*sd,/struct v4l2_subdev *sd, const struct v4l2_subdev_client_info *ci,/' \
          "$sourceRoot/sc200pc.c"
      ''
      + ''
      # Extract matching ipu-bridge.c from the exact kernel source so this
      # keeps working across linuxPackages_latest updates without network access.
      tar -xf ${kernel.src} --wildcards --strip-components=5 -C "$sourceRoot" \
        '*/drivers/media/pci/intel/ipu-bridge.c'
      if ! grep -q '"SSLC2000"' "$sourceRoot/ipu-bridge.c"; then
        sed -i 's|\(ipu_supported_sensors\[\] = {\)|\1\n\t/* SmartSens SC200PC (Samsung Galaxy Book6) */\n\tIPU_SENSOR_CONFIG("SSLC2000", 1, 390000000),|' \
          "$sourceRoot/ipu-bridge.c"
        grep -q '"SSLC2000"' "$sourceRoot/ipu-bridge.c"
      fi
    '';

    makeFlags = config.boot.kernelPackages.kernelModuleMakeFlags ++ [
      "INSTALL_MOD_PATH=${placeholder "out"}"
      "KERNELRELEASE=${kernel.modDirVersion}"
    ];

    buildPhase = ''
      runHook preBuild
      make -C "${kernel.dev}/lib/modules/${kernel.modDirVersion}/build" M="$PWD" "''${makeFlags[@]}" modules
      runHook postBuild
    '';

    installPhase = ''
      runHook preInstall
      make -C "${kernel.dev}/lib/modules/${kernel.modDirVersion}/build" M="$PWD" "''${makeFlags[@]}" modules_install
      runHook postInstall
    '';

    meta = with lib; {
      description = "SmartSens SC200PC (SSLC2000) webcam driver + patched ipu-bridge for Samsung Galaxy Book6";
      license = licenses.gpl2Only;
      platforms = [ "x86_64-linux" ];
    };
  };

  sc200pcTuning = ''
    # SPDX-License-Identifier: CC0-1.0
    # SmartSens SC200PC (Samsung Galaxy Book6 front camera), libcamera SoftISP tuning.
    %YAML 1.1
    ---
    version: 1
    algorithms:
      - BlackLevel:
          # Measured: 64 at 10 bits (in 16-bit units)
          blackLevel: 4096
      - Awb:
      - Adjust:
      - Agc:
    ...
  '';
in
{
  boot.extraModulePackages = [ sc200pc-driver ];
  boot.kernelModules = [ "sc200pc" ];

  # Hide the 32 raw Intel IPU7 ISYS V4L2 capture nodes from WirePlumber so
  # browsers and PipeWire apps only see the working libcamera SoftISP camera.
  services.pipewire.wireplumber.extraConfig."50-ipu7-hide-v4l2" = {
    "monitor.v4l2.rules" = [
      {
        matches = [
          {
            "device.name" = "~v4l2_device.pci-0000_00_05.0*";
          }
        ];
        actions = {
          update-props = {
            "device.disabled" = true;
          };
        };
      }
    ];
  };

  # Provide the SC200PC tuning YAML for libcamera (0.8+ uses ipa/softisp,
  # earlier releases used ipa/simple) and point WirePlumber/PipeWire at it.
  environment.etc."libcamera/ipa/softisp/sc200pc.yaml".text = sc200pcTuning;
  environment.etc."libcamera/ipa/simple/sc200pc.yaml".text = sc200pcTuning;

  systemd.user.services.wireplumber.environment.LIBCAMERA_IPA_CONFIG_PATH =
    "/etc/libcamera/ipa:${pkgs.libcamera}/share/libcamera/ipa";
  systemd.user.services.pipewire.environment.LIBCAMERA_IPA_CONFIG_PATH =
    "/etc/libcamera/ipa:${pkgs.libcamera}/share/libcamera/ipa";

  # Firefox needs PipeWire camera support enabled to use libcamera cameras
  # through xdg-desktop-portal instead of raw /dev/video* nodes.
  programs.firefox.policies.Preferences."media.webrtc.camera.allow-pipewire" = {
    Value = true;
    Status = "locked";
  };

  # Useful CLI tool (`cam -l`) for quick camera diagnostics.
  environment.systemPackages = [ pkgs.libcamera ];
}
