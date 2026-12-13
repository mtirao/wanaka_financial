import { TrendingUp } from 'lucide-react'
import { cn } from '@/lib/cn'

export function Logo({ className, light = false }: { className?: string; light?: boolean }) {
  return (
    <div className={cn('flex items-center gap-2.5', className)}>
      <div className="flex size-9 items-center justify-center rounded-xl bg-gradient-to-br from-brand-500 to-sky-500 shadow-lg shadow-brand-500/30">
        <TrendingUp className="size-5 text-white" strokeWidth={2.5} />
      </div>
      <span
        className={cn(
          'text-lg font-semibold tracking-tight',
          light ? 'text-white' : 'text-slate-900 dark:text-white',
        )}
      >
        Personal Financial
      </span>
    </div>
  )
}
