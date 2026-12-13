import { z } from 'zod'

const optional = (max: number) => z.string().trim().max(max, `Keep it under ${max} characters`)
const phoneNumber = optional(30).regex(/^[+\d\s().-]*$/, 'Use digits, spaces and + ( ) - only')

/** Names are required; everything else may be left empty (sent as ""). */
export const profileSchema = z.object({
  firstname: z.string().trim().min(1, 'Enter your first name').max(60, 'Keep it under 60 characters'),
  lastname: z.string().trim().min(1, 'Enter your last name').max(60, 'Keep it under 60 characters'),
  email: z.union([z.literal(''), z.email('Enter a valid email address')]),
  cellphone: phoneNumber,
  phone: phoneNumber,
  gender: optional(40),
  address: optional(120),
  city: optional(60),
})
export type ProfileFormValues = z.infer<typeof profileSchema>

export const GENDER_OPTIONS = ['Female', 'Male', 'Non-binary', 'Prefer not to say'] as const
