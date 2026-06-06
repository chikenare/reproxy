import 'dart:io';

/// Returns the device's primary LAN IPv4 address.
///
/// Prefers a non-loopback, non-link-local IPv4 address (the kind other devices
/// on the same network can reach). Falls back to `0.0.0.0` if none is found.
Future<String> deviceIp() async {
  final interfaces = await NetworkInterface.list(
    type: InternetAddressType.IPv4,
    includeLoopback: false,
    includeLinkLocal: false,
  );

  for (final interface in interfaces) {
    for (final address in interface.addresses) {
      if (!address.isLoopback && !address.isLinkLocal) {
        return address.address;
      }
    }
  }

  return InternetAddress.anyIPv4.address;
}
