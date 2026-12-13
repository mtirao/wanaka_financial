import {
  Bus,
  Dumbbell,
  GraduationCap,
  HeartPulse,
  House,
  Package,
  Plane,
  ShoppingBag,
  ShoppingCart,
  Ticket,
  Utensils,
  Zap,
  type LucideIcon,
} from 'lucide-react'
import type { ExpenseCategory } from './types'

export const EXPENSE_CATEGORY_META: Record<ExpenseCategory, { label: string; icon: LucideIcon }> = {
  groceries: { label: 'Supermarket', icon: ShoppingCart },
  dining: { label: 'Eating out', icon: Utensils },
  transportation: { label: 'Transportation', icon: Bus },
  entertainment: { label: 'Entertainment', icon: Ticket },
  fitness: { label: 'Gym & sports', icon: Dumbbell },
  housing: { label: 'Rent & home', icon: House },
  utilities: { label: 'Bills & utilities', icon: Zap },
  health: { label: 'Health', icon: HeartPulse },
  shopping: { label: 'Shopping', icon: ShoppingBag },
  education: { label: 'Education', icon: GraduationCap },
  travel: { label: 'Travel', icon: Plane },
  other: { label: 'Other', icon: Package },
}
