import Testing
@testable import BeaconCore

struct CalculatorTests {
    private func calc(_ text: String) -> String? { Calculator.result(of: text, decimalSeparator: ".") }

    @Test(arguments: [
        ("12*3.5", "42"), ("2+3*4", "14"), ("(2+3)*4", "20"), ("10-4-3", "3"), ("100/10/2", "5"), ("2^3^2", "512"),
        ("-2^2", "-4"), ("(-2)^2", "4"), ("2^-1", "0.5"), ("-3 + 5", "2"), ("2*-3", "-6"), ("6 ÷ 4 × 2 − 1", "2"),
        ("0.1+0.2", "0.3"), ("0.1+0.2-0.3", "0"), ("3,5*2", "7"), (".5+1", "1.5"), ("1/3", "0.333333333333"),
        ("20%", "0.2"), ("200*15%", "30"), ("0*-1", "0"), ("999999*999999", "999998000001"), ("10^15*1", "1e15"),
    ])
    func calculates(_ text: String, _ result: String) { #expect(calc(text) == result) }

    @Test(arguments: [
        "", "7", "-7", "(7)", "3+", "*3", "(2+3", "2+3)", "()", "1-2-3 App", "safari", "1.000,5+1", "1 2+3", "5.", "1..2+1",
        "1/0", "1/(2-2)", "0/0", "(-8)^(1/3)", "0^-1", "10^999", "50 + 20%", "50%+1", "2(3)", "+", "%", "1\n2",
    ])
    func isNoCalculation(_ text: String) { #expect(calc(text) == nil) }

    @Test func showsTheRegionsDecimalSign() { #expect(Calculator.result(of: "7/2", decimalSeparator: ",") == "3,5") }

    @Test func survivesAnything() {
        for text in [String(repeating: "(", count: 10_000), String(repeating: "(", count: 10_000) + "1+1" + String(repeating: ")", count: 10_000),
                     String(repeating: "-", count: 10_000) + "1", "1" + String(repeating: "+1", count: 100_000),
                     String(repeating: "(", count: 400), "1" + String(repeating: "^1", count: 240), String(repeating: "-", count: 400) + "1"] {
            #expect(calc(text) == nil)
        }
    }
}
