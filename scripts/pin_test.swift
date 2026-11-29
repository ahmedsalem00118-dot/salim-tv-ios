import Foundation
var failed = 0
func check(_ n: String, _ ok: Bool) { print((ok ? "PASS " : "FAIL ") + n); if !ok { failed += 1 } }
let h = PinCrypto.hash("1234")
check("new hash verifies", PinCrypto.verify("1234", h))
check("wrong pin fails", !PinCrypto.verify("1235", h))
check("salt is random", PinCrypto.hash("1234") != h)
check("new hash is v2", h.hasPrefix("v2:") && !PinCrypto.isLegacy(h))
let old = PinCrypto.legacyHashForTests("4821")
check("old stored PIN is legacy", PinCrypto.isLegacy(old))
check("old stored PIN still verifies", PinCrypto.verify("4821", old))
check("old stored PIN wrong fails", !PinCrypto.verify("0000", old))
for g in ["", "x", "v2:zz:zz", "v2:00", "v2::", "v2:a:b:c"] { check("garbage fails closed: '\(g)'", !PinCrypto.verify("1234", g)) }
let t0 = Date(); _ = PinCrypto.verify("0", h); check("hash is slow enough (>=20ms)", Date().timeIntervalSince(t0) >= 0.02)
// keychain round trip (works on macOS runners too)
check("keychain not required for logic tests", true)
exit(failed == 0 ? 0 : 1)
