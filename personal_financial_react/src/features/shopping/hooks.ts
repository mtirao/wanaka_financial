import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { NET_WORTH_KEY } from '@/features/assets/hooks'
import { expenseKeys } from '@/features/expenses/hooks'
import { shoppingApi } from './api'
import type {
  CreateShoppingItemInput,
  CreateShoppingListInput,
  PatchShoppingItemInput,
  ProductInput,
  ShoppingListStatus,
  StoreInput,
  UpdateShoppingListInput,
} from './types'

export const shoppingKeys = {
  stores: ['stores'] as const,
  products: (q?: string) => ['products', q ?? ''] as const,
  allProducts: ['products'] as const,
  productPrices: (id: string, currency: string) => ['products', id, 'prices', currency] as const,
  lists: (filters?: { status?: ShoppingListStatus; storeId?: string }) => ['shopping-lists', filters ?? {}] as const,
  allLists: ['shopping-lists'] as const,
  list: (id: string) => ['shopping-lists', id] as const,
}

export function useStores() {
  return useQuery({ queryKey: shoppingKeys.stores, queryFn: () => shoppingApi.listStores() })
}

export function useCreateStore() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (input: StoreInput) => shoppingApi.createStore(input),
    onSuccess: () => qc.invalidateQueries({ queryKey: shoppingKeys.stores }),
  })
}

export function useUpdateStore(id: string) {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (input: StoreInput) => shoppingApi.updateStore(id, input),
    onSuccess: () => {
      qc.invalidateQueries({ queryKey: shoppingKeys.stores })
      qc.invalidateQueries({ queryKey: shoppingKeys.allLists })
    },
  })
}

export function useDeleteStore() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (id: string) => shoppingApi.deleteStore(id),
    onSuccess: () => qc.invalidateQueries({ queryKey: shoppingKeys.stores }),
  })
}

export function useProducts(q?: string) {
  return useQuery({
    queryKey: shoppingKeys.products(q),
    queryFn: () => shoppingApi.listProducts(q),
  })
}

export function useCreateProduct() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (input: ProductInput) => shoppingApi.createProduct(input),
    onSuccess: () => qc.invalidateQueries({ queryKey: shoppingKeys.allProducts }),
  })
}

export function useUpdateProduct(id: string) {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (input: ProductInput) => shoppingApi.updateProduct(id, input),
    onSuccess: () => {
      qc.invalidateQueries({ queryKey: shoppingKeys.allProducts })
      qc.invalidateQueries({ queryKey: shoppingKeys.allLists })
    },
  })
}

export function useDeleteProduct() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (id: string) => shoppingApi.deleteProduct(id),
    onSuccess: () => qc.invalidateQueries({ queryKey: shoppingKeys.allProducts }),
  })
}

export function useProductPrices(productId: string | null, currency: string) {
  return useQuery({
    queryKey: shoppingKeys.productPrices(productId ?? '', currency),
    queryFn: () => shoppingApi.productPrices(productId!, currency),
    enabled: Boolean(productId),
  })
}

export function useShoppingLists(filters?: { status?: ShoppingListStatus; storeId?: string }) {
  return useQuery({
    queryKey: shoppingKeys.lists(filters),
    queryFn: () => shoppingApi.listShoppingLists(filters),
  })
}

export function useShoppingList(id: string) {
  return useQuery({
    queryKey: shoppingKeys.list(id),
    queryFn: () => shoppingApi.getShoppingList(id),
  })
}

export function useCreateShoppingList() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (input: CreateShoppingListInput) => shoppingApi.createShoppingList(input),
    onSuccess: () => qc.invalidateQueries({ queryKey: shoppingKeys.allLists }),
  })
}

export function useUpdateShoppingList(id: string) {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (input: UpdateShoppingListInput) => shoppingApi.updateShoppingList(id, input),
    onSuccess: () => {
      qc.invalidateQueries({ queryKey: shoppingKeys.allLists })
      qc.invalidateQueries({ queryKey: expenseKeys.all })
      qc.invalidateQueries({ queryKey: NET_WORTH_KEY })
    },
  })
}

export function useDeleteShoppingList() {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: ({ id, deleteExpense }: { id: string; deleteExpense?: boolean }) =>
      shoppingApi.deleteShoppingList(id, deleteExpense),
    onSuccess: () => {
      qc.invalidateQueries({ queryKey: shoppingKeys.allLists })
      qc.invalidateQueries({ queryKey: expenseKeys.all })
      qc.invalidateQueries({ queryKey: NET_WORTH_KEY })
    },
  })
}

export function useCompleteShoppingList(id: string) {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: () => shoppingApi.completeShoppingList(id),
    onSuccess: () => {
      qc.invalidateQueries({ queryKey: shoppingKeys.allLists })
      qc.invalidateQueries({ queryKey: shoppingKeys.allProducts })
      qc.invalidateQueries({ queryKey: expenseKeys.all })
      qc.invalidateQueries({ queryKey: NET_WORTH_KEY })
    },
  })
}

export function useReopenShoppingList(id: string) {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: () => shoppingApi.reopenShoppingList(id),
    onSuccess: () => qc.invalidateQueries({ queryKey: shoppingKeys.allLists }),
  })
}

export function useAddShoppingItem(listId: string) {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (input: CreateShoppingItemInput) => shoppingApi.addItem(listId, input),
    onSuccess: () => {
      qc.invalidateQueries({ queryKey: shoppingKeys.allLists })
      qc.invalidateQueries({ queryKey: expenseKeys.all })
      qc.invalidateQueries({ queryKey: NET_WORTH_KEY })
    },
  })
}

export function usePatchShoppingItem(listId: string) {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: ({ itemId, input }: { itemId: string; input: PatchShoppingItemInput }) =>
      shoppingApi.patchItem(listId, itemId, input),
    onSuccess: () => {
      qc.invalidateQueries({ queryKey: shoppingKeys.allLists })
      qc.invalidateQueries({ queryKey: shoppingKeys.allProducts })
      qc.invalidateQueries({ queryKey: expenseKeys.all })
      qc.invalidateQueries({ queryKey: NET_WORTH_KEY })
    },
  })
}

export function useDeleteShoppingItem(listId: string) {
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (itemId: string) => shoppingApi.deleteItem(listId, itemId),
    onSuccess: () => {
      qc.invalidateQueries({ queryKey: shoppingKeys.allLists })
      qc.invalidateQueries({ queryKey: expenseKeys.all })
      qc.invalidateQueries({ queryKey: NET_WORTH_KEY })
    },
  })
}
