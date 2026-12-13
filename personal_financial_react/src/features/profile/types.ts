/** Profile as served by the backend (`/profile`). Empty strings mean "not set". */
export interface Profile {
  firstname: string
  lastname: string
  email: string
  cellphone: string
  phone: string
  gender: string
  address: string
  city: string
}
