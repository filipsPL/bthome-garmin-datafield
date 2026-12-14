import Toybox.Lang;
import Toybox.Test;

// Unit tests for the advertisement decoders. Compiled only with --unit-test.
// Run: monkeyc --unit-test ... then monkeydo <prg> <device> -t

(:test)
function ruuviV5RealPacket(logger as Logger) as Boolean {
    // Captured from a RuuviTag (EC:46:6F:9D:D2:81), manufacturer data
    // without the 0x0499 company id.
    var d = hex("050EC24231C0FF0040FFE80400AD968E91F7EC466F9DD281");
    var r = new SensorScanner(1, [null], [false]).parseRuuvi(d);
    logger.debug(r.toString());
    return r[:k] == :ruuvi && r[:mac].equals("EC466F9DD281") &&
        near(r[:t], 18.89) && near(r[:h], 42.3625) && near(r[:p], 994.07) &&
        r[:b] == 97; // 2988 mV
}

(:test)
function ruuviV5WithCompanyId(logger as Logger) as Boolean {
    var d = hex("99040512FC5394C37C0004FFFC040CAC364200CDCBB8334C884F");
    var r = new SensorScanner(1, [null], [false]).parseRuuvi(d);
    // Official Ruuvi test vector: 24.3 C, 53.49 %, 100044 Pa, 2977 mV.
    return r[:mac].equals("CBB8334C884F") && near(r[:t], 24.3) &&
        near(r[:h], 53.49) && near(r[:p], 1000.44) && r[:b] == 95;
}

(:test)
function ruuviV3(logger as Logger) as Boolean {
    var r = new SensorScanner(1, [null], [false]).parseRuuvi(hex("03291A1ECE1EFC18F94202CA0B53"));
    // Official test vector: 20.5 %, 26.3 C, 102766 Pa, 2899 mV.
    return r[:mac] == null && near(r[:h], 20.5) && near(r[:t], 26.3) &&
        near(r[:p], 1027.66) && r[:b] == 79;
}

(:test)
function ruuviInvalidValues(logger as Logger) as Boolean {
    var r = new SensorScanner(1, [null], [false]).parseRuuvi(
        hex("058000FFFFFFFF800080008000FFFFFFFFFFFFFFFFFFFFFF"));
    return r[:t] == null && r[:h] == null && r[:p] == null && r[:b] == null;
}

(:test)
function btHomePressure(logger as Logger) as Boolean {
    // v2 unencrypted: temp 25.00 C, pressure 1008.83 hPa
    var r = new SensorScanner(1, [null], [false]).parseBtHome(hex("4002C40904138A01"));
    return r[:k] == :bthome && near(r[:t], 25.0) && near(r[:p], 1008.83);
}

function near(v, x) as Boolean {
    return v != null && (v - x).abs() < 0.01;
}

function hex(s as String) as ByteArray {
    var b = new [s.length() / 2]b;
    for (var i = 0; i < b.size(); i++) {
        var v = s.substring(i * 2, i * 2 + 2).toNumberWithBase(16);
        b[i] = (v != null) ? v : 0;
    }
    return b;
}

// Slot 1 records temp only, slot 2 records pressure. A RuuviTag heard first
// must go to slot 2 and a Mi sensor to slot 1, whatever the order.
(:test)
function autoMatchByPressure(logger as Logger) as Boolean {
    var sc = new SensorScanner(2, [null, null], [false, true]);
    var ok = sc.pickAutoSlot(true, true) == sc.slots[1];
    ok = ok && sc.pickAutoSlot(false, true) == sc.slots[0];
    return ok;
}

// During the grace period a sensor without a matching free slot waits;
// afterwards it takes any free slot.
(:test)
function autoMatchGrace(logger as Logger) as Boolean {
    var sc = new SensorScanner(2, [null, null], [false, true]);
    sc.slots[0].locked = sc;  // slot 1 taken
    var ok = sc.pickAutoSlot(false, true) == null;
    ok = ok && sc.pickAutoSlot(false, false) == sc.slots[1];
    return ok;
}

// A slot with a MAC is never picked automatically.
(:test)
function autoMatchSkipsMacSlots(logger as Logger) as Boolean {
    var sc = new SensorScanner(2, ["A4C138AABBCC", null], [true, false]);
    return sc.pickAutoSlot(true, true) == null && sc.pickAutoSlot(true, false) == sc.slots[1];
}
