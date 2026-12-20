{
  name = "power";
  description = "Power telemetry collection: CPU RAPL package/core watts, hwmon/GPU sensors, battery, exposed as JSON for the proxy dashboard and Prometheus";
  category = "hardware";
  tags = [ "hardware" "power" "monitoring" "metrics" "rapl" "hwmon" "battery" ];
  provides = [ "my.system.power" ];
  expects = [ "my.services.proxy" ];
  complexity = "medium";
  tested = true;
  maintainer = "seanc";
}
