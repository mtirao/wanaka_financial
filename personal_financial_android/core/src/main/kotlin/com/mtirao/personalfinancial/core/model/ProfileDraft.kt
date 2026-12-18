package com.mtirao.personalfinancial.core.model

val SUPPORTED_GENDERS: List<String> = listOf(
    "Female",
    "Male",
    "Non-binary",
    "Prefer not to say",
)

data class ProfileDraft(
    val firstname: String = "",
    val lastname: String = "",
    val email: String = "",
    val cellphone: String = "",
    val phone: String = "",
    val gender: String = "",
    val address: String = "",
    val city: String = "",
) {
    enum class Field { FIRSTNAME, LASTNAME, EMAIL, CELLPHONE, PHONE, GENDER, ADDRESS, CITY }

    fun validate(): Result<Profile> {
        val errors = mutableMapOf<Field, String>()

        val fn = firstname.trim()
        when {
            fn.isEmpty() -> errors[Field.FIRSTNAME] = "Enter your first name"
            fn.length > 60 -> errors[Field.FIRSTNAME] = "Keep it under 60 characters"
        }

        val ln = lastname.trim()
        when {
            ln.isEmpty() -> errors[Field.LASTNAME] = "Enter your last name"
            ln.length > 60 -> errors[Field.LASTNAME] = "Keep it under 60 characters"
        }

        val em = email.trim()
        if (em.isNotEmpty() && !EMAIL_REGEX.matches(em)) {
            errors[Field.EMAIL] = "Enter a valid email address"
        }

        val cp = cellphone.trim()
        validatePhone(cp)?.let { errors[Field.CELLPHONE] = it }

        val ph = phone.trim()
        validatePhone(ph)?.let { errors[Field.PHONE] = it }

        val gn = gender.trim()
        if (gn.length > 40) errors[Field.GENDER] = "Keep it under 40 characters"

        val ad = address.trim()
        if (ad.length > 120) errors[Field.ADDRESS] = "Keep it under 120 characters"

        val ct = city.trim()
        if (ct.length > 60) errors[Field.CITY] = "Keep it under 60 characters"

        if (errors.isNotEmpty()) return Result.failure(FieldValidationErrors(errors))
        return Result.success(
            Profile(
                firstname = fn,
                lastname = ln,
                email = em,
                cellphone = cp,
                phone = ph,
                gender = gn,
                address = ad,
                city = ct,
            )
        )
    }

    private fun validatePhone(value: String): String? {
        if (value.length > 30) return "Keep it under 30 characters"
        if (!PHONE_REGEX.matches(value)) return "Use digits, spaces and + ( ) - only"
        return null
    }

    companion object {
        private val PHONE_REGEX = Regex("^[+\\d\\s().-]*$")
        private val EMAIL_REGEX = Regex("^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$")

        fun fromProfile(profile: Profile?, initialEmail: String = ""): ProfileDraft =
            if (profile != null) {
                ProfileDraft(
                    firstname = profile.firstname,
                    lastname = profile.lastname,
                    email = profile.email,
                    cellphone = profile.cellphone,
                    phone = profile.phone,
                    gender = profile.gender,
                    address = profile.address,
                    city = profile.city,
                )
            } else {
                ProfileDraft(email = initialEmail)
            }
    }
}
