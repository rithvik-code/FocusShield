import Foundation

/// Generates a minimal DNS-over-HTTPS .mobileconfig profile payload.
/// Installation requires user consent in Settings; this only creates the file.
struct DoHProfileHelper {
    static func mobileConfig(serverURL: String) -> String {
        return """
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>PayloadType</key><string>Configuration</string>
  <key>PayloadVersion</key><integer>1</integer>
  <key>PayloadIdentifier</key><string>com.focusshield.doh</string>
  <key>PayloadDisplayName</key><string>FocusShield DNS</string>
  <key>PayloadContent</key>
  <array>
    <dict>
      <key>PayloadType</key><string>com.apple.dnsSettings.managed</string>
      <key>PayloadVersion</key><integer>1</integer>
      <key>PayloadIdentifier</key><string>com.focusshield.doh.settings</string>
      <key>PayloadUUID</key><string>12345678-1234-1234-1234-123456789abc</string>
      <key>DNSSettings</key>
      <dict>
        <key>DNSProtocol</key><string>HTTPS</string>
        <key>ServerURL</key><string>\(serverURL)</string>
      </dict>
    </dict>
  </array>
</dict>
</plist>
"""
    }
}
