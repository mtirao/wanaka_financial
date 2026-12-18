import { Navigate, Outlet, useLocation } from 'react-router-dom'
import { FullScreenLoader } from '@/components/ui/FullScreenLoader'
import { useCurrentUser } from './useAuth'

/** Renders child routes only for authenticated users; otherwise redirects to /login. */
export function RequireAuth() {
  const { data: user, isPending } = useCurrentUser()
  const location = useLocation()

  if (isPending) return <FullScreenLoader />
  if (!user) return <Navigate to="/login" replace state={{ from: location }} />
  return <Outlet />
}

/** Keeps authenticated users away from guest-only pages like /login. */
export function GuestOnly() {
  const { data: user, isPending } = useCurrentUser()

  if (isPending) return <FullScreenLoader />
  if (user) return <Navigate to="/overview" replace />
  return <Outlet />
}
