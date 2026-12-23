import Foundation
import Testing
@testable import PersonalFinancialKit

@Suite("Shopping models & pricing")
struct ShoppingTests {
    @Test("PricingUnit identifies weight vs countable units")
    func pricingUnits() {
        #expect(!PricingUnit.unit.isWeight)
        #expect(PricingUnit.unit.kgFactor == nil)
        #expect(PricingUnit.kg.isWeight)
        #expect(PricingUnit.kg.kgFactor == 1.0)
        #expect(PricingUnit.g.kgFactor == 0.001)
        #expect(PricingUnit.lb.isWeight)
        #expect(PricingUnit.oz.isWeight)
    }

    @Test("ShoppingPricing computes totalPrice and 4-decimal unitPrice cleanly")
    func pricingMath() {
        let total = ShoppingPricing.totalPrice(quantity: Decimal(string: "1.5")!, unitPrice: Decimal(string: "4.20")!)
        #expect(total == Decimal(string: "6.30"))

        let perGram = ShoppingPricing.unitPrice(quantity: 500, totalPrice: Decimal(string: "2.00")!)
        #expect(perGram == Decimal(string: "0.004"))

        #expect(ShoppingPricing.unitPrice(quantity: 0, totalPrice: 10) == nil)
    }

    @Test("parseDecimal accepts dot and comma separators")
    func parseDecimal() {
        #expect(ShoppingPricing.parseDecimal("12,50") == Decimal(string: "12.50"))
        #expect(ShoppingPricing.parseDecimal(" 0.375 ") == Decimal(string: "0.375"))
        #expect(ShoppingPricing.parseDecimal("  ") == nil)
    }

    @Test("Product subtitle combines brand and presentation")
    func productSubtitle() {
        let p1 = Product(id: "1", name: "Milk", brand: "Kirkland", presentation: "1L", defaultUnit: .unit, createdAt: "", updatedAt: "")
        let p2 = Product(id: "2", name: "Apples", brand: nil, presentation: "Bulk", defaultUnit: .kg, createdAt: "", updatedAt: "")
        let p3 = Product(id: "3", name: "Salt", brand: nil, presentation: nil, defaultUnit: .unit, createdAt: "", updatedAt: "")
        #expect(p1.subtitle == "Kirkland · 1L")
        #expect(p2.subtitle == "Bulk")
        #expect(p3.subtitle == nil)
    }

    @Test("SharedShoppingLinkParser extracts tokens from Universal Links and custom URL scheme")
    func sharedLinkParser() {
        let token = "AbCdEfGhIjKlMnOpQrStUvWxYz012345"
        #expect(SharedShoppingLinkParser.extractToken(from: URL(string: "https://finance.wanaka.com.ar/shared/shopping/\(token)")!) == token)
        #expect(SharedShoppingLinkParser.extractToken(from: URL(string: "http://localhost:4000/shared/shopping/\(token)")!) == token)
        #expect(SharedShoppingLinkParser.extractToken(from: URL(string: "wanaka://shared/shopping/\(token)")!) == token)
        #expect(SharedShoppingLinkParser.extractToken(from: URL(string: "https://finance.wanaka.com.ar/shopping/1234567890123456")!) == nil)
        #expect(SharedShoppingLinkParser.extractToken(from: URL(string: "wanaka://shared/shopping/too-short")!) == nil)
    }
}
