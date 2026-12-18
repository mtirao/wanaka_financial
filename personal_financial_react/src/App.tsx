import { createBrowserRouter, Navigate, RouterProvider } from 'react-router-dom'
import { AppLayout } from '@/components/AppLayout'
import { AssetDetailPage } from '@/features/assets/AssetDetailPage'
import { HoldingsPage } from '@/features/assets/HoldingsPage'
import { LoginPage } from '@/features/auth/LoginPage'
import { GuestOnly, RequireAuth } from '@/features/auth/RouteGuards'
import { ExpensesPage } from '@/features/expenses/ExpensesPage'
import { HomePage } from '@/features/home/HomePage'
import { InvestorProfilePage } from '@/features/investor-profile/InvestorProfilePage'
import { NudgesPage } from '@/features/nudges/NudgesPage'
import { OverviewPage } from '@/features/net-worth/OverviewPage'
import { ProfilePage } from '@/features/profile/ProfilePage'
import { ShoppingListDetailPage } from '@/features/shopping/ShoppingListDetailPage'
import { ShoppingPage } from '@/features/shopping/ShoppingPage'

const router = createBrowserRouter([
  { path: '/', element: <HomePage /> },
  {
    element: <GuestOnly />,
    children: [{ path: '/login', element: <LoginPage /> }],
  },
  {
    element: <RequireAuth />,
    children: [
      {
        element: <AppLayout />,
        children: [
          { path: '/overview', element: <OverviewPage /> },
          { path: '/assets', element: <HoldingsPage key="asset" kind="asset" /> },
          { path: '/assets/:assetId', element: <AssetDetailPage /> },
          { path: '/debts', element: <HoldingsPage key="liability" kind="liability" /> },
          { path: '/debts/:assetId', element: <AssetDetailPage /> },
          { path: '/expenses', element: <ExpensesPage /> },
          { path: '/shopping', element: <ShoppingPage /> },
          { path: '/shopping/:listId', element: <ShoppingListDetailPage /> },
          { path: '/nudges', element: <NudgesPage /> },
          { path: '/investor-profile', element: <InvestorProfilePage /> },
          { path: '/profile', element: <ProfilePage /> },
        ],
      },
    ],
  },
  { path: '*', element: <Navigate to="/" replace /> },
])

export default function App() {
  return <RouterProvider router={router} />
}
