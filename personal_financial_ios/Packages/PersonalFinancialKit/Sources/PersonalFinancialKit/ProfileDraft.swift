import Foundation

public let supportedGenders = ["Female", "Male", "Non-binary", "Prefer not to say"]

public struct ProfileDraft: Equatable, Sendable {
    public var firstname: String
    public var lastname: String
    public var email: String
    public var cellphone: String
    public var phone: String
    public var gender: String
    public var address: String
    public var city: String

    public enum Field: String, Hashable, Sendable {
        case firstname, lastname, email, cellphone, phone, gender, address, city
    }

    public init(profile: Profile? = nil, initialEmail: String = "") {
        if let profile {
            self.firstname = profile.firstname
            self.lastname = profile.lastname
            self.email = profile.email
            self.cellphone = profile.cellphone
            self.phone = profile.phone
            self.gender = profile.gender
            self.address = profile.address
            self.city = profile.city
        } else {
            self.firstname = ""
            self.lastname = ""
            self.email = initialEmail
            self.cellphone = ""
            self.phone = ""
            self.gender = ""
            self.address = ""
            self.city = ""
        }
    }

    public func validate() -> Result<Profile, FieldValidationErrors<Field>> {
        var errors: [Field: String] = [:]

        let fn = firstname.trimmingCharacters(in: .whitespacesAndNewlines)
        if fn.isEmpty { errors[.firstname] = "Enter your first name" }
        else if fn.count > 60 { errors[.firstname] = "Keep it under 60 characters" }

        let ln = lastname.trimmingCharacters(in: .whitespacesAndNewlines)
        if ln.isEmpty { errors[.lastname] = "Enter your last name" }
        else if ln.count > 60 { errors[.lastname] = "Keep it under 60 characters" }

        let em = email.trimmingCharacters(in: .whitespacesAndNewlines)
        if !em.isEmpty && !Self.isValidEmail(em) {
            errors[.email] = "Enter a valid email address"
        }

        let cp = cellphone.trimmingCharacters(in: .whitespacesAndNewlines)
        if let e = validatePhone(cp) { errors[.cellphone] = e }

        let ph = phone.trimmingCharacters(in: .whitespacesAndNewlines)
        if let e = validatePhone(ph) { errors[.phone] = e }

        let gn = gender.trimmingCharacters(in: .whitespacesAndNewlines)
        if gn.count > 40 { errors[.gender] = "Keep it under 40 characters" }

        let ad = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if ad.count > 120 { errors[.address] = "Keep it under 120 characters" }

        let ct = city.trimmingCharacters(in: .whitespacesAndNewlines)
        if ct.count > 60 { errors[.city] = "Keep it under 60 characters" }

        guard errors.isEmpty else { return .failure(FieldValidationErrors(fields: errors)) }
        return .success(Profile(
            firstname: fn,
            lastname: ln,
            email: em,
            cellphone: cp,
            phone: ph,
            gender: gn,
            address: ad,
            city: ct
        ))
    }

    private func validatePhone(_ value: String) -> String? {
        if value.count > 30 { return "Keep it under 30 characters" }
        if value.range(of: #"^[+\d\s().-]*$"#, options: .regularExpression) == nil {
            return "Use digits, spaces and + ( ) - only"
        }
        return nil
    }

    private static func isValidEmail(_ email: String) -> Bool {
        email.range(of: #"^[^\s@]+@[^\s@]+\.[^\s@]+$"#, options: .regularExpression) != nil
    }
}
