import {
  Banknote,
  Car,
  CarFront,
  ChartLine,
  Coins,
  CreditCard,
  GraduationCap,
  HandCoins,
  House,
  KeyRound,
  Landmark,
  Package,
  PiggyBank,
  Receipt,
  type LucideIcon,
} from 'lucide-react'
import {
  DEBT_CATEGORIES,
  OWNED_CATEGORIES,
  type AssetCategory,
  type AssetKind,
} from './types'

export const CATEGORY_META: Record<AssetCategory, { label: string; icon: LucideIcon }> = {
  cash: { label: 'Cash', icon: Banknote },
  bank_account: { label: 'Bank account', icon: Landmark },
  equity: { label: 'Stocks & equity', icon: ChartLine },
  crypto: { label: 'Crypto', icon: Coins },
  retirement: { label: 'Retirement fund', icon: PiggyBank },
  real_estate: { label: 'Real estate', icon: House },
  vehicle: { label: 'Vehicle', icon: Car },
  other: { label: 'Other', icon: Package },
  mortgage: { label: 'Mortgage', icon: KeyRound },
  car_loan: { label: 'Car loan', icon: CarFront },
  personal_loan: { label: 'Personal loan', icon: HandCoins },
  credit_card: { label: 'Credit card', icon: CreditCard },
  student_loan: { label: 'Student loan', icon: GraduationCap },
  other_debt: { label: 'Other debt', icon: Receipt },
}

export const CATEGORIES_BY_KIND: Record<AssetKind, readonly AssetCategory[]> = {
  asset: OWNED_CATEGORIES,
  liability: DEBT_CATEGORIES,
}

/** User-facing wording per kind, so pages and dialogs can be shared. */
export const KIND_TEXT = {
  asset: {
    singular: 'asset',
    plural: 'assets',
    title: 'Assets',
    valueNoun: 'value',
    listPath: '/assets',
    createDescription: 'Anything you own that has value: cash, accounts, stocks, a car, a house…',
    namePlaceholder: 'e.g. Toyota Corolla, Savings account',
    notesPlaceholder: 'Plate, broker, account number…',
  },
  liability: {
    singular: 'debt',
    plural: 'debts',
    title: 'Debts',
    valueNoun: 'balance',
    listPath: '/debts',
    createDescription: 'Anything you owe: a mortgage, loans, credit card balances…',
    namePlaceholder: 'e.g. Home mortgage, Visa card',
    notesPlaceholder: 'Lender, interest rate, end date…',
  },
} as const satisfies Record<AssetKind, Record<string, string>>

export const CURRENCIES = ['USD', 'EUR', 'GBP', 'ARS', 'BRL', 'MXN', 'CAD', 'AUD', 'CHF', 'JPY'] as const
