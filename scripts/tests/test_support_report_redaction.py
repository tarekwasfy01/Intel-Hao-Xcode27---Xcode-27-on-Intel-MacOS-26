import importlib.util
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "redact-support-report.py"
spec = importlib.util.spec_from_file_location("redact_support_report", SCRIPT)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class RedactionTests(unittest.TestCase):
    def test_system_profiler_identifiers_and_secrets(self):
        source = """Hardware:
    Serial Number (system): C02ABC123XYZ
    Provisioning UDID: 00006000-000A12340E91802E
    Hardware UUID: 12345678-1234-1234-1234-123456789ABC
    Domain UUID: ABCD5678-1234-1234-1234-123456789ABC
    IOPlatformUUID: 98765678-1234-1234-1234-123456789ABC
    UID: 0x0001000E00D2B1D2
    Cable Serial Number: TB-1234567
    Computer Name: Tareks-MBP
    User Name: Tarek Wasfy (tarek)
    Wi-Fi Address: aa:bb:cc:dd:ee:ff
Boot ROM / firmware: 141.0.0.0.0
LAN address: 192.168.1.1
API Key: sensitive-value
URL: https://example.test/?access_token=secret
Path: /Users/testuser/Library/Logs/a.log
"""
        result = module.redact(source, "/Users/testuser")
        for value in ("C02ABC123XYZ", "00006000-000A12340E91802E", "12345678-1234-1234-1234-123456789ABC",
                      "ABCD5678-1234-1234-1234-123456789ABC", "98765678-1234-1234-1234-123456789ABC",
                      "0x0001000E00D2B1D2", "TB-1234567",
                      "Tareks-MBP", "Tarek Wasfy", "aa:bb:cc:dd:ee:ff", "sensitive-value", "=secret",
                      "/Users/testuser"):
            self.assertNotIn(value, result)
        self.assertIn("Serial Number (system): <REDACTED>", result)
        self.assertIn("Provisioning UDID: <REDACTED>", result)
        self.assertIn("<HOME>", result)
        self.assertIn("141.0.0.0.0", result)
        self.assertIn("<IP-REDACTED>", result)

    def test_localized_network_volume_and_multiline_secrets(self):
        source = """Seriennummer (System): SAMPLE-SERIAL
Computername: Test-Rechner
Benutzername: Test Benutzer
SSID: SampleNetwork
Boot Volume: Personal Disk
Volume Name: Private Volume
Other User Path: /Users/another-person/Library/Logs/a.log
Authorization:
    Bearer SAMPLE-SECRET
    second-secret-line
Build: 25G429
Cache UUID: 0123456789ABCDEF0123456789ABCDEF
Firmware: 2103.0.0.0.0
URL: https://example.test/path?session=sample&build=25G429
"""
        result = module.redact(source, "/Users/tester")
        for value in (
            "SAMPLE-SERIAL", "Test-Rechner", "Test Benutzer", "SampleNetwork",
            "Personal Disk", "Private Volume", "another-person", "SAMPLE-SECRET",
            "second-secret-line", "?session=sample", "&build=25G429",
        ):
            self.assertNotIn(value, result)
        self.assertIn("Build: 25G429", result)
        self.assertIn("Cache UUID: 0123456789ABCDEF0123456789ABCDEF", result)
        self.assertIn("Firmware: 2103.0.0.0.0", result)


if __name__ == "__main__":
    unittest.main()
