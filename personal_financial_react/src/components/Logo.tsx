import { TrendingUp } from 'lucide-react'
import { cn } from '@/lib/cn'

export function Logo({
  className,
  light = false,
  compact = false,
}: {
  className?: string
  light?: boolean
  compact?: boolean
}) {
  return (
    <div className={cn('flex items-center gap-2.5', className)}>
      <div className="flex size-9 shrink-0 items-center justify-center rounded-xl bg-gradient-to-br from-brand-500 to-sky-500 shadow-lg shadow-brand-500/30">
        <TrendingUp className="size-5 text-white" strokeWidth={2.5} aria-hidden />
      </div>
      <span
        className={cn(
          'text-lg font-semibold tracking-tight whitespace-nowrap',
          light ? 'text-white' : 'text-slate-900 dark:text-white',
        )}
      >
        {compact ? 'Wanaka' : 'Wanaka Personal Financial'}
      </span>
    </div>
  )
}
